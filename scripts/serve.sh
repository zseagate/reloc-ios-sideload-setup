#!/usr/bin/env bash
# 启动本地更新平台 HTTP 服务（AltStore / SideStore 可直接添加此源）
# 用法: ./scripts/serve.sh [端口]     默认 8787
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${1:-${PORT:-8787}}"

lan_ip() {
  local ip
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1)
  [ -z "$ip" ] && ip=$(hostname -I 2>/dev/null | awk '{print $1}')
  printf '%s' "${ip:-127.0.0.1}"
}

IP="$(lan_ip)"
# 按当前局域网 IP 重建 source.json，避免换网络后下载地址失效
BASE_URL="http://$IP:$PORT" PORT="$PORT" "$ROOT/scripts/update.sh" --source-only >/dev/null

cat <<EOF
Reloc 本地更新平台已启动
  源地址   : http://$IP:$PORT/data/source.json
  IPA 目录 : http://$IP:$PORT/releases/
  本机调试 : http://127.0.0.1:$PORT/data/source.json
  在 AltStore/SideStore -> 浏览 -> 添加源，粘贴上面的源地址
  Ctrl+C 停止
EOF

cd "$ROOT" && exec python3 -m http.server "$PORT" --bind 0.0.0.0
