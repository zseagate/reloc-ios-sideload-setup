#!/usr/bin/env bash
# 在新电脑上从仓库恢复 Reloc 本地更新平台
# 仓库自带种子 IPA（releases/Reloc-1.0.7.ipa）与图标，即使上游停更也能恢复
# 用法: bash scripts/restore.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }

SEED="$(ls releases/*.ipa 2>/dev/null | head -1 || true)"

if bash scripts/update.sh; then
  log "已从上游同步完成"
else
  log "上游不可用（停更/断网），改用仓库内置种子 IPA"
  [ -n "$SEED" ] || { log "releases/ 下没有 IPA，无法恢复"; exit 2; }
  ROOT="$ROOT" python3 - "$SEED" <<'PY'
import json, os, plistlib, sys, zipfile, hashlib

seed = sys.argv[1]
root = os.environ["ROOT"]
with zipfile.ZipFile(seed) as z:
    name = next(n for n in z.namelist()
                if n.startswith("Payload/") and n.count("/") == 2 and n.endswith(".app/"))
    d = plistlib.loads(z.read(name + "Info.plist"))
bundle = d.get("CFBundleIdentifier", "dev.reloc.ios")
version = d.get("CFBundleShortVersionString", "0.0.0")
tag = f"v{version}"
size = os.path.getsize(seed)
sha = hashlib.sha256(open(seed, "rb").read()).hexdigest()

manifest = {}
p = os.path.join(root, "data", "releases.json")
if os.path.exists(p):
    with open(p, encoding="utf-8") as f:
        manifest = json.load(f)
manifest[tag] = {
    "tag": tag, "version": version, "publishedAt": "seed",
    "file": os.path.basename(seed), "size": size, "sha256": sha,
    "bundleIdentifier": bundle, "build": d.get("CFBundleVersion", ""),
    "notes": "仓库内置种子 IPA（上游停更时兜底）",
}
os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=2)
print(f"seeded releases.json: {tag} ({bundle})")
PY
  bash scripts/update.sh --source-only || { log "重建源失败"; exit 2; }
fi

cat <<'EOF'

恢复完成。接下来：
  1. 启动服务:  bash scripts/serve.sh        （打印局域网源地址）
  2. 手机 AltStore/SideStore → 浏览 → 添加源，粘贴源地址
  3. 安装 Reloc；之后每 7 天在 AltStore/SideStore 刷新续签
EOF
