# AGENTS.md

本文件是本仓库的 agent 工作约定。与全局 AGENTS.md 冲突时，以本文件为准。

## 仓库定位

这是 [fatekey/gcp_free](https://github.com/fatekey/gcp_free) 的 fork。远程脚本经 `gcp.py` 用 raw URL 下发到 GCP 实例并以 root 执行。

## 不变量

1. `gcp.py` 的 `GITHUB_REPO`/`GITHUB_BRANCH` 与 `scripts/dae.sh` 的 `geoip_url` 必须指向本 fork（`ChasLui/gcp_free`），并支持 `GCP_FREE_REPO`/`GCP_FREE_BRANCH` 覆盖。改动任一处时同步另一处，分支变量也要同步。
2. 流量监控读取 `vnstat --oneline b` 的第 10 个字段（当月 TX），不是第 5 个字段（当日 TX）。两个监控脚本必须一致。
3. 脚本内的 heredoc 生成 `/root/check_traffic.sh` 与 `/root/reset_network.sh`。heredoc 内的变量必须写成 `\$`，保持外层不展开。
4. 远程脚本以 root 执行，保留 root 检查。
5. 改动菜单项、远程脚本行为或流量口径时，同步 `docs/` 对应文件。文档写调用与路径，不写实现流水账。
6. 依赖统一走 `uv run --no-project --with-requirements requirements.txt`，不在仓库内建 venv。`start.sh` 是标准入口，`gcp.py` 的缺库提示、README 手动命令与 `start.sh` 三者必须保持一致。
7. `cdnip.txt`、`geoip.dat`、`geoip.dat.sha256sum` 由 `scripts/build_geoip.sh` 生成，不手改。`cdnip.d/akamai.txt` 是唯一人工维护的分片，其余两片由 `--fetch` 从官方地址刷新。

## 校验

改动后运行：

```bash
shellcheck start.sh scripts/*.sh
bash -n start.sh scripts/*.sh
sh -n scripts/dae.sh
ruff check .
actionlint .github/workflows/*.yml
markdownlint-cli2 '**/*.md'
hadolint Dockerfile
python3 -c "import json; json.load(open('.devcontainer/devcontainer.json'))"
```

CI 见 `.github/workflows/ci.yml`。

## 风格

- shell 脚本 4 空格缩进，`start.sh` 2 空格；重定向两侧留空格（`> /dev/null`）。
- Python 遵循 `pyproject.toml` 中的 ruff 配置。
- 不要引入新依赖，除非同时更新 `requirements.txt`。
