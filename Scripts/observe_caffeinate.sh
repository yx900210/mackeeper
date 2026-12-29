#!/bin/zsh
# Read-only observation harness for a single caffeinate run.
# Usage: observe_caffeinate.sh <flag-or-"none"> <seconds> <logfile>
set -u
flag="$1"
seconds="$2"
logfile="$3"
helper="/tmp/pk-display-asleep"
if [[ ! -x "$helper" ]]; then
  swiftc -O "$(dirname "$0")/display_asleep.swift" -o "$helper" || exit 1
fi

sample() {
  local elapsed="$1"
  local idle asleep lock display_count system_count sleep_stats
  idle=$(ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000)}')
  asleep=$("$helper")
  if ioreg -n Root -d1 -a 2>/dev/null | grep -q '<key>CGSSessionScreenIsLocked</key>'; then
    lock="locked"
  else
    lock="unlocked"
  fi
  display_count=$(pmset -g assertions | awk '/Assertion status system-wide:/ {in_counts=1;next} /Listed by owning process:/ {in_counts=0} in_counts && $1=="PreventUserIdleDisplaySleep" {print $2}')
  system_count=$(pmset -g assertions | awk '/Assertion status system-wide:/ {in_counts=1;next} /Listed by owning process:/ {in_counts=0} in_counts && $1=="PreventUserIdleSystemSleep" {print $2}')
  sleep_stats=$(pmset -g stats | tr '\n' ';')
  printf '%s\tt=%ss\tidle=%ss\tdisplay=%s\tlock=%s\tdisplayAssert=%s\tsystemAssert=%s\t%s\n' \
    "$(date '+%H:%M:%S')" "$elapsed" "$idle" "$asleep" "$lock" "$display_count" "$system_count" "$sleep_stats" >> "$logfile"
}

: > "$logfile"
start=$(date +%s)
pid=""
if [[ "$flag" != "none" ]]; then
  caffeinate "$flag" -t "$seconds" &
  pid=$!
fi
sample 0
while true; do
  now=$(date +%s)
  elapsed=$((now - start))
  if (( elapsed >= seconds + 5 )); then break; fi
  sleep 15
  sample $(( $(date +%s) - start ))
done
if [[ -n "$pid" ]]; then wait "$pid" 2>/dev/null || true; fi
sample $(( $(date +%s) - start ))
printf 'done\tflag=%s\tseconds=%s\n' "$flag" "$seconds" >> "$logfile"
