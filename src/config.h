#pragma once

// 目标游戏进程名（必须与桌面启动的进程名完全一致）
#define TARGET_PACKAGE "com.tencent.rmcn"

// 以下三项编译进 zygisk/arm64-v8a.so，不再由游戏进程读取外部文件：
// 游戏 UID 访问 /data/adb 不可靠，而把配置写进游戏数据目录既不必要也增加痕迹。
// 目标 120：与 K Pad 2 当前 120Hz 显示上限对齐；游戏自身未开放 120，
// 仍由本模块的 il2cpp set_targetFrameRate 调用完成解锁。
#define TARGET_FPS 120

// 游戏写回帧率时重新调用 setter（不 patch 游戏代码、不写游戏内存）。
// 单位毫秒；50ms 为原项目实测可用值，保留解锁所需的重刷。
#define REAPPLY_MS 50

// libil2cpp.so 进入 maps 后先等待，避免 il2cpp_init 尚未完成时访问 VM API。
// 单位毫秒，0=不等待。不要随意改小，原项目记录过因此 abort。
#define START_DELAY_MS 3000

// libil2cpp.so 名称（当前目标版本未改名/加壳）
#define IL2CPP_LIB_NAME "libil2cpp.so"

#define LOG_TAG "UnityFpsApi"
