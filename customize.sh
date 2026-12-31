# KernelSU customize.sh —— 安装时由安装器 source 执行
CONF=/data/adb/ksu_unity_fps_api.conf

# 120 FPS / 50ms / 3000ms 是编译期常量，不依赖游戏进程读取配置文件。
# /data/adb 下只保留 root 守护进程的开关；从任何旧版升级都先备份再重建。
if [ -f "$CONF" ] && ! grep -q '^CONFIG_VERSION=3$' "$CONF"; then
  cp -af "$CONF" "$CONF.bak-pre-v3" 2>/dev/null
  ui_print " 已备份旧配置: $CONF.bak-pre-v3"
fi

if [ ! -f "$CONF" ] || ! grep -q '^CONFIG_VERSION=3$' "$CONF"; then
  cat > "$CONF" <<'EOF'
# ===== ksu_unity_fps_api v2.1 系统守护配置（仅 root 读取）=====
# 帧率参数已编译进模块：TARGET_FPS=120、REAPPLY_MS=50、START_DELAY_MS=3000ms。
# 不把任何配置写进游戏数据目录。改帧率需改 src/config.h 重新编译。
CONFIG_VERSION=3
# 游戏在前台时临时关闭悬浮通知，切后台/退出后恢复原值：1=开 0=关
HEADS_UP_GUARD=1
EOF
  chmod 644 "$CONF"
  ui_print " 已生成 v2.1 配置: $CONF（仅 root 守护读取）"
else
  ui_print " 保留已有 v2.1 配置: $CONF"
fi

for f in service.sh daemon.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && chmod 755 "$MODPATH/$f"
done

ui_print " ksu_unity_fps_api v2.1 已安装（同 ID 升级，需 Zygisk Next）"
ui_print " 120FPS 编译常量；日志: logcat -s UnityFpsApi"
