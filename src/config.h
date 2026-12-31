#pragma once

// 目标游戏进程名（一般等于包名）；留空则不注入任何进程
#define TARGET_PACKAGE "com.tencent.rmcn"

// 目标 120：与 K Pad 2 当前 120Hz 渲染上限对齐。游戏自身未开放 120，
// 仍由本模块的 il2cpp set_targetFrameRate 调用完成解锁。
#define TARGET_FPS 120

// 游戏周期性把帧率写回时，用「高频重新调用 setter」代替「patch 掉写回指令」
// 单位毫秒，默认 50ms（约每 8 个渲染帧刷一次）；不写任何游戏内存
// 0 = 只调用一次（v2 起真正生效；旧版解析器会把 0 当成未设置而回退到 50）
#define REAPPLY_MS 50

// libil2cpp.so 载入后、首次触碰 VM API 前的等待（毫秒）。
// UFU 需要手调 delay 就是为避开 il2cpp_init 未完成的竞态；0=不等
#define START_DELAY_MS 3000

// libil2cpp.so 名称，加壳/改名过的游戏按需修改
#define IL2CPP_LIB_NAME "libil2cpp.so"

// 必须放在游戏进程 UID 可读的位置：/data/adb 是 0700 root，注入线程读不到。
// 根目录配置由模块 daemon 填充后同步到这里；读不到时使用上面的编译默认值。
#define CONF_PATH "/data/user/0/com.tencent.rmcn/files/fp"
#define LOG_TAG "UnityFpsApi"
