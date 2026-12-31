#!/system/bin/sh
# Root-only system guard for ksu_unity_fps_api v2.
# Reads /data/adb/ksu_unity_fps_api.conf. It never reads or writes files under
# the game's UID/data directory. While the game is top-app it temporarily
# silences heads-up overlays and restores the original value when the game leaves.
# No game memory/APK access, no anti-detection/hiding, no CPU voltage/thermal writes.

MODDIR=${0%/*}
PKG=com.tencent.rmcn
CONF=/data/adb/ksu_unity_fps_api.conf
STATE=/data/adb/ksu_unity_fps_api.state
LOG=/data/adb/ksu_unity_fps_api.log
PIDFILE=/data/adb/ksu_unity_fps_api.pid
trap '' HUP

log() {
  [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && : > "$LOG"
  echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

read_state() {
  HU_SAVED=""
  [ -f "$STATE" ] && . "$STATE" 2>/dev/null
  case "$HU_SAVED" in 0|1) : ;; *) HU_SAVED="" ;; esac
}

write_state() {
  printf 'HU_SAVED=%s\n' "$HU_SAVED" > "$STATE.tmp" && mv -f "$STATE.tmp" "$STATE"
}

load_conf() {
  HEADS_UP_GUARD=1
  [ -f "$CONF" ] && . "$CONF" 2>/dev/null
  [ "$HEADS_UP_GUARD" = 1 ] || HEADS_UP_GUARD=0
}

apply_guard() {
  [ "$HEADS_UP_GUARD" = 1 ] || return 0
  [ -n "$HU_SAVED" ] && return 0
  cur=$(settings get global heads_up_notifications_enabled 2>/dev/null)
  if [ "$cur" = 1 ]; then
    HU_SAVED=1
    write_state
    settings put global heads_up_notifications_enabled 0
    log "heads-up guard ON"
  fi
}

restore_guard() {
  [ -n "$HU_SAVED" ] || return 0
  settings put global heads_up_notifications_enabled "$HU_SAVED"
  log "heads-up guard restored to $HU_SAVED"
  HU_SAVED=""
  write_state
}

game_active() {
  set -- $(pidof "$PKG" 2>/dev/null)
  pid=${1:-}
  [ -n "$pid" ] || return 1
  grep -q 'cpuset:/top-app' "/proc/$pid/cgroup" 2>/dev/null
}

cleanup() {
  trap - EXIT INT TERM
  restore_guard
  rm -f "$PIDFILE"
  log "daemon stopped"
  exit 0
}

# Single instance.
if [ -f "$PIDFILE" ]; then
  old=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$old" ] && [ "$old" != "$$" ] && kill -0 "$old" 2>/dev/null; then
    exit 0
  fi
fi
echo $$ > "$PIDFILE"
trap cleanup EXIT INT TERM

# Recover any guard left applied by a previous unclean shutdown.
read_state
[ -n "$HU_SAVED" ] && restore_guard

load_conf
log "daemon started (pid $$), root config only"
active=0

while true; do
  load_conf
  if game_active; then
    if [ "$HEADS_UP_GUARD" = 1 ]; then apply_guard; else restore_guard; fi
    if [ "$active" = 0 ]; then active=1; log "game foreground"; fi
  else
    restore_guard
    if [ "$active" = 1 ]; then active=0; log "game left foreground"; fi
  fi
  sleep 2
done
