#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

INIT_MARKER="${SCRIPT_DIR}/.gcp_free_initialized"

if ! command -v gcloud > /dev/null 2>&1; then
  echo "[错误] 未找到 gcloud，请先安装 Google Cloud SDK。" >&2
  exit 1
fi

if ! command -v uv > /dev/null 2>&1; then
  echo "[错误] 未找到 uv，请先安装：https://docs.astral.sh/uv/getting-started/installation/" >&2
  exit 1
fi

if [[ ! -f "$INIT_MARKER" ]]; then
  echo "[初始化] 正在启用所需的 GCP API..."
  gcloud services enable cloudresourcemanager.googleapis.com
  gcloud services enable compute.googleapis.com
  gcloud services enable billingbudgets.googleapis.com
  touch "$INIT_MARKER"
fi

exec uv run --no-project --with-requirements "${SCRIPT_DIR}/requirements.txt" python gcp.py
