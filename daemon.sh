#!/system/bin/sh
# Root-only system guard for ksu_unity_fps_api v2.2.
# - Reads /data/adb/ksu_unity_fps_api.conf (root only; never the game data dir).
# - While the game is top-app: temporarily silence heads-up overlays.
# - While the game process exists: apply the configured lower render size/density.
#   When the game process exits: restore 100% physical size/density immediately.
# - At boot: reset any stale display override so normal use is full resolution.
# No game memory/APK access, no anti-detection/hiding, no CPU voltage/thermal writes.

PKG=com.tencent.rmcn
CONF=/data/adb/ksu_unity_fps_api.conf
STATE=/data/adb/ksu_unity_fps_api.state
LOG=/data/adb/ksu_unity_fps_api.log
PIDFILE=/data/adb/ksu_unity_fps_api.pid
MIN_DENSITY=160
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
  RES_GUARD=1
  RES_SCALE_PCT=65
  [ -f "$CONF" ] && . "$CONF" 2>/dev/null
  [ "$HEADS_UP_GUARD" = 1 ] || HEADS_UP_GUARD=0
  [ "$RES_GUARD" = 1 ] || RES_GUARD=0
  case "$RES_SCALE_PCT" in ''|*[!0-9]*) RES_SCALE_PCT=65 ;; esac
  if [ "$RES_SCALE_PCT" -lt 40 ] || [ "$RES_SCALE_PCT" -gt 100 ]; then RES_SCALE_PCT=65; fi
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

restore_resolution_full() {
  wm size reset 2>/dev/null
  wm density reset 2>/dev/null
}

apply_resolution_scaled() {
  [ "$RES_GUARD" = 1 ] && [ "$RES_SCALE_PCT" -ge 40 ] && [ "$RES_SCALE_PCT" -lt 100 ] || return 1
  raw_size=$(wm size 2>/dev/null | awk '/Physical size/{print $3}')
  raw_density=$(wm density 2>/dev/null | awk '/Physical density/{print $3}')
  pw=${raw_size%%x*}; ph=${raw_size##*x}
  case "$pw$ph" in ''|*[!0-9]*) log "cannot parse physical size '$raw_size'"; return 1 ;; esac
  nh=$((ph * RES_SCALE_PCT / 100 / 2 * 2))
  nw=$((nh * pw / ph / 2 * 2))
  [ "$nw" -gt 0 ] && [ "$nh" -gt 0 ] || return 1
  nd="$raw_density"
  if [ -n "$raw_density" ] && [ "$raw_density" -gt 0 ] 2>/dev/null; then
    nd=$((raw_density * RES_SCALE_PCT / 100))
    [ "$nd" -lt "$MIN_DENSITY" ] && nd=$MIN_DENSITY
  fi
  wm size "${nw}x${nh}" 2>/dev/null
  [ -n "$nd" ] && wm density "$nd" 2>/dev/null
  # Verify what the framework actually accepted before we consider it applied.
  cur=$(wm size 2>/dev/null | awk '/Override size/{print $3}')
  if [ "$cur" = "${nw}x${nh}" ]; then
    log "game resolution -> ${nw}x${nh}/${nd} (${RES_SCALE_PCT}%)"
    return 0
  fi
  log "game resolution apply failed (wanted ${nw}x${nh}, got '${cur}')"
  return 1
}

cleanup() {
  trap - EXIT INT TERM
  restore_guard
  restore_resolution_full
  rm -f "$PIDFILE"
  log "daemon stopped; resolution restored to 100%"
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

# Outside the game the device must be at 100% physical resolution. This also
# clears any stale override left by the old global LowerSize module.
restore_resolution_full
log "daemon started (pid $$), root config only"
active=0
res_applied=0

while true; do
  load_conf
  set -- $(pidof "$PKG" 2>/dev/null)
  gpid=${1:-}
  if [ -n "$gpid" ] && grep -q 'cpuset:/top-app' "/proc/$gpid/cgroup" 2>/dev/null; then
    if [ "$HEADS_UP_GUARD" = 1 ]; then apply_guard; else restore_guard; fi
    if [ "$active" = 0 ]; then active=1; log "game foreground"; fi
  else
    restore_guard
    if [ "$active" = 1 ]; then active=0; log "game left foreground"; fi
  fi

  if [ -n "$gpid" ] && [ "$RES_GUARD" = 1 ] && [ "$RES_SCALE_PCT" -lt 100 ]; then
    if [ "$res_applied" != "$RES_SCALE_PCT" ]; then
      if apply_resolution_scaled; then res_applied="$RES_SCALE_PCT"; else res_applied=0; fi
    fi
  else
    if [ "$res_applied" != 0 ]; then
      restore_resolution_full
      log "game process ended -> resolution restored to 100%"
      res_applied=0
    fi
  fi

  sleep 1
done
