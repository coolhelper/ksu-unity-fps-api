#!/system/bin/sh
# KernelSU late_start service: detach the daemon and return immediately.
MODDIR=${0%/*}
[ -f "$MODDIR/disable" ] && exit 0
[ -f "$MODDIR/daemon.sh" ] || exit 0

if command -v nohup >/dev/null 2>&1; then
  nohup sh "$MODDIR/daemon.sh" >/dev/null 2>&1 &
else
  sh "$MODDIR/daemon.sh" >/dev/null 2>&1 &
fi
exit 0
