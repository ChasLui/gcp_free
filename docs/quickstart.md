# 快速上手

目标：十分钟内拿到一台能用的 GCP 免费实例。不解释原理，只给最短路径。

文中的输出是示意：项目 ID、IP、可用区名随环境变化，颜色码已去掉。对着屏幕比对时只看关键字，不要逐字符匹配。

## 你会得到什么

| 项目 | 说明 |
| --- | --- |
| 一台虚拟机 | Always Free 的 `e2-micro`，位于 `us-west1`、`us-central1`、`us-east1` 之一 |
| 一个代理（可选） | 菜单 `[6]` 安装 dae，菜单 `[7]` 上传配置并启动 |
| 流量保护 | 菜单 `[8]` 装监控脚本，超额自动封锁入站或直接关机 |
| 账单提醒 | 菜单 `[10]` 在结算账号上建 1 美元预算，出现任何扣费就发邮件 |

## 开始之前

1. 有 GCP 账号，并已绑定结算账号（试用赠金状态也可以）。
2. 能在浏览器登录 [Cloud Console](https://console.cloud.google.com/)。
3. 一个终端：macOS 或 Linux 自带；Windows 用 WSL 或 Git Bash。

建议直接在 Cloud Shell 里操作，`gcloud`、网络、Python 都已就绪。

## 第一步：拿到工具并启动

在 Cloud Shell 或本机终端执行：

```bash
git clone https://github.com/ChasLui/gcp_free && cd gcp_free
bash start.sh
```

首次运行会启用 GCP API、准备依赖。看到项目列表后，输入对应数字选中你的项目。

> 本机运行需要先装 `gcloud` 与 `uv`，并执行过 `gcloud auth application-default login`。Cloud Shell 里同样需要跑一次这条登录命令。

## 第二步：创建实例

主菜单输入 `1`，然后依次选：

| 提示 | 建议 |
| --- | --- |
| `请选择部署区域` | 选 `俄勒冈 (Oregon) [推荐]`，即 `us-west1` |
| `请选择可用区` | 列表里任意 `UP` 的可用区，通常选第一个 |
| `请选择操作系统` | `Debian 12 (Bookworm)`，后续的换源与监控脚本都按 Debian 适配 |

等待 30 到 60 秒，出现这一行就成功了：

```text
[成功] 实例 'free-tier-vm' 已创建！
外部 IP 地址: 34.xxx.xxx.xxx
```

## 第三步：安装 dae 代理（可选）

1. 菜单输入 `6`。
2. 提示 `是否使用 gcloud compute ssh 远程执行? (Y/n):` 时直接回车。
3. 安装脚本自动识别架构、下载 dae、注册服务。

然后菜单输入 `7`，把仓库里的 `config.dae` 上传并启动。

## 第四步：加流量保护（强烈建议）

菜单输入 `8`，再选：

| 选项 | 效果 | 适合 |
| --- | --- | --- |
| `1` | 当月出站超 180 GB 时封锁入站，只留 SSH | 还要进机器维护 |
| `2` | 当月出站超 180 GB 时直接关机 | 只关心别产生账单 |

两个脚本不要同时装。

## 验证

| 检查 | 怎么看 |
| --- | --- |
| 实例在跑 | 菜单 `[2]`，状态应为绿色 `RUNNING` |
| dae 在跑 | SSH 进实例后 `systemctl status dae` |
| 流量统计 | SSH 进实例后 `vnstat --oneline b` |

## 最省事的完整序列

熟悉之后，一次会话可以连做：`1` → 选区域/可用区/系统 → `2` → `6` → `7` → `8` → `1` → `0`。

## 接下来读什么

- 想照着屏幕一步步操作：[step-by-step.md](step-by-step.md)
- 卡在某个报错：[troubleshooting.md](troubleshooting.md)
- 想弄清每个菜单背后的 GCP 调用：[gcp-py.md](gcp-py.md)
