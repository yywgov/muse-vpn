#!/bin/bash
# 穿云 macOS 冒烟测试（CI 的 macos runner 上跑，无真实节点：tool/smoke/test_node.dart 当本地 SOCKS 节点）。
#   无界面启动（--silent）→ 内核加载（控制端口 /state 读到内核状态）→ 导入本地节点 → 系统代理模式连接
#   （scutil 显示代理指向 127.0.0.1:<端口>，经代理的请求走到测试节点）→ 断开后用户原来的代理设置原样放回
#   → 连接中被强制结束（kill -9）后守护进程把代理放回 → 再启动自动恢复连接 → 模拟崩溃 exit(2) 后同样放回。
#
#   bash tool/smoke/mac_smoke.sh <穿云.app> <输出目录>
#
# Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.
set -u
APP="$1"
OUT="$2"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
BIN="$APP/Contents/MacOS/Chuanyun"
PORT_CTL=17990
TOKEN="smoke$(date +%s)$RANDOM$RANDOM"
NS=/usr/sbin/networksetup
RESULTS="$OUT/mac-smoke.md"
FAILED=0
APP_PID=""
printf '# 穿云 macOS 冒烟测试\n\n| | 检查 | 详情 |\n|---|---|---|\n' > "$RESULTS"

rec() { # id pass(0/1) name detail
  local tag=PASS
  if [ "$2" != 1 ]; then tag=FAIL; FAILED=$((FAILED + 1)); echo "::warning title=mac smoke::FAIL [$1] $3 - $4"; fi
  echo "$tag [$1] $3 - $4"
  printf '| %s | %s | %s |\n' "$tag" "$3" "$(echo "$4" | tr '|\n' '/ ')" >> "$RESULTS"
}
ctl() { curl -s --max-time 20 "http://127.0.0.1:$PORT_CTL$1$( [[ "$1" == *\?* ]] && echo '&' || echo '?')token=$TOKEN"; }
jget() { python3 -c "import json,sys
try: d=json.loads(sys.stdin.read())
except Exception: print(''); sys.exit()
v=d.get('$1'); print('' if v is None else (str(v).lower() if isinstance(v,bool) else v))"; }
services() { $NS -listallnetworkservices | tail -n +2 | grep -v '^\*'; }
user_proxy_ok() { # 每个服务的 HTTP 代理都是用户原来的 original.example:8080（关）
  local ok=1 line
  while IFS= read -r s; do
    line=$($NS -getwebproxy "$s" | tr '\n' ' ')
    echo "$s: $line" >> "$OUT/proxy-checks.txt"
    [[ "$line" == *"Enabled: No"* && "$line" == *"Server: original.example"* && "$line" == *"Port: 8080"* ]] || ok=0
  done < <(services)
  echo $ok
}
ours_now() { /usr/sbin/scutil --proxy | grep -Eq "HTTPProxy : 127.0.0.1" && /usr/sbin/scutil --proxy | grep -Eq "HTTPEnable : 1" && echo 1 || echo 0; }
wait_state() { # key value seconds
  local i v
  for ((i = 0; i < $3; i++)); do
    v=$(ctl /state | jget "$1")
    [ "$v" = "$2" ] && return 0
    sleep 1
  done
  return 1
}
launch() {
  CHUANYUN_SMOKE_CONTROL=$PORT_CTL CHUANYUN_SMOKE_TOKEN=$TOKEN "$BIN" --silent >> "$OUT/app-$1.log" 2>&1 &
  APP_PID=$!
  local i
  for ((i = 0; i < 90; i++)); do
    ctl /state | grep -q '"core"' && return 0
    sleep 1
  done
  return 1
}
dump_log() { ctl "/log?n=400" > "$OUT/app-log-$1.json" 2>/dev/null || true; }

# ---- 测试节点 + 用户自己的代理设置（关着、地址 original.example:8080）----
dart compile exe tool/smoke/test_node.dart -o "$OUT/test_node" > /dev/null
"$OUT/test_node" --port 11080 --counters 11990 > "$OUT/test_node.log" 2>&1 &
NODE_PID=$!
PROFILE="$OUT/smoke-profile.json"
echo '{"outbounds":[{"type":"socks","tag":"smoke-node","server":"127.0.0.1","server_port":11080,"version":"5"}]}' > "$PROFILE"
while IFS= read -r s; do
  $NS -setwebproxy "$s" original.example 8080 && $NS -setwebproxystate "$s" off
done < <(services)
rec user-proxy "$(user_proxy_ok)" "准备：用户原来的 HTTP 代理（original.example:8080，关）" "$(services | tr '\n' ',')"

# ---- 无界面启动 + 内核加载 ----
codesign --verify --deep --strict "$APP" > "$OUT/codesign.txt" 2>&1
rec codesign "$([ $? = 0 ] && echo 1 || echo 0)" "ad-hoc 签名完整（codesign --verify --deep --strict）" "$(tr '\n' ' ' < "$OUT/codesign.txt")"
ARCHS=$(lipo -archs "$BIN" 2>&1)
rec universal "$([[ "$ARCHS" == *x86_64* && "$ARCHS" == *arm64* ]] && echo 1 || echo 0)" "通用二进制（arm64 + x86_64）" "$ARCHS"
CARCHS=$(lipo -archs "$APP/Contents/Frameworks/hiddify-core.dylib" 2>&1)
rec core-universal "$([[ "$CARCHS" == *x86_64* && "$CARCHS" == *arm64* ]] && echo 1 || echo 0)" "内核 hiddify-core.dylib 是通用二进制" "$CARCHS"
launch 1
rec launch "$([ $? = 0 ] && echo 1 || echo 0)" "--silent 无界面启动，控制端口有回应" "pid $APP_PID"
STATE=$(ctl /state)
CORE=$(echo "$STATE" | jget core)
rec core "$([ -n "$CORE" ] && echo 1 || echo 0)" "内核已加载（gRPC 有回应）" "$STATE"
sleep 8
rec alive "$(kill -0 $APP_PID 2>/dev/null && echo 1 || echo 0)" "启动后保持运行" "pid $APP_PID"

# ---- 导入 + 系统代理模式连接 ----
IMP=$(ctl "/import?path=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$PROFILE")")
rec import "$([ "$(echo "$IMP" | jget ok)" = true ] && echo 1 || echo 0)" "导入本地测试节点" "$IMP"
ctl /connect > /dev/null
wait_state uiConnected true 60
STATE=$(ctl /state)
rec connect "$([ "$(echo "$STATE" | jget uiConnected)" = true ] && echo 1 || echo 0)" "系统代理模式连接成功" "$STATE"
sleep 3
/usr/sbin/scutil --proxy > "$OUT/scutil-connected.txt"
rec proxy-set "$(ours_now)" "系统代理已指向 127.0.0.1（scutil --proxy）" "$(grep -E 'HTTP(Enable|Proxy|Port)' "$OUT/scutil-connected.txt" | tr -s ' \n' ' ')"
rec proxy-ours "$([ "$(echo "$STATE" | jget proxyOurs)" = true ] && echo 1 || echo 0)" "穿云读到的系统代理指向自己" "proxyOurs=$(echo "$STATE" | jget proxyOurs)"
HP=$(awk '/HTTPPort/ {print $3}' "$OUT/scutil-connected.txt")
CODE=""
for i in 1 2 3; do
  CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 25 -x "http://127.0.0.1:$HP" http://www.gstatic.com/generate_204)
  [ "$CODE" = 204 ] && break
  sleep 3
done
COUNT=$(curl -s --max-time 5 http://127.0.0.1:11990/counters | jget connections)
rec proxy-request "$([ "$CODE" = 204 ] && [ "${COUNT:-0}" -gt 0 ] && echo 1 || echo 0)" "经系统代理的请求走到测试节点" "http $CODE, 节点连接数 $COUNT"

# ---- 断开：原来的代理设置放回 ----
ctl /disconnect > /dev/null
wait_state uiConnected false 30
sleep 3
rec disconnect-restore "$(user_proxy_ok)" "断开后用户原来的代理设置原样放回" "$(tail -n 3 "$OUT/proxy-checks.txt" | tr '\n' ' ')"

# ---- 连接中被强制结束：守护进程放回 ----
ctl /connect > /dev/null
wait_state uiConnected true 60
sleep 3
MID=$(ours_now)
kill -9 "$APP_PID" 2>/dev/null
sleep 6
rec kill-restore "$([ "$MID" = 1 ] && [ "$(user_proxy_ok)" = 1 ] && echo 1 || echo 0)" "连接中被强制结束（kill -9）：守护进程放回原来的代理设置" "结束前指向穿云=$MID; 结束后 $(ours_now)"

# ---- 再启动、连接、模拟崩溃 exit(2) ----
launch 2
rec relaunch "$([ $? = 0 ] && echo 1 || echo 0)" "再次启动" "pid $APP_PID"
# 被结束前是连着的：再次启动时自动恢复连接（与 Windows 相同），系统代理重新指向穿云
wait_state uiConnected true 60
STATE=$(ctl /state)
sleep 3
rec restart-restores "$([ "$(echo "$STATE" | jget uiConnected)" = true ] && [ "$(ours_now)" = 1 ] && echo 1 || echo 0)" "再次启动自动恢复用户开着的连接" "$STATE; ours=$(ours_now)"
ctl /connect > /dev/null
wait_state uiConnected true 30
MID=$(ours_now)
dump_log before-crash
ctl /crash > /dev/null
sleep 6
rec crash-restore "$([ "$MID" = 1 ] && [ "$(user_proxy_ok)" = 1 ] && echo 1 || echo 0)" "模拟崩溃 exit(2)：守护进程放回原来的代理设置" "崩溃前指向穿云=$MID; 之后 $(ours_now)"
kill -9 "$APP_PID" 2>/dev/null

# ---- 收尾 ----
kill "$NODE_PID" 2>/dev/null
while IFS= read -r s; do $NS -setwebproxystate "$s" off; done < <(services)
printf '\nfailed: %s\n' "$FAILED" >> "$RESULTS"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "$RESULTS" >> "$GITHUB_STEP_SUMMARY"
[ "$FAILED" = 0 ]
