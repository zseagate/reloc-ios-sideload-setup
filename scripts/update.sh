#!/usr/bin/env bash
# Reloc 本地更新平台 - 拉取上游 Release、镜像 IPA、生成 AltStore 源
# 用法:
#   ./scripts/update.sh              检查并下载最新版，重建本地源
#   ./scripts/update.sh --check      只检查是否有新版本 (有新版本退出码 3)
#   ./scripts/update.sh --source-only 用已有文件重建 source.json（不联网）
set -uo pipefail

REPO="Reukix/Reloc"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="$ROOT/data"
REL_DIR="$ROOT/releases"
LOG="$ROOT/logs/update.log"
PORT="${PORT:-8787}"
BASE_URL="${BASE_URL:-}"      # 可手动指定，例如 http://192.168.1.10:8787
MODE="${1:-update}"

mkdir -p "$CACHE" "$REL_DIR" "$ROOT/logs"
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOG"; }

api_get() {
  curl -fsSL --retry 3 --retry-delay 2 \
    -H 'User-Agent: reloc-local-updater' \
    -H 'Accept: application/vnd.github+json' \
    "https://api.github.com/repos/$REPO/$1"
}

lan_ip() {
  local ip
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1)
  [ -z "$ip" ] && ip=$(hostname -I 2>/dev/null | awk '{print $1}')
  printf '%s' "${ip:-127.0.0.1}"
}

# 从 IPA 里读真实的 Bundle ID / 版本号
ipa_info() {
  python3 - "$1" <<'PY'
import plistlib, sys, zipfile
path = sys.argv[1]
out = {"bundleIdentifier": "", "version": "", "build": "", "name": ""}
try:
    with zipfile.ZipFile(path) as z:
        name = next(n for n in z.namelist() if n.startswith("Payload/") and n.count("/") == 2 and n.endswith(".app/"))
        p = z.read(name + "Info.plist")
        d = plistlib.loads(p)
        out.update({
            "bundleIdentifier": d.get("CFBundleIdentifier", ""),
            "version": d.get("CFBundleShortVersionString", ""),
            "build": d.get("CFBundleVersion", ""),
            "name": d.get("CFBundleDisplayName") or d.get("CFBundleName") or "",
        })
except Exception as e:
    print(f"ipa_info: {e}", file=sys.stderr)
print("\t".join(out[k] for k in ("bundleIdentifier", "version", "build", "name")))
PY
}

# 生成 data/source.json + data/state.json
build_source() {
  BASE_URL="$BASE_URL" PORT="$PORT" ROOT="$ROOT" python3 - <<'PY'
import json, os, datetime

root = os.environ["ROOT"]
base = os.environ["BASE_URL"].rstrip("/") or f"http://{os.environ.get('_LAN_IP')}:{os.environ['PORT']}"
manifest_path = os.path.join(root, "data", "releases.json")
manifest = {}
if os.path.exists(manifest_path):
    with open(manifest_path, encoding="utf-8") as f:
        manifest = json.load(f)

versions = []
for tag, info in sorted(manifest.items(), key=lambda kv: kv[1].get("publishedAt", ""), reverse=True):
    f = os.path.join(root, "releases", info["file"])
    if not os.path.exists(f):
        continue
    versions.append({
        "version": info["version"],
        "date": info["publishedAt"],
        "localizedDescription": info.get("notes") or f"Reloc {tag}",
        "downloadURL": f"{base}/releases/{info['file']}",
        "size": info["size"],
        "sha256": info.get("sha256", ""),
    })

bundle = next((v.get("bundleIdentifier") for v in manifest.values() if v.get("bundleIdentifier")), "dev.reloc.ios")
# 图标优先用本地副本：官方仓库停更/删除也不影响源展示
icon_local = os.path.join(root, "data", "icon.png")
icon_url = f"{base}/data/icon.png" if os.path.exists(icon_local) else "https://raw.githubusercontent.com/Reukix/Reloc/main/docs/icon.png"
source = {
    "name": "Reloc 本地更新源",
    "identifier": "local.reloc.source",
    "subtitle": "本机镜像 · 7 天检查",
    "description": "Reloc 的本地镜像更新源，由 scripts/update.sh 自动从 GitHub 同步未签名 IPA，供 AltStore / SideStore 直接安装与续签。",
    "iconURL": icon_url,
    "headerURL": icon_url,
    "website": "https://github.com/Reukix/Reloc",
    "tintColor": "#0A84FF",
    "featuredApps": [bundle],
    "apps": [{
        "name": "Reloc",
        "bundleIdentifier": bundle,
        "developerName": "Reukix",
        "subtitle": "本机虚拟外设定位模拟",
        "localizedDescription": "通过系统 CoreAccessories 建立本机虚拟外设与 iAP2 端点，完成 MFi-v3 鉴权并以 NMEA-0183 报文注入定位。无需外设、无需电脑、无需代理回环。",
        "iconURL": icon_url,
        "tintColor": "#0A84FF",
        "category": "utilities",
        "versions": versions,
        "appPermissions": {"entitlements": [], "privacy": {}},
      }],
}
with open(os.path.join(root, "data", "source.json"), "w", encoding="utf-8") as f:
    json.dump(source, f, ensure_ascii=False, indent=2)

state = {
    "lastCheck": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
    "sourceURL": f"{base}/data/source.json",
    "baseURL": base,
    "versions": [v["version"] for v in versions],
}
with open(os.path.join(root, "data", "state.json"), "w", encoding="utf-8") as f:
    json.dump(state, f, ensure_ascii=False, indent=2)
print(f"source.json -> {base}/data/source.json  (versions: {', '.join(state['versions']) or 'none'})")
PY
}

export _LAN_IP="$(lan_ip)"
[ -z "$BASE_URL" ] && BASE_URL="http://$_LAN_IP:$PORT"

if [ "$MODE" = "--source-only" ]; then
  build_source
  exit 0
fi

log "检查上游 $REPO 最新 Release ..."
REL_JSON="$(api_get releases/latest)" || { log "查询 GitHub 失败"; exit 2; }

TAG="$(printf '%s' "$REL_JSON" | python3 -c 'import json,sys;print(json.load(sys.stdin)["tag_name"])')"
VERSION="${TAG#v}"
PUBLISHED="$(printf '%s' "$REL_JSON" | python3 -c 'import json,sys;print(json.load(sys.stdin)["published_at"])')"
NOTES="$(printf '%s' "$REL_JSON" | python3 -c 'import json,sys;print((json.load(sys.stdin).get("body") or "").strip())')"
ASSET_URL="$(printf '%s' "$REL_JSON" | python3 -c '
import json,sys
d=json.load(sys.stdin)
a=[x for x in d.get("assets",[]) if x["name"].lower().endswith(".ipa")]
print((a[0] if a else {}).get("browser_download_url",""))')"
ASSET_SIZE="$(printf '%s' "$REL_JSON" | python3 -c '
import json,sys
d=json.load(sys.stdin)
a=[x for x in d.get("assets",[]) if x["name"].lower().endswith(".ipa")]
print((a[0] if a else {}).get("size",0))')"
EXPECT_SHA="$(printf '%s' "$REL_JSON" | python3 -c '
import json,sys
d=json.load(sys.stdin)
a=[x for x in d.get("assets",[]) if x["name"].lower().endswith(".ipa")]
dg=(a[0] if a else {}).get("digest") or ""
print(dg.split(":",1)[1] if dg.startswith("sha256:") else "")')"

[ -z "$ASSET_URL" ] && { log "该 Release 没有 IPA 附件"; exit 2; }
log "最新版本: $TAG ($PUBLISHED)"

FILE="Reloc-${VERSION}.ipa"
DEST="$REL_DIR/$FILE"
NEED_DOWNLOAD=1
if [ -f "$DEST" ] && [ "$(stat -c%s "$DEST")" = "$ASSET_SIZE" ]; then
  if [ -z "$EXPECT_SHA" ] || [ "$(sha256sum "$DEST" | awk '{print $1}')" = "$EXPECT_SHA" ]; then
    NEED_DOWNLOAD=0
    log "本地已有完整 $FILE，跳过下载"
  fi
fi

if [ "$MODE" = "--check" ]; then
  if [ "$NEED_DOWNLOAD" = 1 ]; then
    log "发现新版本 $TAG（本地未镜像）"
    exit 3
  fi
  log "已是最新 $TAG"
  exit 0
fi

if [ "$NEED_DOWNLOAD" = 1 ]; then
  log "下载 $ASSET_URL -> releases/$FILE"
  curl -fsSL --no-progress-meter --retry 3 --retry-delay 2 -H 'User-Agent: reloc-local-updater' \
    -o "$DEST.part" "$ASSET_URL" || { log "下载失败"; rm -f "$DEST.part"; exit 2; }
  if [ -n "$EXPECT_SHA" ]; then
    GOT="$(sha256sum "$DEST.part" | awk '{print $1}')"
    [ "$GOT" = "$EXPECT_SHA" ] || { log "sha256 校验失败: $GOT"; rm -f "$DEST.part"; exit 2; }
  fi
  mv "$DEST.part" "$DEST"
  log "下载完成 $(du -h "$DEST" | cut -f1)"
fi

IFS=$'\t' read -r BUNDLE_ID IPA_VER IPA_BUILD IPA_NAME < <(ipa_info "$DEST" || true)
log "IPA: bundle=$BUNDLE_ID version=${IPA_VER:-?} build=${IPA_BUILD:-?}"

SHA="$(sha256sum "$DEST" | awk '{print $1}')"
ROOT="$ROOT" python3 - "$TAG" "$VERSION" "$PUBLISHED" "$FILE" "$ASSET_SIZE" "$SHA" \
  "${BUNDLE_ID:-dev.reloc.ios}" "${IPA_BUILD:-}" "$NOTES" <<'PY'
import json, os, sys
root = os.environ["ROOT"]
tag, version, published, file, size, sha, bundle, build, notes = sys.argv[1:10]
path = os.path.join(root, "data", "releases.json")
manifest = {}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
manifest[tag] = {
    "tag": tag, "version": version, "publishedAt": published,
    "file": file, "size": int(size), "sha256": sha,
    "bundleIdentifier": bundle, "build": build, "notes": notes,
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=2)
PY

build_source

# 同步上游源码快照（浅克隆，失败不影响主流程）
SRC="$ROOT/src/Reloc"
clone_src() {
  local i
  for i in 1 2 3; do
    git clone --depth 1 --quiet "https://github.com/$REPO.git" "$SRC" 2>>"$LOG" && return 0
    rm -rf "$SRC"
    sleep $((i * 3))
  done
  return 1
}
if [ ! -d "$SRC/.git" ]; then
  log "浅克隆上游源码 -> src/Reloc"
  clone_src || log "源码克隆失败（可忽略，下次重试）"
else
  git -C "$SRC" fetch --depth 1 --quiet origin 2>>"$LOG" \
    && git -C "$SRC" reset --hard --quiet FETCH_HEAD 2>>"$LOG" \
    && log "源码快照已更新" || log "源码更新失败（可忽略）"
fi

log "完成。本地源: $BASE_URL/data/source.json"
