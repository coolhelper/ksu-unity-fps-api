# KernelSU customize.sh —— 安装时由安装器 source 执行
CONF=/data/adb/ksu_unity_fps_api.conf
OLD_RES=/data/adb/modules/ksu_res_scale

# 120 FPS / 50ms / 3000ms 是编译期常量，游戏进程不读取任何配置文件。
# /data/adb 下只保留 root 守护进程的开关；从旧版升级先备份再重建。
if [ -f "$CONF" ] && ! grep -q '^CONFIG_VERSION=4$' "$CONF"; then
  cp -af "$CONF" "$CONF.bak-pre-v4" 2>/dev/null
  ui_print " 已备份旧配置: $CONF.bak-pre-v4"
fi

if [ ! -f "$CONF" ] || ! grep -q '^CONFIG_VERSION=4$' "$CONF"; then
  cat > "$CONF" <<'EOF'
# ===== ksu_unity_fps_api v2.2 系统守护配置（仅 root 读取）=====
# 帧率参数已编译进模块：TARGET_FPS=120、REAPPLY_MS=50、START_DELAY_MS=3000ms。
# 游戏数据目录不落任何文件。改帧率/重刷需改 src/config.h 重新编译。
CONFIG_VERSION=4
# 游戏在前台时临时关闭悬浮通知，切后台/退出后恢复原值：1=开 0=关
HEADS_UP_GUARD=1
# 仅游戏进程存活时启用低渲染分辨率，进程退出立即恢复100%：1=开 0=关
RES_GUARD=1
# 游戏内线性缩放百分比（40~100）；65 对应 1220x1954/292dpi。100=不缩放
RES_SCALE_PCT=65
EOF
  chmod 644 "$CONF"
  ui_print " 已生成 v2.2 配置: $CONF（120 FPS；游戏内 65% 分辨率；退出恢复 100%）"
else
  ui_print " 保留已有 v2.2 配置: $CONF"
fi

# 旧 LowerSize 是全局缩放；本版把它并入同一模块并改为游戏进程级触发。
# 停用它，避免开机又把全局分辨率改成 75%。卸载本模块时会恢复它的启用状态。
if [ -d "$OLD_RES" ] && [ ! -f "$OLD_RES/disable" ]; then
  touch "$OLD_RES/disable"
  : > "$MODPATH/.disabled_ksu_res_scale"
  ui_print " 已停用旧的全局 LowerSize（由本模块接管游戏内缩放）"
fi

for f in service.sh daemon.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && chmod 755 "$MODPATH/$f"
done

ui_print " ksu_unity_fps_api v2.2 已安装（同 ID 升级，需 Zygisk Next）"
ui_print " 日志: logcat -s UnityFpsApi; 守护日志: /data/adb/ksu_unity_fps_api.log"
