# 穿云 1.35.2：内核上游安全相关修复清单（只列，不换内核）

本版**不换内核**：客户端仍用 `muse.core.version=5.0.0-chuanyun.25`（yywgov/muse-core 的 `muse` 分支，tag `v5.0.0-chuanyun.25` → `b5a932f5`）。
本文只整理上游自 muse-core 基线以来与安全 / 稳定性相关的修复，供下一次升级内核时逐条评估。整理日期 2026-12-18。

## 基线

| 项 | 基线（muse-core `muse`） | 上游现状（2026-12-18） |
|---|---|---|
| hiddify-core | 与 `hiddify/hiddify-core` `main` 的分叉点 `dbf3ffbf`（2026-10-11）；muse 自有 47 个提交 | `main` 之后又有 459 个提交 |
| hiddify-sing-box（子模块） | `96580534`，对应 sing-box **v1.15.0-alpha.7**（2026-09-22） | `555b5b4e`，对应 sing-box v1.15.0-beta.1 移植 |
| SagerNet/sing-box | v1.15.0-alpha.7 | 测试线 v1.15.0-beta.1（2026-12-12）；稳定线 v1.14.9（2026-12-11） |
| Go 工具链 | go 1.26.10（muse.20 已为 eMudhra / ECH 两个 CVE 升级） | hiddify-core `go 1.27.3`；sing-box 1.15.0 要求至少 Go 1.26.11 |

来源：GitHub API `repos/hiddify/hiddify-core/compare/main...yywgov:muse-core:muse`、
`repos/SagerNet/sing-box/commits?sha=testing&since=2026-09-22`、
`repos/hiddify/hiddify-core/commits?sha=main&since=2026-10-10`、sing-box releases 页
（https://github.com/SagerNet/sing-box/releases）。sing-box 各版本发布说明只写「Fixes and improvements」，下表按提交逐条列出。

「适用」一栏按穿云的用法判断：穿云只做客户端（本地 mixed / TUN 入站 + 各协议出站），标准内核构建已去掉 Tor、OpenVPN、OpenConnect（muse-core `66d82b15`）。

## 一、SagerNet/sing-box（testing 分支，v1.15.0-alpha.7 之后）

### 对穿云直接相关（建议下次升级优先带上）

| 提交 | 日期 | 内容 | 类别 | 适用 |
|---|---|---|---|---|
| `f41c2e62c` | 11-24 | 证书链为空时的公钥校验修复（Fix public key verification with empty certificate chain） | TLS 校验 | 高：出站 TLS 固定公钥 |
| `25d6a21f7` | 11-14 | REALITY 客户端改用配置的时钟与根证书池做会话时间与失败后证书检查 | REALITY 校验 | 高 |
| `08eaa2878` / `4286dc615` | 11-14 / 11-30 | REALITY 验证失败时的回落请求在握手内发出、改为异步，不再暴露异常连接特征 | REALITY 抗探测 | 高 |
| `39501357a` | 11-14 | REALITY ClientHello 不再删 X25519MLKEM768（与浏览器指纹一致） | 指纹 / 抗探测 | 中：muse.15 / muse.16 已按指纹处理，升级时以上游为准 |
| `0a03261e7` | 11-14 | REALITY 客户端版本号改发 1.8.2 | 兼容 | 中：muse.17 已改为 26.10.21，升级时需二选一 |
| `060f54a9a` | 11-25 | 屏蔽泄露的 eMudhra 中间 CA；naive 出站崩溃修复 | 证书信任 | 低：muse.20 已靠 Go 1.26.10 拒绝 |
| `73698e437` | 10-23 | 更新内置根证书 | 证书信任 | 中 |
| `b954b3563` | 12-03 | HelloRetryRequest 之后的 TLS 分片修复 | TLS | 中 |
| `ac752224f` | 12-01 | uTLS ALPS 扩展不一致修复（指纹可被识别） | 指纹 | 中 |
| `3e34bc176` | 11-14 | uTLS 升到 v1.9.0-alpha.1 | 依赖 | 中 |
| `b722a038e` / `586b48065` | 10-23 / 11-09 | TUN 回环保护覆盖 ICMP；链路本地地址不再被误判为回环 | TUN 防回环 | 高 |
| `9ab15aa20` | 12-13 | TUN TCP 泄漏、NAT 端口耗尽恢复、rp_filter 还原 | TUN 资源耗尽 | 高 |
| `f7e825881` | 12-13 | system 栈 TCP NAT 会话过期后仍占内存 | 内存 | 高 |
| `9e27f3413` | 11-16 | direct 出站 ICMP 套接字无上限（可被扫描耗尽，macOS 上曾致内核崩溃），改为超时回收 + 上限 1024 | 资源耗尽 | 高 |
| `08d57c150` | 12-07 | UDP / QUIC 嗅探资源耗尽；多记录 TLS 嗅探 | 资源耗尽 | 高 |
| `5c03f548d` | 11-27 | HTTP 与 mixed 入站限制请求头大小 | 本地入站 DoS | 中：本地 mixed 端口 |
| `ef408a1e1` | 11-25 | 关闭 TLS 的 VLESS / Trojan 崩溃 | 崩溃 | 高 |
| `f1a71152b` | 11-08 | 缓存连接 Read 与 Close 竞争 | 竞态崩溃 | 高 |
| `f0fbf236f` / `c95deb2ee` | 11-19 / 11-24 | 规则集更新与匹配的数据竞争；规则集启动顺序与关闭竞争 | 竞态 | 高（1.35.2 起规则集可更新） |
| `d553a2943` | 11-24 | DNS 反向映射污染；ECH 公开名匹配 | DNS / 分流 | 中 |
| `f2816c258` / `0d264e4ec` | 11-14 / 10-23 | 嗅探到的 ECH 公开名不再覆盖 DNS 映射域名；TLS 嗅探不把 IP 字面量当域名 | 分流正确性 | 中 |
| `298d6b7e3` | 11-24 | DHCP DNS 状态跨网络泄漏 | DNS 泄漏 | 中 |
| `c9bad11f3` | 11-29 | TCP / TLS DNS 在失效复用连接上卡住 | 可用性 | 中 |
| `fde8bf924` | 11-24 | 缓存数据库回滚 panic 时释放写锁 | 死锁 | 中 |
| `bb9fdd5cf` / `61c433762` | 11-08 / 12-10 | 路由错误时旧包装器泄漏；v2ray HTTP/2、gRPC lite 拨号失败协程泄漏 | 泄漏 | 中 |
| `c7f675a68` | 11-25 | ShadowTLS v3 标准握手加超时 | 挂起 | 中 |
| `e012b5721` | 11-25 | h2mux 客户端在 Go 1.27 下死锁 | 死锁 | 升级 Go 1.27 时必带 |
| `6dd43e0dc` | 11-30 | Shadowsocks 客户端传递非重放类读错误 | 协议 | 低 |
| `ec4eadbd9` | 12-06 | 依赖中的 UDP NAT 突发丢包、auto-redirect DNS 劫持绕过 | DNS 劫持绕过 | 低：auto-redirect 仅 Linux |

### 穿云不受影响或功能未编译（仅记录）

| 提交 | 内容 | 原因 |
|---|---|---|
| `b56c82600` | 入站 TLS 客户端认证绕过 + 证书热加载竞争 | 穿云不开 TLS 入站 |
| `e001d60a5` | 外部 UI ZIP 解压路径穿越 | 穿云不下载外部面板 |
| `c8ba005e8` / `80c117141` | Tailscale SSH 无权限切换用户 | 不提供 Tailscale 端点 |
| `b03f8b149` / `b33a1a5c6` / `00bebf442` / `c07264ab1` / `3861f71a3` | OpenVPN 认证 / 证书兼容 | 标准内核已去掉 OpenVPN |
| `a907a2c2a` / `0bbd796da` / `671ef45f7` | OpenConnect / AnyConnect 认证 | 标准内核已去掉 OpenConnect |
| `c029b3596` / `97f996fac` / `b56e1872d` | Snell UDP 源校验与会话复用 | 穿云不提供 Snell |
| `42cae14c6` / `3b4ea5cc8` / `62d6fd375` | Apple TLS 引擎 / Darwin 证书 / App Store 回环 | 只有 Android 与 Windows |

## 二、hiddify/hiddify-core（main，分叉点 `dbf3ffbf` 之后）

| 提交 | 日期 | 内容 | 适用 |
|---|---|---|---|
| `eeaf27e6f` | 10-31 | **MPTCP 默认关闭**（Go 1.24+ 在 Linux 默认监听 MPTCP；go.mod 加 `godebug multipathtcp=0`，hiddify-sing-box 监听 / 拨号同样关闭） | 中：Android 为 Linux 内核，本地监听同受影响 |
| `36ad8d070` | 10-28 | `capget` 写越界（TunAllowed） | 中：Android / Linux |
| `f81eb662d` | 12-04 | 改用 quic-go 分支，证书错误不再让内核崩溃 | 高：Hysteria2 / TUIC 出站 |
| `f40d9b0e2` | 11-05 | hiddify-sing-box：缓存连接崩溃 + 设备 UDP 修复 | 高 |
| `3b61f92c6` | 11-05 | amneziawg-go netstack 关闭时 panic | 中：WireGuard 类出站 |
| `d26ba6ce1` | 10-30 | XHTTP 服务端泄漏 | 低：服务端 |
| `46f3f8f2e` / `392f858f9` / `66a6176e3` | 11-16 | gRPC Setup 成功后 panic；panic 被当作成功；运行中服务原子读取 | 中：穿云本地 gRPC 已有 `x-muse-token`（muse `bd37b86c` / `711ab8a4`），但 panic 处理问题仍在 |
| `cbe9a1cae` / `6a6f28d62` / `637e9b024` / `e0451ddf4` / `ec4fc78cb` | 10-24～11-17 | 本地 gRPC 双向 TLS、证书校验与证书锁 | 中：与 muse 的令牌鉴权二选一或叠加，升级时评估 |
| `d18629008` | 12-12 | 节点不支持 IPv6 时在嗅探前拒绝 IPv6（防止走直连 / 泄漏） | 中：穿云 1.35.2 已在客户端做 IPv6 泄露检测 |
| `a902bfd87` | 12-13 | 远程 DNS 服务器永不走直连（防 DNS 被规则带出隧道） | 中 |
| `2aa1fe9e0` | 11-03 | Windows 系统代理只指向 IPv4 回环监听 | 低：穿云已固定 127.0.0.1 |
| `0c04489cf` | 11-14 | 诊断报告敏感部分在内核加密 | 低：穿云诊断在客户端脱敏（1.35.2 #3） |
| `7040def86` / `79e65bfee` | 11-18 | 出站「是否安全、为何不安全」标注 | 低：穿云已在节点卡标注跳过证书校验 |

## 三、建议

1. 下次换内核时以 sing-box 稳定线（1.14.x 最新）或 1.15.0 正式版为目标，不直接用 alpha / beta。
2. 必带：TUN 回环 / NAT 耗尽 / ICMP 套接字上限、REALITY 校验三项、缓存连接竞态、规则集竞态、quic-go 证书崩溃、MPTCP 关闭。
3. Go 工具链升到上游要求的最低版本（≥ 1.26.11）后复跑 muse-core 单测与客户端 e2e。
4. muse 自有的 REALITY 改动（muse.15～muse.17）与上游 `39501357a` / `0a03261e7` 冲突，升级时按上游行为合并并复测 Xray 新版服务端。
