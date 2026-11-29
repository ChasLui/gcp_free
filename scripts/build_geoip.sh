#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$(dirname "$SCRIPT_DIR")"

GEOIP_VERSION="${GEOIP_VERSION:-202611080027}"
FETCH=0
[[ ${1:-} == "--fetch" ]] && FETCH=1

if [[ $FETCH == 1 ]]; then
  curl -fsSL https://www.cloudflare.com/ips-v4 -o cdnip.d/cloudflare.txt
  curl -fsSL https://api.fastly.com/public-ip-list |
    python3 -c 'import json,sys; [print(addr) for addr in json.load(sys.stdin)["addresses"] if ":" not in addr]' \
      > cdnip.d/fastly.txt
fi

awk '{ print }' cdnip.d/akamai.txt cdnip.d/cloudflare.txt cdnip.d/fastly.txt > cdnip.txt

if ! command -v go > /dev/null 2>&1; then
  echo "[错误] 未找到 go，请安装 Go 1.26 或更高版本。" >&2
  exit 1
fi

GOTOOLCHAIN=auto go run "github.com/v2fly/geoip@${GEOIP_VERSION}" -c geoip_config.json

if command -v sha256sum > /dev/null 2>&1; then
  sha256sum geoip.dat > geoip.dat.sha256sum
else
  shasum -a 256 geoip.dat > geoip.dat.sha256sum
fi
