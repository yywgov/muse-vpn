#!/usr/bin/env bash
# 穿云 1.35.2 #11：弱网 e2e 的丢包模拟（CI 主机，只作用于测试节点端口 11080–11087，adb 与其余流量不受影响）。
# 模拟器里的 10.0.2.2 就是主机回环，所以在 lo 上挂 netem，用 u32 过滤只挑出节点端口（11080 & 0xfff8 覆盖 11080–11087）。
# usage: tool/emulator/netem.sh on <loss%> [delay_ms]   开启丢包 / 延迟
#        tool/emulator/netem.sh off                    还原（重复执行无害）
#        tool/emulator/netem.sh show                   打印当前规则
set -u
dev=lo
case "${1:-}" in
  on)
    loss="${2:-5}"; delay="${3:-40}"
    sudo -n tc qdisc del dev "$dev" root 2>/dev/null || true
    sudo -n tc qdisc add dev "$dev" root handle 1: prio bands 3 priomap 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 || exit 1
    sudo -n tc qdisc add dev "$dev" parent 1:3 handle 30: netem loss "${loss}%" delay "${delay}ms" || exit 1
    sudo -n tc filter add dev "$dev" parent 1:0 protocol ip prio 1 u32 match ip sport 11080 0xfff8 flowid 1:3 || exit 1
    sudo -n tc filter add dev "$dev" parent 1:0 protocol ip prio 2 u32 match ip dport 11080 0xfff8 flowid 1:3 || exit 1
    echo "netem on: loss=${loss}% delay=${delay}ms ports 11080-11087"
    ;;
  off)
    sudo -n tc qdisc del dev "$dev" root 2>/dev/null || true
    echo "netem off"
    ;;
  show)
    tc qdisc show dev "$dev"; tc filter show dev "$dev" 2>/dev/null || true
    ;;
  *)
    echo "usage: $0 on <loss%> [delay_ms] | off | show" >&2; exit 2
    ;;
esac
