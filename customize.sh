# KernelSU customize.sh —— 安装时由安装器 source 执行
CONF=/data/adb/ksu_unity_fps_api.conf

if [ ! -f "$CONF" ]; then
  cat > "$CONF" <<'EOF'
# ===== Unity targetFrameRate (il2cpp API 调用) =====
# 目标帧率：165Hz 屏只能填 165（或 55/41/33 等整除档）
TARGET_FPS=165
# 游戏写回帧率时，用「高频重新调用 setter」代替 patch 指令；单位毫秒，0=只调一次
REAPPLY_MS=50
# libil2cpp.so 载入后再等多久才调用 VM API（毫秒），避开初始化竞态
START_DELAY_MS=3000
EOF
  chmod 644 "$CONF"
  ui_print " 已生成默认配置: $CONF"
else
  ui_print " 保留已有配置: $CONF"
  grep -q '^REAPPLY_MS=' "$CONF" || echo 'REAPPLY_MS=50' >> "$CONF"
  grep -q '^START_DELAY_MS=' "$CONF" || echo 'START_DELAY_MS=3000' >> "$CONF"
fi

ui_print " Unity targetFrameRate API 模块已安装（需 Zygisk / Zygisk Next）"
ui_print " 观察日志: logcat -s UnityFpsApi"
