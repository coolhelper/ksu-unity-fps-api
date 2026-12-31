#!/system/bin/sh
# Best-effort cleanup when the module is uninstalled.
PKG=com.tencent.rmcn
STATE=/data/adb/ksu_unity_fps_api.state
PIDFILE=/data/adb/ksu_unity_fps_api.pid

if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
fi
if [ -f "$STATE" ]; then
  . "$STATE" 2>/dev/null
  case "$HU_SAVED" in 0|1) settings put global heads_up_notifications_enabled "$HU_SAVED" ;; esac
fi
rm -f "$STATE" "$STATE.tmp" "$PIDFILE" "$PIDFILE.tmp" \
      /data/adb/ksu_unity_fps_api.log /data/adb/ksu_unity_fps_api.appconf.tmp
rm -f "/data/user/0/$PKG/files/fp"
exit 0
