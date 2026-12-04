// Reloc 7 天更新检查 —— OpenCode 自动化用（在新电脑的 OpenCode 里重建此自动化）
// 创建方式: automation.create({ name: "Reloc 7 天更新提醒", trigger: { type: "every", every: "7 days" }, action: { type: "code", code: <本文件内容> } })
const res = await fetch("https://api.github.com/repos/Reukix/Reloc/releases/latest", {
  headers: { "User-Agent": "reloc-local-updater", "Accept": "application/vnd.github+json" }
});
if (!res.ok) {
  return { send: { prompt: "⏰ ReLoc 7 天检查失败：GitHub API 返回 " + res.status + "。本地平台仍可用（种子 IPA 兜底），请手动运行 `bash <仓库路径>/scripts/update.sh`，并在 AltStore 中为 Reloc 续签（免费证书 7 天过期）。" } };
}
const rel = await res.json();
const latest = rel.tag_name;
const prev = (state && state.latest) || null;
const ipa = (rel.assets || []).find(a => a.name.toLowerCase().endsWith(".ipa")) || {};
const sizeMB = ipa.size ? (ipa.size / 1048576).toFixed(1) + " MB" : "未知大小";
const head = prev && prev !== latest
  ? "⏰ ReLoc 7 天更新：上游有新版本 " + latest + "（上次记录 " + prev + "）。"
  : "⏰ ReLoc 7 天提醒：上游仍为 " + latest + "。";
const prompt = head + "\n\n请依次处理：\n1. 运行 `bash <仓库路径>/scripts/update.sh`，把 IPA（" + sizeMB + "）镜像进本地源\n2. 需要时运行 `bash <仓库路径>/scripts/serve.sh`，并在 AltStore 中刷新源\n3. 提醒我重新签名续期：免费 Apple ID 签名 7 天过期，App 会打不开\n\n完成后回报当前版本号和本地源地址。";
return { state: { latest: latest, checkedAt: new Date().toISOString() }, send: { prompt: prompt } };
