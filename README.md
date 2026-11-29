# GCP Free 工具集

用于管理 GCP 免费实例的脚本集合，提供创建实例、刷 AMD CPU、配置防火墙、换源、安装 dae，以及远程安装流量监控脚本等功能。

创建免费实例需要绑定结算账号，也就是说目前应该处于试用赠金或者付费账号状态。

## 功能概览

- 创建/选择 GCP 免费实例
- 刷 AMD CPU
- 配置防火墙规则
- 换源、安装 dae、上传 `config.dae`
- 远程安装流量监控脚本（iptables 监控 / 超额自动关机）

## 快速开始（推荐）

打开 <https://console.cloud.google.com/>，在右上角点击 Cloud Shell，在 Cloud Shell 服务器运行：

```bash
# 初次运行
git clone https://github.com/ChasLui/gcp_free && cd gcp_free && bash start.sh
# 再次运行
cd ~/gcp_free && bash start.sh
```

## 环境要求

- 已安装 Google Cloud SDK（`gcloud`）
- 已登录并具备对应项目权限，建议先执行 `gcloud auth application-default login`
- Python 3

## 本地运行

使用 `start.sh` 自动初始化环境：

```bash
bash start.sh
```

首次运行会：

1. 启用所需 GCP API
2. 创建并进入 venv
3. 按 `requirements.txt` 安装依赖
4. 执行 `gcp.py`

再次运行只会进入 venv 并执行 `gcp.py`。

## 手动运行

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python gcp.py
```

## 文档

根目录这份 README 只覆盖上手。原理与逐条命令说明在 [`docs/`](docs/README.md)：

- [docs/gcp-py.md](docs/gcp-py.md)：每个菜单命令与子命令的调用细节和设计取舍
- [docs/scripts.md](docs/scripts.md)：四个远端脚本改了什么，流量口径怎么算
- [docs/architecture.md](docs/architecture.md)：启动、认证、下发链路与远端落盘位置

## 脚本说明

- `gcp.py`: 主控制脚本
- `gcp_ips.py`: 生成 GCP 免费区域合并后的 IP 段列表
- `config.dae`: dae 配置模板
- `scripts/apt.sh`: 换源脚本
- `scripts/dae.sh`: 安装 dae
- `scripts/net_iptables.sh`: 流量监控（iptables）
- `scripts/net_shutdown.sh`: 超额自动关机

## 流量监控口径

两个监控脚本都读取 `vnstat --oneline b` 的第 10 个字段，即**当月出站流量**，阈值 180 GB。180 GB 对应 Standard Tier 每个区域每月 200 GB 的免费出站额度，创建实例时选的 `STANDARD` 网络层就是为它。

两者都会重置 vnstat 数据库，但时机不同：`net_shutdown.sh` 在触发关机前重置，`net_iptables.sh` 在每月 1 号 00:00 重置并解锁。差异与全部口径见 [docs/scripts.md](docs/scripts.md)。

## 分发源

`gcp.py` 与 `scripts/dae.sh` 默认从本仓库的 `master` 分支拉取远程脚本。改用其他 fork 时，覆盖环境变量即可：

```bash
export GCP_FREE_REPO=owner/repo
export GCP_FREE_BRANCH=master
```

两个变量对 `gcp.py` 与 `scripts/dae.sh` 同时生效。注意 `gcp.py` 用 `sudo bash` 下发脚本，环境变量不会传递到远端，因此 `dae.sh` 的覆盖只在直接执行 `curl … | sudo -E bash` 时起作用；默认值已指向本仓库，正常使用无需设置。

## 开发校验

```bash
shellcheck start.sh scripts/*.sh
ruff check .
markdownlint-cli2 '**/*.md'
bash -n start.sh scripts/*.sh
```

CI 在每次 push 与 PR 时运行同样的检查，见 `.github/workflows/ci.yml`。

## 常见问题

- 如果 `start.sh` 报错提示未找到 venv，可删除 `.gcp_free_initialized` 后重新初始化。
