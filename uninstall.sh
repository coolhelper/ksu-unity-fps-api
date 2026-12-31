#!/system/bin/sh
# Best-effort cleanup when the module is uninstalled. Root-side files only;
# the module never writes into the game's data directory.
MODDIR=${0%/*}
STATE=/data/adb/ksu_unity_fps_api.state
PIDFILE=/data/adb/ksu_unity_fps_api.pid
PKG=com.tencent.rmcn
OLD_RES=/data/adb/modules/ksu_res_scale

if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
fi
if [ -f "$STATE" ]; then
  . "$STATE" 2>/dev/null
  case "$HU_SAVED" in 0|1) settings put global heads_up_notifications_enabled "$HU_SAVED" ;; esac
fi
# Restore full physical resolution for normal use.
wm size reset 2>/dev/null
wm density reset 2>/dev/null
# If this module had disabled the old global LowerSize, hand it back on uninstall.
if [ -f "$MODDIR/.disabled_ksu_res_scale" ] && [ -f "$OLD_RES/disable" ]; then
  rm -f "$OLD_RES/disable"
fi
rm -f "$STATE" "$STATE.tmp" "$PIDFILE" "$PIDFILE.tmp" \
      /data/adb/ksu_unity_fps_api.log /data/adb/ksu_unity_fps_api.appconf.tmp
exit 0
