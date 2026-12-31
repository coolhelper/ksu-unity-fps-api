#!/usr/bin/env bash
# 用 Android NDK 编译，产物落到模块目录
set -e
: "${ANDROID_NDK_HOME:?请先设置 ANDROID_NDK_HOME 指向 NDK r25+}"
ROOT=$(cd "$(dirname "$0")" && pwd)
[ -f "$ROOT/src/zygisk.hpp" ] || { echo "缺少 src/zygisk.hpp"; exit 1; }
ABI=arm64-v8a
API=26
OUT="$ROOT/build"
MOD="$ROOT/dist"

rm -rf "$OUT" "$MOD"
rm -f "$ROOT/ksu_unity_fps_api.zip"
cmake -S "$ROOT" -B "$OUT" \
  -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" \
  -DCMAKE_BUILD_TYPE=Release
cmake --build "$OUT" -j"$(nproc)"

mkdir -p "$MOD/zygisk/$ABI" "$MOD/src"
cp "$OUT/libksu_unity_fps_api.so" "$MOD/zygisk/$ABI.so"
cp "$ROOT/module.prop" "$ROOT/customize.sh" "$ROOT/skip_mount" "$ROOT/README.md" \
   "$ROOT/service.sh" "$ROOT/daemon.sh" "$ROOT/uninstall.sh" "$MOD/"
chmod 755 "$MOD/service.sh" "$MOD/daemon.sh" "$MOD/uninstall.sh"
cp "$ROOT"/src/*.cpp "$ROOT"/src/*.h "$ROOT/CMakeLists.txt" "$ROOT/build.sh" "$MOD/src/"

( cd "$MOD" && zip -r -X "$ROOT/ksu_unity_fps_api.zip" . )
echo "完成：$ROOT/ksu_unity_fps_api.zip"
