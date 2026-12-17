# 穿云 1.34.0 发版进度

分支 rel-1.34.0，版本 1.34.0+244。最新正式版 v1.33.0（main = c0e0789d）。

## 门槛
- 全量测试（串行）/ analyze 0/0 / tokens lint / 文案扫描 / 底栏居中墨迹：分支 CI 验证
- 分支 CI Android #384 / Windows #353 绿（7c9d5026）；本轮改动后需重跑
- 手动「穿云 Android e2e」：未过（见下）
- Windows recovery 冒烟：待发版 tag CI

## e2e 卡点结论（2026-12-17）
- v1.33.0 原样重跑 e2e #64（run 50000094429，c0e0789d，昨天 #57 全绿）今天也失败：
  `proxied: app counted 70586520 B down, node carried 19951550 B`，另有 black-00 状态栏空白。
  → 「应用 / 节点流量比 2–3.5 倍」是环境变化，不是 1.34 回归。
- 1.32.0 #55（run 49440334478）也出过同样的失败（after_reconnect 36.6 MB vs 15.2 MB），重跑 #56 过。
- socks.log：#61 节点 11080 端口 10 秒内多出约 64 MB，而测试流量（sink）只有约 11 MB——是模拟器后台流量
  （新开机后系统 / GMS 更新下载）走进了隧道；测试在开机后 1 分钟内就开始流量阶段，正撞上这段时间。
- 1.34 与 1.33 的 diff（c0e0789d..7c9d5026）只动 UI（出发板 / 翻牌 / Inlet / 滑块 / 减负），没有动流量计数、
  测速、连接状态、Provider 订阅；出发板只 watch 已有 provider（museNodeGroup / museConnectedSince / museShownPick /
  museExit.select），不新增监听或网络请求。
- 模拟器无声退出（#58/#61/#63）只出现在 1.34 运行里，#64（1.33）没有；主机可用内存约 9 GB、无 OOM。
  未定：环境还是 1.34 画面负载 → 用 lite 对照构建区分（结果见下）。

## 本轮改动
- run_e2e.sh：开测前等模拟器网络安静（连续 3 次 10 s 收包 < 100 KB/s，最多 300 s，settle.txt）；每 15 s 记
  /proc/meminfo 与 dumpsys meminfo 穿云进程（meminfo.txt）；打包模拟器崩溃库 emu-crash-*.db。检查不变。
- workflow：手动输入 lite（--dart-define=MUSE_E2E_LITE=true，只给 e2e 构建）与 ram（4096M / 6144M，默认 4096M）；
  lite 与正常构建的并发组分开。
- MuseE2eFlags.lite（默认 false，生产不变）：关掉出发板伪玻璃底与高光带、连接条伪玻璃底、浮条 / 侧栏 Inlet、翻牌字。
  测试 v1340_e2e_lite_test。

## 07c3eacd 之后的 e2e 结果（2026-12-17）
| run | 构建 | 内存 | 流量比对 | 结果 |
|---|---|---|---|---|
| #65 50004098271 | full | 4096M | 6 段全部约 1:1 | 模拟器停摆（nodes/tlsTricks 截图后） |
| #66 50004101532 | lite | 4096M | 约 1:1 | **全绿** |
| #67 50007144719 | full | 6144M | 约 1:1 | 模拟器停摆（after_resume_2 之后） |
| #68 50007156134 | lite | 4096M | 约 1:1 | 模拟器停摆（black-05-perAppProxy 截图后） |

- settle（等网络安静 90–111 s）后，流量比失败在 4 次里一次都没再出现 → 流量比确认是环境，已解决。
- 停摆：lite 也停摆（#68），6144M 也停摆（#67）→ 不是玻璃层 / 翻牌字，也不是内存（客体 MemAvailable 最低约 1.7 GB，
  主机可用约 9 GB，无 OOM；崩溃库里没有 minidump：qemu 无声退出，adb 先 offline 约 30 s 后进程消失）。
- 停摆位置每次不同（快捷方式后 / 节点页 / 分应用代理页 / 恢复连接后），开机后 5–9 分钟。
- 今天 1.33 代码 2 次都没停摆（#57、#64，但 #64 用的是 1.33 的旧脚本）；1.34 代码 8 次停摆 6 次（含 lite 1 次）。
- 下一步候选：(a) 1.33 代码 + 新脚本跑一次，排除新脚本（后台 logcat 流 / 每 15 s adb 轮询）本身；
  (b) 继续二分 lite 没关掉的 1.34 改动（MuseSegmented 玻璃透镜滑块、换乘、Inlet 字色过渡层）。

## 模拟器停摆根因与修复（2026-12-17 晚）
- 对照：v1.33.0 代码 + 新 e2e 脚本 #69（50012308257）、#70（50012312315）都**全绿** → 新脚本不是原因。
  1.34 完整构建 #71（50012315999）再次停摆。
- 停摆特征：logcat 戛然而止、qemu RSS 不再变化约 80 s、随后 qemu 无声退出，无 tombstone / OOM / minidump——
  与 Impeller GLES 在 SwiftShader 模拟器上的已知崩溃一致（flutter/flutter#192736：多段渐变着色器在 SwiftShader JIT 里越界读）。
- 试过固定模拟器 37.4.2（83e79c5a，参考 leancodepl/patrol #3466）：#72（50013000555）绿、#73（50016688825）仍停摆
  → 不是模拟器版本问题，已撤回（回到 37.3.10，与失败基线同一环境）。
- 1.34 与 1.33 的渲染差异里，MuseSegmented 透镜内圈环是全 App 唯一的 RadialGradient（3 段），lite 对照构建也没关掉它
  （lite #68 也停摆）。1.34 代码 11 次 e2e 停 8 次；1.33 代码 4 次 0 次。
- 修复：内圈环改为向内描边（MuseGlassTabs.rimWidth 1.5、浅 0.14 / 深 0.24），不再用径向渐变；守卫 v1340_lens_rim_test。
- 门槛：rel-1.34.0 完整构建（非 lite、4096M）连续 2 次全绿。
