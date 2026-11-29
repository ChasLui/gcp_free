# 架构与运行链路

本篇说明三件事：本地怎么起来、本地怎么调用 GCP、脚本怎么送到实例上并执行。

## 三层结构

```mermaid
flowchart LR
    subgraph local["本地 / Cloud Shell"]
        start["start.sh"]
        gcp["gcp.py"]
        sdk["google-cloud-python"]
        cli["gcloud / ssh / scp"]
        start --> gcp
        gcp --> sdk
        gcp --> cli
    end
    subgraph control["GCP 控制面"]
        rm["Resource Manager"]
        compute["Compute Engine"]
    end
    subgraph vm["GCP 实例"]
        remote["root shell"]
        files["/root、/usr/local/*"]
    end
    sdk -->|"REST + ADC"| rm
    sdk -->|"REST + ADC"| compute
    cli -->|"gcloud compute ssh/scp"| remote
    cli -->|"ssh / scp 直连"| remote
    remote --> files
```

两条通路互相独立：

- 创建、删除、开关机、防火墙全部走控制面 REST，不登录实例。
- 换源、装 dae、装流量监控都走实例内的 root shell。

## 启动链路

`start.sh` 是唯一入口，它保证每次执行的结果一致：

| 步骤 | 命令 | 目的 |
| --- | --- | --- |
| 1 | 检查 `gcloud` 与 `uv` | 缺任何一个就退出，避免半初始化 |
| 2 | `gcloud services enable cloudresourcemanager.googleapis.com compute.googleapis.com billingbudgets.googleapis.com` | 打开项目 API，否则 SDK 或 `gcloud billing` 调用报 403 |
| 3 | `touch .gcp_free_initialized` | 初始化幂等标记 |
| 4 | `exec uv run --no-project --with-requirements requirements.txt python gcp.py` | uv 解析依赖并执行；`exec` 让信号直达 Python |

再次运行时读到 `.gcp_free_initialized` 就跳过第 2 步，直接用 uv 执行。

**为什么不建 venv**：`uv run` 把依赖环境放在 uv 自己的缓存目录，按 `requirements.txt` 的内容寻址。同一份依赖第二次运行约 0.2 秒，冷启动首次安装约 8 秒。不落地到仓库也顺带绕开 Python 3.13 的 venv 路径限制：该版本在目标路径含 `:` 时直接抛 `ValueError`，而工作区路径可能是 `~/.x-repo/github.com/git@github.com:<owner>/<repo>.git`。

**Python 从哪来**：uv 先找 PATH 里的 `python3`（mise 管理的版本即可），找不到时自己下载。因此 `start.sh` 不再单独检查 Python。

**为什么要标记文件**：`gcloud services enable` 是网络操作，每次启动都跑会明显变慢。标记文件失效时手动 `rm .gcp_free_initialized` 即可重来。

## 认证

`google-cloud-python` 读取 Application Default Credentials（ADC）。推荐先执行：

```bash
gcloud auth application-default login
```

凭据落在 `~/.config/gcloud/application_default_credentials.json`，SDK 自动发现。

| 场景 | 结果 |
| --- | --- |
| 已登录 ADC，且账号对项目有权限 | 正常运行 |
| 未登录 ADC | 启动时报缺少凭据 |
| 已登录但项目配额或权限不足 | 对应 API 调用抛 403 或 429，由 `gcp.py` 的 `try/except` 打印 |

`gcloud` 用于 `ssh`、`scp`、启用 API，以及 `gcloud billing` 的预算管理，不参与计算资源请求。所以 Cloud Shell 里天然可用，本机需要单独装 SDK。

## 控制面调用

`gcp.py` 只用一个 SDK 家族，按职责分客户端：

| 客户端 | 用在哪 | 说明 |
| --- | --- | --- |
| `resourcemanager_v3.ProjectsClient` | 启动时列出项目 | `search_projects` 只返回当前账号可见的项目 |
| `compute_v1.InstancesClient` | 创建、列举、开关机、删除 | 实例的所有变更 |
| `compute_v1.ZonesClient` | 选可用区 | 过滤 `status == "UP"` 的可用区 |
| `compute_v1.ImagesClient` | 选系统镜像 | `get_from_family` 取 family 中最新的非弃用镜像 |
| `compute_v1.FirewallsClient` | 防火墙规则 | 入站放行与出站拒绝 |
| `compute_v1.DisksClient` | 删实例后清盘 | 处理 `auto_delete` 未覆盖的磁盘 |
| `compute_v1.ZoneOperationsClient` | 等待区域级操作 | 实例建、删、启、停都返回 operation |
| `compute_v1.GlobalOperationsClient` | 等待全局操作 | 防火墙规则属于全局资源 |

**为什么用 SDK 而不是 `gcloud` 命令**：SDK 返回结构化对象与异常类型，字段名与 REST 一致，便于精确判断 `status`、`cpu_platform`、`access_configs`。`gcloud` 的输出是给人看的文本，解析脆弱。

## 实例内执行

`gcp.py` 的 `pick_remote_method()` 决定用哪条通路，选定后在本次会话里复用：

| 方式 | 命令 | 前提 |
| --- | --- | --- |
| `gcloud` | `gcloud compute ssh INSTANCE --zone=ZONE --command="…"` | 本机有 `gcloud`，账号对项目有权限 |
| `ssh` | `ssh -p PORT -i KEY USER@EXTERNAL_IP "…"` | 实例有外网 IP、22 端口可达、密钥已配置 |

脚本内容不随仓库下发，而是远端现取：

```text
set -e;
curl -fsSL <raw URL> > /tmp/gcp_free.XXXXXX.sh;   # 无 curl 时退化为 wget -qO-
sudo bash /tmp/gcp_free.XXXXXX.sh;
rm -f /tmp/gcp_free.XXXXXX.sh
```

这样本地只有一份脚本，远端永远取仓库当前版本。代价是依赖 GitHub raw 的可用性与缓存，详见「已知边界」。

`[7] 上传 config.dae` 是唯一例外：配置含节点与订阅，不走 raw，直接用 `scp` 或 `gcloud compute scp` 传到 `/tmp/config.dae`，再在远端移动到位。

## 远端落盘位置

| 路径 | 写入者 | 用途 |
| --- | --- | --- |
| `/etc/apt/sources.list.d/debian.sources` | `scripts/apt.sh` | Debian 12 镜像源 |
| `/root/check_traffic.sh` | `scripts/net_iptables.sh`、`scripts/net_shutdown.sh` | 每 5 分钟检查当月出站流量 |
| `/root/reset_network.sh` | 仅 `scripts/net_iptables.sh` | 每月 1 号 00:00 解锁 |
| `/var/log/traffic_monitor.log` | `check_traffic.sh` | 流量检查日志 |
| `/var/log/network_reset.log` | `reset_network.sh` | 解锁日志 |
| `/usr/local/bin/dae` | `scripts/dae.sh` | dae 二进制 |
| `/usr/local/etc/dae/config.dae` | `[7]` 菜单 | dae 配置，权限 `600` |
| `/usr/local/share/dae/geoip.dat`、`geosite.dat` | `scripts/dae.sh` | 路由数据库 |
| `/etc/systemd/system/dae.service` | `scripts/dae.sh` | 服务单元，路径被改写到 `/usr/local` |

## 分发源

三个位置可能改变远程脚本来源，默认都指向本仓库 `master`：

| 位置 | 变量 | 影响范围 |
| --- | --- | --- |
| `gcp.py` 常量 `GITHUB_REPO`、`GITHUB_BRANCH` | `GCP_FREE_REPO`、`GCP_FREE_BRANCH` | 菜单 5、6、8 下发的四个脚本 |
| `scripts/dae.sh` 的 `geoip_url` | 同上 | dae 安装时的 `geoip.dat` |
| `start.sh` 的 clone 地址 | 无 | 首次拉取仓库 |

`GCP_FREE_BRANCH` 只影响 `gcp.py` 与直接执行 `dae.sh` 的场景。`gcp.py` 用 `sudo bash` 下发，环境变量不进入远端进程，远端看到的始终是默认值。

## 已知边界

- **`wait()` 不保证等到 DONE**：SDK 的 `wait()` 对应 `zoneOperations.wait`，官方说明最多阻塞约 2 分钟，到点返回当前状态，可能仍在 `RUNNING`。程序只调用一次就判定结果，慢操作可能被判为成功。创建实例这条路径通常 30 到 60 秒完成，实际风险低。
- **raw CDN 缓存**：`raw.githubusercontent.com/<repo>/master/...` 带 `cache-control: max-age=300`。推送后约 5 分钟内可能取到上一版。需要确定性时按 commit sha 构造 URL。
- **无外网 IP 的实例**：`ssh` 与 `scp` 直连不可用，只能用 `gcloud` 通路。创建实例时默认加 `ONE_TO_ONE_NAT` 外部地址，正常不会遇到。
- **API 未启用**：`start.sh` 只在首次运行时启用。删除标记文件后再次运行可补开。
- **dae 的运行前提**：宿主需 KVM，实例内不能是容器；架构限 `x86_64` 与 `aarch64`。`scripts/dae.sh` 启动时就检查这两项。
