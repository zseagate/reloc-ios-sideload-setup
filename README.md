# Reloc iOS 侧载折腾实录 · 避坑指南

> 把 **Reloc（iOS 本机虚拟外设定位模拟）** 装进 iPhone/iPad 的完整记录：
> iloader 侧载 → Apple ID 登录 → 设备配对 → 签名证书 → SideStore 安装 → 本地更新平台。
>
> 本仓库 = **折腾实录 + 避坑清单 + 可复用的本地更新平台脚本**。文中所有账号、密码均脱敏。

---

## 一、这是什么

- **目标 App**：[Reloc](https://github.com/Reukix/Reloc) —— 运行在 iPhone/iPad 本机的**外设级定位模拟**工具（iAP2 / MFi-v3 / NMEA-0183），无需电脑、无需 VPN/代理回环，iOS 16+。
- **安装方式**：Reloc 提供的是**未签名 IPA**，需要自签侧载。本次使用 **[iloader](https://github.com/nab138/iloader)** 一键安装 **SideStore**，再用 **SideStore** 在手机上侧载/续签 Reloc。
- **配套**：电脑端**本地更新平台**（`scripts/`），自动从 GitHub 镜像 IPA、生成 AltStore/SideStore 兼容源，并每 7 天提醒续签。

### 链路总览

```
上游 GitHub Release（未签名 Reloc.ipa）
        │  update.sh 自动镜像 + sha256 校验
        ▼
电脑本地更新平台（releases/ + data/source.json + 局域网 HTTP）
        │  AltStore/SideStore 添加源
        ▼
SideStore（手机端侧载工具，Apple ID 签名）
        │  安装 / 7 天续签
        ▼
iPhone/iPad 上的 Reloc（虚拟定位）
```

---

## 二、前置准备

| 项 | 要求 |
| :--- | :--- |
| 设备 | iPhone / iPad，**iOS / iPadOS 16.0+**，已设锁屏密码 |
| 开发者模式 | 设置 → 隐私与安全性 → 开发者模式，开启并重启 |
| 电脑 | Windows / macOS / Linux；Windows 需 **iTunes + Apple Mobile Device Support**（务必 Apple 官网版，勿用 Microsoft Store 版） |
| 网络 | 直连、无 VPN/代理干扰；系统时间自动同步 |
| 账号 | Apple ID（开启双重验证），免费即可 |

---

## 三、折腾实录与避坑

按实际踩坑顺序记录。**每一条都是实测问题 → 原因 → 解决**。

### 3.1 升级到 iloader 2.4.3 后无法登录 Apple ID

- **报错**：`Auth error -22410: This action could not be completed. Try again.`
- **原因**：iloader 改用**当前 Mac 的真实客户端标识**，而本地仍保留**旧版 Anisette 状态**（旧 `adi.pb`/服务器凭据），两者不兼容。
- **解决**：iloader 设置里 **Reset Anisette State** → 完全退出重开 → 重新登录。**旧状态 + 新标识** 必须一起换掉，缺一不可。
- **备选**：若用 SideStore 内置 Anisette，关掉 **On-Device Anisette**，选择固定服务器并 **关闭自动轮换**，再 **Reset adi.pb**。

> 相关上游 issue：nab138/iloader#1304、#1205、#1243。

### 3.2 设备配对失败：missing PairRecordData

- **报错**：`Failed to get pairing record for device: unexpected response from device: missing PairRecordData in pair record response`
- **原因**：iPhone **未解锁 / 未接受信任 / 开发者模式未真正生效**，或 Windows 的 **Apple Mobile Device Support 过旧**。
- **解决（按概率排序）**：
  1. **解锁 iPhone 回主屏**，接受可能出现的 **2 次** Trust 提示；
  2. **更新/修复 Apple Device Support**（iTunes 官网版），重启电脑；
  3. 确认 **开发者模式** 已开启并重启过；
  4. 换**原装/认证数据线**、换 USB 口、或换一台电脑。

> 相关上游 issue：nab138/iloader#405、#418、#792、#1335、#1346。

### 3.3 证书请求失败：Reached max attempts to request certificate

- **报错**：`Failed to retrieve certificate identity → Reached max attempts to request certificate`
- **原因**：免费 Apple ID 的**开发证书/App ID 数量上限**（通常各 2 个），或**撤销弹窗被忽略**导致重试耗尽。
- **解决**：进入 iloader 的 **Certificates / 证书管理**，**撤销不再使用的旧证书**，必要时清理 **App IDs**；重试时**留意并确认撤销弹窗**。
- **备注**：`curl -Iv https://developerservices2.apple.com` 能通不代表 iloader 一定成功，要结合 Debug 日志看业务层。

### 3.4 多个接口报 “error sending request for url”

- **涉及**：`developerservices2.apple.com`（证书/App 组）、`mac-ani.jkcoxson.com`（Anisette）、`gsa.apple.com`（登录/GrandSlam）。
- **判断**：这是**网络/代理/DNS/防火墙**在干扰 iloader 的 HTTPS 请求，不是某个 Apple 服务坏了。
- **解决**：关 VPN/代理/网络过滤 → 换网络（手机热点）→ 系统时间自动同步 → 看 Debug 日志确认底层错误（`timed out`/`reset`/`tls`/`dns`）。
- **工具**：`curl -Iv <url>` 先验证主机可达性。

### 3.5 SideStore 提示需要开启开发者模式

- **解决**：设置 → 隐私与安全性 → **开发者模式** → 开启 → **重启** → 解锁后点 **打开** 并输密码。
- 若找不到：先把设备连电脑触发一次配对/安装，回设置顶部搜索“开发者模式”。

### 3.6 本地源地址拼写错误

- **现象**：日志显示 `GET /date/source.json` 404。
- **原因**：把 `/data/` 错打成 `/date/`。
- **解决**：`http://<电脑IP>:8787/**data**/source.json`（`data`，不是 `date`）。**直接复制脚本打印的地址最稳**。

### 3.7 LiveContainer+SideStore.ipa 下载解码失败

- **报错**：`error decoding response body for url (https://release-assets.githubusercontent.com/...ipa)`
- **原因**：下载中断，或 **GitHub 预签名下载链接已过期**（URL 里有 `se=...` 过期时间）。
- **解决**：在 iloader 里**重新尝试**（会拿新链接）；仍失败则**用浏览器手动下载 IPA**，再走“安装本地 IPA”。

---

## 四、本地更新平台（可复用）

> 电脑端小工具：镜像上游 IPA、生成 AltStore/SideStore 兼容源、7 天续签提醒。

```bash
# 1) 同步：检查上游 Release → 下载/校验 IPA → 重建 data/source.json
bash scripts/update.sh

# 2) 起服务：默认 8787 端口，打印局域网源地址
bash scripts/serve.sh

# 3) 手机 AltStore/SideStore → 浏览 → 添加源：
#    http://<电脑局域网IP>:8787/data/source.json
```

- `update.sh --check`：只检查，有新版本退出码 3。
- `update.sh --source-only`：换网络后按新 IP 重建源地址，不联网。
- 文件落在 `releases/`（IPA 镜像）、`data/`（`project.json`/`source.json`/`state.json`/`releases.json`）、`logs/update.log`。
- **7 天节奏**：免费 Apple ID 签名 7 天过期，需要每周在 SideStore/AltStore 续签；配合定时任务可自动提醒。

### 目录结构

```
reloc-ios-sideload-setup/
├── README.md
├── docs/                  # 配图/流程图（仓库内只留指向说明）
├── scripts/
│   ├── update.sh          # 检查上游 → 镜像 IPA → 重建源
│   └── serve.sh           # 启动局域网源服务
└── LICENSE                # AGPL-3.0（与 Reloc 一致，说明性文档随附）
```

---

## 五、换电脑恢复（仅靠仓库即可）

仓库已**自包含**：内置种子 IPA（`releases/Reloc-1.0.7.ipa`）与图标（`data/icon.png`），上游停更也能恢复。

```bash
git clone https://github.com/zseagate/reloc-ios-sideload-setup.git
cd reloc-ios-sideload-setup
bash scripts/restore.sh     # 优先从上游同步；上游不可用则用种子 IPA 兜底
bash scripts/serve.sh       # 打印局域网源地址，AltStore/SideStore 添加源
```

恢复后每 7 天续签提醒：在新电脑的 OpenCode 里，用 `scripts/automation-check.js` 的内容重建同名自动化即可（每 7 天检查上游并提醒）。

> 更快的办法：把原来整台机器的 `Reloc/` 目录拷过去，所有产物（IPA、data、logs、源码快照）原样可用。

> ⚠️ 实测记录（2026-12-04）：上游 v1.0.7 Release 的 IPA 附件已被移除（`assets: []`），
> 本地镜像/种子 IPA 是当前唯一可用副本。若上游后续在新 Release 重新附上 IPA，
> `update.sh` 会自动镜像；未附上时以种子兜底。

---

## 六、免责声明与安全

- **许可证**：Reloc 为 **AGPL-3.0**，本仓库文档与脚本随附 AGPL-3.0；本地自用无碍，对外分发修改版需遵守。
- **仅限自用**：虚拟定位请勿用于欺诈、作弊等场景，遵守当地法律与平台规则。
- **脱敏**：文中不含任何真实 Apple ID / 密码 / 证书序列号。
- **风险**：侧载、开发者模式、信任证书均会降低设备安全性，请自行评估。

---

## 七、上游参考

- Reloc：<https://github.com/Reukix/Reloc>（iOS 虚拟定位）
- iloader：<https://github.com/nab138/iloader>（一键侧载工具）
- AltStore：<https://altstore.io/>（侧载/续签，Windows 需 iTunes + iCloud）
- SideStore：<https://sidestore.io/>
