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

check_shard() {
  local file=$1 minimum=$2
  if ! awk -v min="$minimum" '
    /^([0-9]{1,3}\.){3}[0-9]{1,3}\/(3[0-2]|[12]?[0-9])$/ {
      if ($0 in seen) { bad = 1 } else { seen[$0] = 1; count++ }
      next
    }
    { bad = 1 }
    END { exit (bad || count < min) }
  ' "$file"; then
    echo "[错误] 分片 $file 含非 CIDR 行、重复行，或去重后少于 $minimum 条。" >&2
    exit 1
  fi
}

check_shard cdnip.d/akamai.txt 19
check_shard cdnip.d/cloudflare.txt 10
check_shard cdnip.d/fastly.txt 10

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
