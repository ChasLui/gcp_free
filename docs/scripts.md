# 远端脚本说明

`scripts/` 下四个脚本都由 `gcp.py` 下发到实例并以 root 执行。本篇逐项说明它们改了什么、为什么这么改。

| 脚本 | 菜单入口 | 作用 | 是否可重复执行 |
| --- | --- | --- | --- |
| `apt.sh` | `[5] Debian换源` | 改写 Debian 12 镜像源并刷新索引 | 是，整文件覆盖 |
| `dae.sh` | `[6] 安装 dae` | 安装或升级 dae、下载路由数据、注册服务 | 是，按版本比较决定动作 |
| `net_iptables.sh` | `[8] → [1]` | 超额时用 iptables 只留 SSH，每月 1 号自动解锁 | 是，cron 去重 |
| `net_shutdown.sh` | `[8] → [2]` | 超额时重置统计并关机 | 是，cron 去重 |

四个脚本开头都有同样的两道闸：`set -euo pipefail` 与 root 检查。前者让任何一步失败立刻中止，避免装出半成品；后者防止非 root 执行后写不到 `/root`。

## apt.sh

改写 `/etc/apt/sources.list.d/debian.sources`，然后清空 `/var/lib/apt/lists` 并执行 `apt update`。

写入的内容是 Debian 12（bookworm）的两个镜像：

| 用途 | 镜像 |
| --- | --- |
| `bookworm`、`bookworm-updates`、`bookworm-backports` | `http://mirrors.mit.edu/debian` |
| `bookworm-security` | `http://mirrors.ocf.berkeley.edu/debian-security` |

**为什么**：GCP 默认镜像站对海外实例延迟高，`apt install` 经常卡住。换成美国高校镜像后，同区域实例的拉取速度明显提升。

**注意**：

- 只适配 Debian 12。Ubuntu 实例写入 `debian.sources` 没有作用，反而留下未被使用的配置。
- 源用 `http` 而非 `https`，避免 `apt` 的 TLS 依赖问题。
- 脚本用 `if apt update; then` 判断结果，不使用 `$?`，失败时返回非零。

## dae.sh

来自 [daeuniverse/dae-installer](https://github.com/daeuniverse/dae-installer)，本仓库只改了两个下载地址，让 `geoip.dat` 指向自己。

不带参数时等同 `install`。可用子命令：

| 子命令 | 行为 |
| --- | --- |
| `install`（默认） | 比较本地与在线版本，需要时装或升级 |
| `install-prerelease` | 允许安装预发布版 |
| `force-install` | 不比较本地版本，直接装最新 |
| `update-geoip` | 只更新 `geoip.dat` |
| `update-geosite` | 只更新 `geosite.dat` |
| `use-cdn` | 改从 jsDelivr CDN 下载 |
| `help` | 打印用法 |

执行顺序：

1. `check_virtualization` 用 `systemd-detect-virt` 检测环境。命中容器（docker、lxc、openvz、wsl 等）时直接退出，因为 dae 依赖 eBPF 与内核网络栈，容器内不可用。
2. `check_arch` 映射架构：`x86_64` 用 `dae-linux-amd64`，`aarch64` 用 `dae-linux-arm64`。
3. `check_local_version` 读 `/usr/local/bin/dae --version`；`check_online_version` 查 GitHub releases 的 `latest`。两者用 `compare_version` 得出「相同 / 本地更高 / 需要安装或升级」。
4. `get_download_urls` 组装二进制、校验文件、服务文件、`geoip.dat`、`geosite.dat` 的地址。
5. 下载二进制与 `.dgst` 校验文件，比对 SHA256，不一致时删除已下载文件并退出。
6. 安装二进制到 `/usr/local/bin/dae`，路由数据到 `/usr/local/share/dae/`。
7. 注册服务：有 systemd 就写 `/etc/systemd/system/dae.service`，有 OpenRC 就写 `/etc/init.d/dae`。systemd 单元里的路径用 `sed` 从 `/usr/bin`、`etc` 改写到 `/usr/local/bin`、`/usr/local/etc`。
8. 停止旧进程、启动新进程、提示配置文件位置。

**为什么改写服务路径**：上游单元文件按发行版打包位置写（`/usr/bin/dae`、`/etc/dae`），安装器把二进制放在 `/usr/local`，不改单元文件服务就起不来。

**注意**：安装完成后 `dae` 仍缺少节点配置，需要菜单 `[7]` 上传 `config.dae` 才会真正接管流量。

## 两个流量监控脚本的共同部分

两者生成同一个检查脚本 `/root/check_traffic.sh`，由 cron 每 5 分钟执行一次。结构一致：

1. `ip -4 route show default | awk 'NR==1 {print $5}'` 取默认路由的网卡名，取不到就退出。
2. `apt-get install vnstat bc`，`vnstat --add -i IFACE` 注册接口，`systemctl enable/restart vnstat`。
3. 生成检查脚本，写入 `chmod +x`，重建 crontab：先删旧任务再追加，保证重复执行不叠加。

检查脚本的核心是读 vnstat 的一个字段：

```bash
VNSTAT_RAW=$(vnstat -i "$INTERFACE" --oneline b 2>/dev/null)
TX_BYTES=$(echo "$VNSTAT_RAW" | cut -d ';' -f 10)
TX_GB=$(echo "scale=2; $TX_BYTES / 1073741824" | bc)
```

`--oneline b` 输出 15 个分号分隔字段，以字节为单位：

| 字段 | 含义 | 字段 | 含义 |
| --- | --- | --- | --- |
| 1 | API 版本 | 9 | 当月 RX |
| 2 | 接口名 | 10 | **当月 TX** |
| 3 | 当日日期 | 11 | 当月合计 |
| 4 | 当日 RX | 12 | 当月平均速率 |
| 5 | 当日 TX | 13 | 历史 RX |
| 6 | 当日合计 | 14 | 历史 TX |
| 7 | 当日平均速率 | 15 | 历史合计 |
| 8 | 当月日期 | | |

**为什么取第 10 字段**：GCP 的免费额度按每月计算，且不结转。脚本以自然月为边界（`net_iptables.sh` 在每月 1 号重置），只有当月 TX 与额度同口径。取当日 TX 会让阈值几乎永远达不到，保护形同失效。上游曾把 iptables 版从第 5 字段改成第 10 字段，漏改关机版，本仓库已补齐。

**为什么除以 1073741824**：vnstat 的 `b` 用二进制单位，1 GiB = 1073741824 字节。用十进制 1000000000 会高估流量约 7%。

**为什么用 `bc` 比较**：Bash 没有浮点运算，`[ "$TX_GB" -ge 180 ]` 只能比整数。`bc` 输出 `1` 或 `0`，再交给 `[ ... -eq 1 ]`。

## 为什么阈值是 180 GB

创建实例时网络层设为 `STANDARD`。Google 的 [Network Service Tiers 概览](https://cloud.google.com/network-tiers/docs/overview) 原文：「Standard Tier includes a Free Tier, providing 200 GB of free Standard Tier usage per month in each region that you use across all of your projects, on a per SKU basis.」即每个区域每月 200 GB，按 SKU 计算，计费账号内所有项目合计。脚本取 180 GB，留 20 GB 余量。

**不要和 Always Free 的 1 GB 混淆**：[免费额度页](https://cloud.google.com/free/docs/free-cloud-features) 给 e2-micro 的条目是「1 GB of outbound data transfer from North America to all region destinations」，那是另一个口径。本工具靠实例选 `STANDARD` 网络层落到 Standard Tier 的 200 GB 免费额度上，所以创建实例时不能把网络层改成 `PREMIUM`，改成 `PREMIUM` 后 180 GB 的阈值就失去依据。

**这个余量不是硬保证**：cron 每 5 分钟检查一次，两次检查之间流量继续增长。1 Gbps 满速时 5 分钟约 37 GB，超过 20 GB 余量。低速场景（家宽、单节点代理）远达不到这个量级，阈值够用；跑大流量下载时应当自行下调 `LIMIT`。

## net_iptables.sh：超额后限制入站

生成两个脚本：

| 脚本 | 触发 | 动作 |
| --- | --- | --- |
| `check_traffic.sh` | cron 每 5 分钟 | 超限时 `iptables -F`、`-X`，策略改为 `INPUT DROP`、`FORWARD DROP`、`OUTPUT ACCEPT`，放行 22 端口与 `lo` |
| `reset_network.sh` | cron 每月 1 号 00:00 | 策略改回 `ACCEPT`，清空规则，重置 vnstat，删除流量日志 |

crontab 追加两条：

```cron
*/5 * * * * /root/check_traffic.sh
0 0 1 * * /root/reset_network.sh
```

**为什么保留 `OUTPUT ACCEPT`**：只封锁入站，避免实例连不上任何外部服务。真正控制费用的是出站，把出站也封死只会让实例变成僵尸。

**为什么放行 `lo`**：本地进程间通信与部分服务的健康检查走回环，封掉会引发无关故障。

**为什么有每月重置**：防火墙规则不会随自然月自动失效。没有重置，上个月超限后实例会一直被锁到人工介入。

**数据库重置其实是多余的**：vnstat 自身在每月 1 号开始新的月度行（`MonthRotate` 默认 1，见 `vnstat.conf(5)`），当月计数本来就按月归零，历史保留 25 个月。`reset_network.sh` 里的 `--remove --force` 加 `--add` 对「当月归零」没有作用，实际效果是抹掉该接口的历史统计。月度解锁靠重置防火墙策略，不需要动数据库。

## net_shutdown.sh：超额后关机

只生成 `check_traffic.sh`，cron 只有一条每 5 分钟的任务。超限时依次执行：

1. `systemctl stop vnstat`
2. `vnstat --remove --force -i IFACE`，再 `vnstat --add -i IFACE`
3. `systemctl start vnstat`
4. 删除 `/var/log/traffic_monitor.log`
5. `shutdown -h now`

安装时还会删除旧的 `/root/reset_network.sh`，并清掉 crontab 中 `reset_network.sh` 的残留任务。

**为什么要重置 vnstat**：`--remove` 删除该接口的数据库，`--add` 重建空库，当月计数从 0 开始。这样机器被重新开机后仍能继续使用，不会一启动就再次触发关机。

**为什么没有每月重置**：关机本身就是保护动作，机器停了不会产生流量。代价是没有兜底：如果关机失败或实例被外部重新开机，需要人工确认当月计数是否已归零。

## 两者的取舍

| 维度 | `net_iptables.sh` | `net_shutdown.sh` |
| --- | --- | --- |
| 超限动作 | 封锁入站，出站照常 | 关机 |
| 恢复方式 | 每月 1 号自动解锁 | 手动开机 |
| 当月计数 | 每月 1 号重置 | 触发时立即重置 |
| 失败兜底 | 有每月重置 | 无 |
| 适用场景 | 需要保留 SSH 维护 | 只要停止计费 |

两个脚本不要同时安装：都会生成 `/root/check_traffic.sh`，后装的覆盖先装的，crontab 也会互相删除任务。

## 本地辅助文件

四个脚本之外还有几类文件参与部署：

| 文件 | 谁在用 | 作用 |
| --- | --- | --- |
| `cdnip.txt` | 菜单 `[4]` 的出站拒绝规则、`config.dae` 的路由规则 | 55 个 CDN 网段，每行一个 CIDR；**由脚本生成，不要手改** |
| `cdnip.d/akamai.txt`、`cloudflare.txt`、`fastly.txt` | `scripts/build_geoip.sh` | 三家 CDN 的网段分片，`cdnip.txt` 是三者按此顺序拼接的结果 |
| `geoip.dat`、`geoip.dat.sha256sum` | `scripts/dae.sh` 下载到 `/usr/local/share/dae/` | 自定义的 v2ray GeoIP 库，内含 `cdnip` 类别 |
| `geoip_config.json` | 生成 `geoip.dat` 时使用 | 声明输入是 `cdnip.txt`，输出是 v2ray GeoIP 格式 |

**为什么自己生成 `geoip.dat`**：`config.dae` 里的 `dip(geoip:cdnip) -> my_group` 需要一个名为 `cdnip` 的类别，而 `cdnip.txt` 是本仓库自带的网段清单。于是用 `geoip_config.json` 把它编译成 v2ray 格式的自定义库，再由 `dae.sh` 下载覆盖。

**生成链路**：`scripts/build_geoip.sh` 拼接三份分片得到 `cdnip.txt`，调用 `github.com/v2fly/geoip`（版本由 `GEOIP_VERSION` 固定，当前 `202611080027`）生成 `geoip.dat`，再写 `geoip.dat.sha256sum`。省略参数只重算本地文件；加 `--fetch` 会先从官方地址刷新两个可以自动获取的分片：

| 分片 | 来源 | 更新方式 |
| --- | --- | --- |
| `cdnip.d/cloudflare.txt` | `https://www.cloudflare.com/ips-v4` | 自动，纯文本 |
| `cdnip.d/fastly.txt` | `https://api.fastly.com/public-ip-list` 的 `addresses`，只取 IPv4 | 自动，JSON |
| `cdnip.d/akamai.txt` | 手工维护的 2024-01 快照 | 手动 |

Akamai 没有可靠的机器源：官方 CIDR 压缩包只覆盖 19 条中的 6 条，AS20940 的 announced prefixes 有近 4000 条且语义不同。因此这一份保持人工更新，其余两份交给自动任务。

生成前逐片校验：每行必须是 `a.b.c.d/0-32` 形式，且 Akamai 至少 19 行、另两片至少 10 行。上游返回被截断的列表时脚本直接失败，不会把缩水的网段写进 `cdnip.txt`。

**自动化**：`.github/workflows/geoip.yml` 每周一 03:17 UTC 跑一次 `--fetch` 全流程，`sha256sum -c` 自检通过后，有变化就提交并推回 `master`，没变化直接结束。`workflow_dispatch` 可手动触发。bot 推送不会触发 `ci.yml`（GitHub 对 `GITHUB_TOKEN` 触发的 `push` 抑制工作流），所以这个 workflow 自己做了校验。fork 仓库的定时任务默认关闭，需要在 Actions 页面手动启用。

**定时任务会休眠**：GitHub 在公开仓库连续 60 天没有仓库活动后停用定时任务。活动指提交、issue、PR，定时运行本身不算。本仓库曾出现 269 天的提交空档，所以这个风险是常态而非例外。为此 workflow 带一个 keepalive 步骤：最近一次提交超过 45 天，就推一个空提交，把活动计时重置；45 天内不动。

空提交由 `GITHUB_TOKEN` 推送，不会触发 `ci.yml`，不会产生额外运行。被停用后（例如 keepalive 上线之前的历史）到 Actions 页面点一次重新启用即可。

同一个 `cdnip.txt` 有两个消费点：菜单 `[4]` 的出站拒绝规则，以及 `geoip.dat` 里的 `cdnip` 类别。改分片后两者都会跟着变，不需要分别处理。

`gcp_ips.py` 是本地工具，不参与远端部署。它读取 `https://www.gstatic.com/ipranges/cloud.json`，筛出 `us-west1`、`us-central1`、`us-east1` 三个免费区域的 IPv4 段，用 `ipaddress.collapse_addresses` 合并相邻与包含关系，打印合并后的 CIDR 列表。
