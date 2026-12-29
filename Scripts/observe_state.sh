#!/bin/zsh
# Read-only sampler that does not generate keyboard/mouse input.
# Usage: Scripts/observe_state.sh <seconds> <logfile>
set -u
seconds="${1:-180}"
logfile="${2:-/tmp/pk-state.log}"
helper="/tmp/pk-display-asleep"
if [[ ! -x "$helper" ]]; then
  swiftc -O "$(dirname "$0")/display_asleep.swift" -o "$helper" || exit 1
fi

count_assertion() {
  local name="$1"
  pmset -g assertions | awk -v target="$name" '
    /Assertion status system-wide:/ { inside=1; next }
    /Listed by owning process:/ { inside=0 }
    inside && $1 == target { print $2; found=1; exit }
    END { if (!found) print 0 }
  '
}

sample() {
  local elapsed="$1"
  local idle asleep lock display_count system_count pk_count sleep_stats screensaver battery
  idle=$(ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000)}')
  asleep=$("$helper")
  if ioreg -n Root -d1 -a 2>/dev/null | grep -q '<key>CGSSessionScreenIsLocked</key>'; then
    lock="locked"
  else
    lock="unlocked"
  fi
  display_count=$(count_assertion PreventUserIdleDisplaySleep)
  system_count=$(count_assertion PreventUserIdleSystemSleep)
  pk_count=$(pmset -g assertions | grep -c 'PowerKeeper:' || true)
  sleep_stats=$(pmset -g stats | tr '\n' ';')
  if pgrep -x ScreenSaverEngine >/dev/null; then
    screensaver="running"
  else
    screensaver="none"
  fi
  battery=$(pmset -g batt | tail -1 | awk -F'\t' '{print $2}' | cut -d';' -f1)
  printf '%s\tt=%ss\tidle=%ss\tdisplay=%s\tlock=%s\tscreensaver=%s\tdisplayAssert=%s\tsystemAssert=%s\tpkOwners=%s\t%s\tbattery=%s\n' \
    "$(date '+%H:%M:%S')" "$elapsed" "$idle" "$asleep" "$lock" "$screensaver" "$display_count" "$system_count" "$pk_count" "$sleep_stats" "$battery" >> "$logfile"
}

: > "$logfile"
start=$(date +%s)
sample 0
while true; do
  elapsed=$(( $(date +%s) - start ))
  if (( elapsed >= seconds )); then break; fi
  sleep 15
  sample $(( $(date +%s) - start ))
done
printf 'done\tseconds=%s\n' "$seconds" >> "$logfile"
