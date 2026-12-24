#pragma once

// 目标游戏进程名（一般等于包名）；留空则不注入任何进程
#define TARGET_PACKAGE "com.tencent.rmcn"

// 165Hz 屏：165 才整除；设 120 会被向下取整到 82，设 60 到 55
#define TARGET_FPS 165

// 游戏周期性把帧率写回时，用「高频重新调用 setter」代替「patch 掉写回指令」
// 单位毫秒，默认 50ms（约每 8 个渲染帧刷一次）；不写任何游戏内存
// 0 = 只调用一次。旧配置里的 REAPPLY_INTERVAL（秒）已废弃，不再读取
#define REAPPLY_MS 50

// libil2cpp.so 载入后、首次触碰 VM API 前的等待（毫秒）。
// UFU 需要手调 delay 就是为避开 il2cpp_init 未完成的竞态；0=不等
#define START_DELAY_MS 3000

// libil2cpp.so 名称，加壳/改名过的游戏按需修改
#define IL2CPP_LIB_NAME "libil2cpp.so"

#define CONF_PATH "/data/adb/ksu_unity_fps_api.conf"
#define LOG_TAG "UnityFpsApi"
