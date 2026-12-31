# KernelSU customize.sh —— 安装时由安装器 source 执行
CONF=/data/adb/ksu_unity_fps_api.conf

# v1 的配置写入 /data/adb，但游戏进程实际读不到，且 TARGET_FPS=165、REAPPLY_MS=0。
# v2 首次升级时备份旧配置并迁移到 120 / 50ms；之后保留用户修改。
if [ -f "$CONF" ] && ! grep -q '^CONFIG_VERSION=2$' "$CONF"; then
  cp -af "$CONF" "$CONF.bak-v1" 2>/dev/null
  ui_print " 已备份旧配置: $CONF.bak-v1"
fi

if [ ! -f "$CONF" ] || ! grep -q '^CONFIG_VERSION=2$' "$CONF"; then
  cat > "$CONF" <<'EOF'
# ===== Unity targetFrameRate + 系统性能守护 v2 =====
CONFIG_VERSION=2
# 解锁后的目标帧率：当前设备显示上限为 120Hz，所以填 120
TARGET_FPS=120
# 游戏写回帧率时重新调用 setter；单位毫秒，50=约每 8 个 120 帧刷一次，0=只调一次
REAPPLY_MS=50
# libil2cpp.so 载入后等待多久再访问 VM API（毫秒）
START_DELAY_MS=3000
# 游戏在前台时临时关闭悬浮通知（切后台/退出后恢复原值）：1=开 0=关
HEADS_UP_GUARD=1
EOF
  chmod 644 "$CONF"
  ui_print " 已生成 v2 默认配置: $CONF（120 FPS / 50ms）"
else
  ui_print " 保留已有 v2 配置: $CONF"
fi

for f in service.sh daemon.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && chmod 755 "$MODPATH/$f"
done

ui_print " ksu_unity_fps_api v2 已安装（同 ID 升级，需 Zygisk Next）"
ui_print " 日志: logcat -s UnityFpsApi; 守护日志: /data/adb/ksu_unity_fps_api.log"
