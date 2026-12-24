cmake_minimum_required(VERSION 3.22.1)
project(ksu_unity_fps_api CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# 隐藏无关符号，减小模块面
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
add_compile_options(-fno-rtti -fno-exceptions -Os -ffunction-sections -fdata-sections)
add_link_options(-Wl,--gc-sections)

# src/zygisk.hpp 已内置（来自官方 zygisk-module-sample）
include_directories(src)

# 单个 so：launcher + worker 一起编进 zygisk/arm64-v8a.so。
# 不再 dlopen 第二个 so —— 模块更新期间 /data/adb/modules/<id>/lib 可能暂不可用。
add_library(ksu_unity_fps_api SHARED src/launcher.cpp src/worker.cpp)
target_link_libraries(ksu_unity_fps_api log)
