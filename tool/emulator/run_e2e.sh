#!/usr/bin/env bash
# 穿云 e2e on the Android emulator (called by .github/workflows/muse-android-e2e.yml).
set -x
mkdir -p out/e2e

# 1.34.0（e2e #58/#59 模拟器中途掉线后 adb logcat -d 卡满 job）：每个 adb 调用都有超时；后台每 15 s 记一次主机内存与
# 模拟器进程，设备连续两次不在线就停掉 flutter drive、打印诊断（模拟器进程、free -m、OOM 记录、adb 状态），快速失败。
# 所有检查照旧（掉线时也跑，用后台持续抓的 logcat 兜底）。
a() { timeout "${ADB_TIMEOUT:-60}" adb "$@"; }
diag() {
  echo "=== e2e diagnostics ($1) $(date -u +%FT%TZ) ==="
  echo "--- emulator / qemu processes"; ps -eo pid,rss,vsz,etime,stat,cmd | grep -E 'qemu-system|emulator' | grep -v grep || echo "(none: emulator process is gone)"
  echo "--- free -m"; free -m
  echo "--- OOM / killed (kernel log)"; (sudo -n dmesg -T 2>/dev/null || dmesg -T 2>/dev/null) | grep -iE 'out of memory|oom|killed process' | tail -20 || true
  (sudo -n journalctl -k --since '-40 min' --no-pager 2>/dev/null | grep -iE 'out of memory|oom|killed process' | tail -20) || true
  echo "--- kernel: segfault / qemu / traps"; (sudo -n dmesg -T 2>/dev/null || dmesg -T 2>/dev/null) | grep -iE 'segfault|qemu|emulator|general protection|traps:' | tail -20 || true
  echo "--- emulator crash reports"; ls -la /tmp/android-runner /tmp/android-$USER 2>/dev/null | tail -20; find /tmp -maxdepth 3 \( -name '*.dmp' -o -name 'emu-crash*' \) 2>/dev/null | head -20
  echo "--- adb"; timeout 10 adb devices -l; timeout 10 adb get-state 2>&1 || true
  echo "--- host memory (last 12 samples)"; tail -12 out/e2e/host_mem.txt 2>/dev/null || true
}
# host memory every 15 s (artifact: host_mem.txt)
( while true; do
    echo "$(date -u +%T) $(free -m | awk '/^Mem:/{print "used="$3" free="$4" avail="$7}') $(free -m | awk '/^Swap:/{print "swap_used="$3}') qemu_rss_mb=$(ps -eo rss,cmd | awk '/qemu-system/ && !/awk/{s+=$1} END{print int(s/1024)}')"
    sleep 15
  done ) > out/e2e/host_mem.txt 2>&1 &
mem_pid=$!
# 1.34.0：模拟器里的内存每 15 s 记一次（artifact: meminfo.txt）——/proc/meminfo 与 dumpsys meminfo 穿云进程
( while true; do
    { echo "=== $(date -u +%T)"
      timeout 15 adb -s emulator-5554 shell cat /proc/meminfo 2>&1 | grep -E 'MemTotal|MemFree|MemAvailable|Cached:|SwapFree|Shmem:' | tr -d '\r'
      timeout 25 adb -s emulator-5554 shell dumpsys meminfo com.chuanyun.app 2>&1 | grep -E 'TOTAL PSS|TOTAL RSS|TOTAL SWAP|Native Heap|Graphics|GL mtrack|EGL mtrack|No process' | tr -d '\r'
    } >> out/e2e/meminfo.txt 2>&1
    sleep 15
  done ) &
meminfo_pid=$!
timeout 300 adb wait-for-device
a shell settings put global window_animation_scale 0
a shell settings put global transition_animation_scale 0
a shell settings put global animator_duration_scale 0
a shell settings put system screen_off_timeout 1800000
a shell svc power stayon true
# no "app isn't responding" dialogs of other apps (the emulator's launcher) over the screenshots
a shell settings put global hide_error_dialogs 1
a shell settings put global anr_show_background 0
a shell cmd uimode night yes; sleep 2; a shell cmd uimode night no
sleep 15
# 1.34.0（e2e #60–#64：v1.33.0 原样重跑 #64 也出现「应用计数远大于节点」与状态栏空白；节点端口 10 秒里多出几十 MB
# 不是测试流量）：新开机的模拟器头几分钟里系统 / GMS 在后台大量下载更新，这些流量随后会走进隧道，混进测速与流量比对。
# 开测前先等网络安静：每 10 s 看一次模拟器网卡收包速率，连续 3 次低于 100 KB/s 才开始，最多等 SETTLE_MAX 秒。
# 只是等环境安静，检查一条不改（settle.txt 记录等待过程）。
rxbytes() { a shell cat /proc/net/dev 2>/dev/null | tr -d '\r' | awk -F'[: ]+' 'NR>2 && $2!="lo" && $2!~/^tun/ {s+=$3} END{print s+0}'; }
settle_start=$(date +%s); quiet=0; prev=$(rxbytes)
while [ $(( $(date +%s) - settle_start )) -lt "${SETTLE_MAX:-300}" ]; do
  sleep 10
  cur=$(rxbytes); rate=$(( (cur - prev) / 10 )); prev=$cur
  echo "$(date -u +%T) rx_rate=${rate}B/s" >> out/e2e/settle.txt
  if [ "$rate" -lt 102400 ]; then quiet=$((quiet + 1)); else quiet=0; fi
  [ "$quiet" -ge 3 ] && break
done
echo "network settled after $(( $(date +%s) - settle_start ))s (quiet samples: $quiet)" | tee -a out/e2e/settle.txt
a shell wm density | tee out/e2e/density.txt
density=$(a shell wm density | grep -oE '[0-9]+' | tail -n1)
a shell getprop ro.build.version.release | tee out/e2e/android.txt
a logcat -c
# logcat streamed to a file during the run: still there if the device drops (logcat -d below would hang / be empty)
timeout 2000 adb logcat > out/e2e/logcat_stream.txt 2>&1 &
logcat_pid=$!
# device watchdog: two offline checks in a row (30 s) → stop flutter drive so the job fails fast with diagnostics
rm -f out/e2e/device_lost.txt
( misses=0
  while true; do
    sleep 15
    st=$(timeout 10 adb -s emulator-5554 get-state 2>&1 | tr -d '\r')
    if [ "$st" = "device" ]; then misses=0; else misses=$((misses+1)); echo "$(date -u +%T) adb state: $st (miss $misses)" >> out/e2e/device_watch.txt; fi
    if [ "$misses" -ge 2 ]; then
      echo "device lost at $(date -u +%T): $st" > out/e2e/device_lost.txt
      pkill -f 'flutter_tools.snapshot drive' || true; pkill -f 'flutter drive' || true
      break
    fi
  done ) &
watch_pid=$!
# 1.35.2 #11：弱网场景（MUSE_E2E_WEAK，默认开）多约 4 分钟
timeout 1800 flutter drive --no-pub \
  --use-application-binary build/app/outputs/flutter-apk/app-debug.apk \
  --driver test_driver/muse_e2e_test.dart \
  --target test_driver/muse_e2e.dart \
  -d emulator-5554 2>&1 | tee out/e2e/drive.log
rc=${PIPESTATUS[0]}
kill "$watch_pid" 2>/dev/null || true
# 1.35.2 #11：无论 drive 怎样结束，都还原丢包规则与网络
bash tool/emulator/netem.sh off || true
a shell cmd connectivity airplane-mode disable || true
a shell svc wifi enable || true
lost=0
if [ -s out/e2e/device_lost.txt ] || [ "$(timeout 10 adb -s emulator-5554 get-state 2>&1 | tr -d '\r')" != "device" ]; then
  lost=1
  echo "::error::emulator went offline during the run ($(cat out/e2e/device_lost.txt 2>/dev/null))"
  diag "device lost" | tee out/e2e/diagnostics.txt
  [ "$rc" = 0 ] && rc=1
fi
if [ "$lost" = 0 ]; then a logcat -d > out/e2e/logcat.txt 2>&1 || true; fi
kill "$logcat_pid" 2>/dev/null || true
# fallback: the streamed logcat when logcat -d could not run (device lost) or came back empty
if [ ! -s out/e2e/logcat.txt ] || ! grep -q . out/e2e/logcat.txt; then cp out/e2e/logcat_stream.txt out/e2e/logcat.txt 2>/dev/null || true; fi
python3 tool/emulator/check_status_bar.py out/e2e "${density:-420}" | tee out/e2e/status_bar_check.txt
rc2=${PIPESTATUS[0]}
# 1.12.0: any crash of 穿云 (main or core process) fails the run
rc3=0
if grep -A2 "FATAL EXCEPTION" out/e2e/logcat.txt | grep "Process: com.chuanyun.app" | tee out/e2e/fatal.txt | grep -q .; then
  grep -A30 "FATAL EXCEPTION" out/e2e/logcat.txt | head -80
  rc3=1
fi
# 1.13.0: every stop of the service must finish within 15 s (e2e #16: two in-app disconnects took
# 120 s each); also records whether the system ever froze 穿云's process (freezer.txt)
python3 tool/emulator/check_stops.py out/e2e | tee out/e2e/check_stops.txt
rc4=${PIPESTATUS[0]}
# the app's own logs (core box.log / stderr, disconnect log, crash log) for the artifact
mkdir -p out/e2e/applogs
if [ "$lost" = 0 ]; then
for f in $(a shell run-as com.chuanyun.app find . -name '*.log' -size -8192k 2>/dev/null | tr -d '\r'); do
  a exec-out run-as com.chuanyun.app cat "$f" > "out/e2e/applogs/$(echo "$f" | sed 's#^\./##; s#/#_#g')" 2>/dev/null || true
done
for f in $(a shell find /sdcard/Android/data/com.chuanyun.app -name '*.log' -size -8192k 2>/dev/null | tr -d '\r'); do
  a pull "$f" "out/e2e/applogs/ext_$(basename "$f")" >/dev/null 2>&1 || true
done
fi
ls -la out/e2e/applogs || true
kill "$mem_pid" "$meminfo_pid" 2>/dev/null || true
# 1.34.0：模拟器崩溃库打包进 artifact（emu-crash-<版本>.db；模拟器无声退出时看 minidump）
for d in /tmp/android-runner/emu-crash-*.db /tmp/android-"$USER"/emu-crash-*.db; do
  [ -e "$d" ] && tar czf "out/e2e/$(basename "$d").tgz" -C "$(dirname "$d")" "$(basename "$d")" 2>/dev/null || true
done
echo "--- host memory during the run (min avail / max qemu rss)"; awk '{for(i=1;i<=NF;i++){split($i,kv,"="); if(kv[1]=="avail"&&(m==""||kv[2]+0<m))m=kv[2]+0; if(kv[1]=="qemu_rss_mb"&&kv[2]+0>q)q=kv[2]+0}} END{print "min_avail_mb="m" max_qemu_rss_mb="q}' out/e2e/host_mem.txt || true
echo "drive=$rc status_bar=$rc2 fatal=$rc3 stops=$rc4 device_lost=$lost"
if [ "$rc" != 0 ] || [ "$rc2" != 0 ] || [ "$rc3" != 0 ] || [ "$rc4" != 0 ]; then exit 1; fi
