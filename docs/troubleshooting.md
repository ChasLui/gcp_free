# 报错与排查

按出现的位置分组。每条给出：你看到什么、什么原因、怎么处理。

## 启动阶段

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `[错误] 未找到 gcloud，请先安装 Google Cloud SDK。` | 本机没有 `gcloud` | 装 Google Cloud SDK，或在 Cloud Shell 里运行 |
| `[错误] 未找到 uv，请先安装：https://docs.astral.sh/uv/getting-started/installation/` | 本机没有 `uv` | 装 uv，或改用手动命令 `uv run --no-project --with-requirements requirements.txt python gcp.py` |
| `【错误】缺少必要的 Python 库。` | 绕过了 `start.sh` 且依赖没装 | 用 `start.sh` 启动 |
| `[用户终止] 脚本已停止。` | 按了 `Ctrl+C` | 正常退出，实例不受影响 |
| `[错误] 发生异常: ...` + 堆栈 | 未捕获异常 | 看堆栈最后一行定位；常见是凭据缺失或网络中断 |

## 认证与项目

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `[警告] 无法列出项目: ...。请手动输入项目 ID。` | ADC 缺失、401、网络问题 | 先执行 `gcloud auth application-default login` |
| `[警告] 未找到活跃的项目。请手动输入项目 ID。` | 账号下没有活跃项目，或 API 未启用 | 在控制台建项目，或按提示手动输入 `project-xxxx` |
| `[失败] 操作中止: DefaultCredentialsError...` | 没有 ADC | `gcloud auth application-default login` |
| 创建实例报 403 | 项目未启用 Compute API | 重跑 `start.sh`；标记文件存在时先删 `.gcp_free_initialized` |
| `[警告] 查询结算账号失败: ...` | 项目未关联结算账号，或没有读取结算信息的权限 | 在控制台「结算」里把项目关联到结算账号 |
| `创建预算失败: ... Cloud Billing Budget API has not been used ...` | `billingbudgets.googleapis.com` 刚启用还没传播，或当前账号没有该结算账号的预算权限 | 等一分钟重跑菜单 `[10]`；权限需 Billing Account Administrator 或 Billing Account User |

## 创建实例

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `创建失败: <operation.error>` | GCP 拒绝请求 | 看 error 文本；常见是配额已占满、同名实例已存在、结算账号无效 |
| `[警告] 获取可用区失败: ...。将使用默认可用区 ...` | 查询可用区失败 | 自动回退，可继续 |
| 实例已「创建成功」但控制台看不到 | `wait()` 最多等约 2 分钟，超时提前返回 | 菜单 `[2]` 刷新状态；仍无则重试 |
| CPU 显示 `Unknown CPU Platform` | 平台信息在实例运行一段时间后才有 | 等 30 秒再看，或用菜单 `[3]` 观察轮询输出 |

## 远程执行（菜单 5 到 8）

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `[警告] 本机未发现 gcloud 或 ssh，无法执行远程脚本。` | 两种远程方式都缺 | 装 gcloud 或 ssh |
| `[警告] 未找到 ssh 命令，无法继续。` | 选了 SSH 直连但本机无 ssh | 装 OpenSSH，或改用 gcloud 方式 |
| `[警告] 该实例没有外网 IP，无法使用 SSH 直连。` | 实例没配外部地址 | 用 gcloud 方式，或重建实例 |
| `[警告] 远程脚本执行失败，退出码: N` | 脚本在实例内失败 | 看 N 前面打印的脚本日志；通常是网络或架构问题 |
| `error: curl or wget not found` | 实例里两种下载工具都没有 | 在实例内 `apt install curl` |
| `[警告] 上传失败，退出码: N` | `scp` 或 `gcloud compute scp` 失败 | 检查实例状态与外网 IP |
| `[警告] 找不到本地配置文件: ...` | 仓库缺 `config.dae` | 确认在仓库目录下运行 |

## Debian 换源

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `错误: 请以 root 用户运行此脚本` | 手动执行时没有 sudo | 加 `sudo`；通过菜单执行时不会遇到 |
| `=== 仍然有错误，请检查网络或尝试其他镜像 ===` | 镜像站不可达 | 换镜像（改 `scripts/apt.sh` 里的 URI），或跳过换源 |
| 换源后 `apt` 全挂 | 在 Ubuntu 上跑了 Debian 换源脚本 | 改回 `/etc/apt/sources.list`，或用快照恢复 |

## dae

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `error: This script only support Linux!` | 在非 Linux 上执行 | 只能在实例里跑 |
| `error: dae doesn't support any container, stop installation.` | 检测到容器环境 | dae 需要内核级能力，容器里装不了 |
| `error: The architecture is not supported.` | `uname -m` 不在支持列表 | 见 `scripts/dae.sh` 的架构分支 |
| `error: Failed to get the latest version of dae!` | 访问 `api.github.com` 失败 | 检查实例出网；可改用脚本的 CDN 模式 |
| `error: The checksum of the downloaded file does not match!` + Local/Remote SHA256 | 下载被截断或被篡改 | 重试；持续失败则换网络 |
| `error: The checksum of the downloaded GeoIP database does not match!` | 本地 `geoip.dat` 与 `.sha256sum` 不一致 | 仓库侧由 CI 自动同步；本地改动后跑 `bash scripts/build_geoip.sh` 重生成 |
| `Failed to start dae!` + `You should check your configuration file...` | 配置语法错 | 实例里 `dae validate -c /usr/local/etc/dae/config.dae` |
| `No service installed beacuse of missing Systemd/OpenRC` | 系统没有服务管理器 | 手动写服务，或换标准镜像 |

## 流量监控

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `错误：无法自动检测到网卡名称，请手动修改脚本中的 INTERFACE 变量。` | 默认路由解析不到网卡 | 在生成的 `/root/check_traffic.sh` 里写死网卡名 |
| `状态: [正常] 流量未超限。` | 正常 | 无需处理 |
| `状态: [警告] 流量已超限，正在应用防火墙规则...` | 当月出站超 180 GB | 月初自动解锁，或手动清 iptables |
| 关机后再也起不来 | 装的是 `net_shutdown.sh` | 到控制台或 `gcloud compute instances start` 手动开机 |
| 两个脚本都装过，行为异常 | 后装的覆盖了 `/root/check_traffic.sh` | 重新安装想要的那个 |

## 删除

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `已取消删除操作。` | 确认字符串不是大写 `DELETE` | 重来一次，逐字输入 |
| `[警告] 实例删除失败: ...` | 权限或状态问题 | 控制台删除实例 |
| `[信息] 实例不存在，已跳过删除。` | 已经删过 | 继续，脚本会清理剩余资源 |

## 网络与代理

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| `等待操作中断（1/5）: ... ProxyError ...` | 本机代理或网络抖动，请求没到 GCP | 程序自动重试 5 次；持续出现就检查代理进程 |
| `[警告] 网络中断，无法确认关机结果。稍后重跑菜单 [3] 继续。` | 重试耗尽，operation 状态未知 | 重跑同一菜单，`[3]` 会先读实例状态 |
| `[警告] 本次操作中止: ...` | 菜单内部异常被捕获 | 按文本处理后重试，不需要重启程序 |

刷 CPU 时网络中断，实例可能停在 `TERMINATED`。重跑菜单 `[3]` 会先启动再检测，不需要手工开机。

## 自动更新相关

| 你看到 | 原因 | 处理 |
| --- | --- | --- |
| geoip workflow 两个月没跑 | GitHub 在公开仓库 60 天无活动后停用定时任务；keepalive 只在 workflow 还能运行时才起作用 | Actions 页面重新启用；此后 45 天无提交时 workflow 自行空提交续命 |
| bot 提交后 CI 没跑 | `GITHUB_TOKEN` 触发的 push 不触发其他工作流 | 预期行为，workflow 自己做 `sha256sum -c` |
| `[错误] 分片 ... 含非 CIDR 行、重复行，或去重后少于 N 条。` | 上游列表被截断或格式变化 | 检查 `cdnip.d/` 对应文件；必要时手工修 `akamai.txt` |

## 还不够

- 想知道每步在做什么：[step-by-step.md](step-by-step.md)
- 想弄清某个菜单的 GCP 调用：[gcp-py.md](gcp-py.md)
- 想知道远端脚本写了哪些文件：[scripts.md](scripts.md)
