# GCP Free 工具集

[![ci](https://github.com/ChasLui/gcp_free/actions/workflows/ci.yml/badge.svg)](https://github.com/ChasLui/gcp_free/actions/workflows/ci.yml)

用于管理 GCP 免费实例的脚本集合，提供创建实例、刷 AMD CPU、配置防火墙、换源、安装 dae，以及远程安装流量监控脚本等功能。

创建免费实例需要绑定结算账号，也就是说目前应该处于试用赠金或者付费账号状态。

## 功能概览

- 创建/选择 GCP 免费实例
- 刷 AMD CPU
- 配置防火墙规则
- 换源、安装 dae、上传 `config.dae`
- 远程安装流量监控脚本（iptables 监控 / 超额自动关机）
- 设置结算预算提醒（任何扣费超额发邮件）

## 快速开始（推荐）

打开 <https://console.cloud.google.com/>，在右上角点击 Cloud Shell，在 Cloud Shell 服务器运行：

```bash
# 初次运行
git clone https://github.com/ChasLui/gcp_free && cd gcp_free && bash start.sh
# 再次运行
cd ~/gcp_free && bash start.sh
```

启动后先选项目，再按菜单操作。每一步要输入什么、会看到什么，见 [docs/quickstart.md](docs/quickstart.md) 与 [docs/step-by-step.md](docs/step-by-step.md)。

## 环境要求

- 已安装 Google Cloud SDK（`gcloud`）
- 已登录并具备对应项目权限，建议先执行 `gcloud auth application-default login`
- [uv](https://docs.astral.sh/uv/)：解析并缓存 Python 依赖
- Python 3：由 uv 在 PATH 中查找，找不到时自行下载。用 mise 时仓库根的 `.mise.toml` 已固定 `python` 3.13 与 `uv` 0.11，首次进入目录需执行一次 `mise trust`。

## 本地运行

使用 `start.sh`：

```bash
bash start.sh
```

首次运行会：

1. 启用所需 GCP API
2. 用 `uv run` 按 `requirements.txt` 准备依赖环境
3. 执行 `gcp.py`

再次运行只做第 3 步，依赖直接命中 uv 缓存。

## 手动运行

```bash
uv run --no-project --with-requirements requirements.txt python gcp.py
```

不建 venv。uv 把环境缓存在自己的目录，路径含冒号（例如 `~/.x-repo/github.com/git@github.com:ChasLui/...`）也不会触发 Python 3.13 的 venv 路径限制。

## Docker

镜像从 `python:3.13-slim` 起步，再装 `google-cloud-cli` 与 `uv`，构建时把 `requirements.txt` 的依赖烘焙进 uv 缓存，启动不联网装包。基础镜像与 gcloud 包都有 arm64 与 amd64 版本，Apple Silicon 上无需模拟层。代价是首次构建约 7 分钟、镜像约 300 MB，大头是 90 MB 的 gcloud 安装包；之后改代码只重建最后的 `COPY` 层。

```bash
docker build -t gcp-free .
docker run --rm -it -v ~/.config/gcloud:/root/.config/gcloud gcp-free
```

挂载 `~/.config/gcloud` 复用宿主机已有的 gcloud 登录与 ADC，避免容器内重新认证。

`master` 分支的 CI 在 lint 通过后构建镜像并推到 `ghcr.io/chaslui/gcp_free`（标签为 `latest` 与短 commit sha），PR 只构建不推送。推送需要仓库的 Actions 权限能写 Packages（Settings → Actions → General 里选 Read and write）；推到 ghcr 的包默认私有，要公开拉取需在 Packages 设置里改成 public，私有状态下先 `docker login ghcr.io`。不发布也能用：直接本地 `docker build`。

仓库带 `.devcontainer/devcontainer.json`，用 VS Code 或 Dev Containers CLI 打开时自动构建同一镜像，并挂载同一目录。它用 `build` 而不是引用 ghcr 镜像，因此不需要包权限，改 Dockerfile 立即生效。

## 文档

根目录这份 README 只覆盖上手。更细的说明在 [`docs/`](docs/README.md)：

### 照着做

- [docs/quickstart.md](docs/quickstart.md)：十分钟跑通，建实例、装 dae、加流量保护
- [docs/step-by-step.md](docs/step-by-step.md)：按屏幕顺序走一遍，每步说明要输入什么、会看到什么
- [docs/troubleshooting.md](docs/troubleshooting.md)：按报错原文查原因与处理

### 想弄懂原理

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

## GeoIP 自动更新

`cdnip.txt`、`geoip.dat`、`geoip.dat.sha256sum` 由 `scripts/build_geoip.sh` 生成，不要手改。分片放在 `cdnip.d/`：Cloudflare 与 Fastly 两份由脚本 `--fetch` 从官方地址刷新，Akamai 一份人工维护。

`.github/workflows/geoip.yml` 每周一自动跑一次全流程，有变化就提交回 `master`，没变化直接结束。手动触发：`gh workflow run geoip.yml`。

## 开发校验

```bash
shellcheck start.sh scripts/*.sh
bash -n start.sh scripts/*.sh
ruff check .
markdownlint-cli2 '**/*.md'
actionlint .github/workflows/*.yml
hadolint Dockerfile
python -c "import json; json.load(open('.devcontainer/devcontainer.json'))"
docker build -t gcp-free .
```

CI 在推送到 `master` 与发起 PR 时运行同一套检查，见 `.github/workflows/ci.yml`；lint 通过后再构建镜像（PR 只构建，不推送 ghcr）。

## 常见问题

- `start.sh` 报「未找到 uv」时安装 uv，或直接用 `uv run --no-project --with-requirements requirements.txt python gcp.py`。
- 初始化中断后要重来：删掉 `.gcp_free_initialized` 再运行。
