# ksu-unity-fps-api

给 Unity il2cpp 游戏把 `Application.targetFrameRate` 拉到屏幕刷新率的 Zygisk 模块。

不 patch `libil2cpp.so` 的指令，也不写 Unity 的全局变量。注入后用 `libil2cpp.so` 自己导出的 C API 找到 `UnityEngine.Application.set_targetFrameRate`，正常 `il2cpp_runtime_invoke` 一次传 165；游戏把值写回去就高频再调一次。行为上等同于脚本里写了一行 `Application.targetFrameRate = 165`，代码段没有差异。

开发机是 Redmi K Pad 2（yili / HyperOS 3 / Android 16，165Hz），目标包 `com.tencent.rmcn`。包名是编译期常量，写在 `src/config.h`，换游戏要重编译。

## 实测

加载页 119 FPS，训练岛 111 FPS，日志里重刷连着走了 6200 次没断。

165 只是允许的上限，每帧得在 6.06ms 内画完才能跑满；这台机器 CPU 87% 时就卡在 111~119，再调重刷间隔也榨不出来，得从渲染负载下手。配合 `ksu-res-scale` 把渲染像素降一档效果更明显。

Unity 移动端忽略 `QualitySettings.vSyncCount`，只认 `targetFrameRate`，渲染帧率只能是刷新率的整数分之一，请求值向下取整。165Hz 屏上 165 正好整除，120 掉到 82、60 掉到 55，都会抖。`targetFrameRate = -1` 在移动端固定 30 帧。`OnDemandRendering.renderFrameInterval` 是除法因子，只能降不能升。

## 安装

Release 里的 zip 直接刷：KSU 管理器 → 从本地安装 → 重启。需要 Zygisk 或 Zygisk Next。

配置 `/data/adb/ksu_unity_fps_api.conf`，刷入时自动生成：

```
TARGET_FPS=165
REAPPLY_MS=50
START_DELAY_MS=3000
```

改完**彻底结束游戏进程再重开**，worker 只在进程启动时读一次配置，不用重启手机也不用重编译。

```
logcat -s UnityFpsApi
```

正常顺序：

```
worker up, target=165, reapply=50ms
il2cpp API resolved
thread attached to il2cpp domain
called Application.set_targetFrameRate(165) via il2cpp API
reapplied 200 times (target=165)
```

`libil2cpp.so not loaded after 120s` 说明不是 Unity il2cpp，或者 so 改过名（改 `IL2CPP_LIB_NAME`）；`set_targetFrameRate not found` 多半是导出符号被裁了。

## 编译

Android NDK r25+ 和 cmake：

```
ANDROID_NDK_HOME=/path/to/ndk ./build.sh
```

产出 `ksu_unity_fps_api.zip`。`src/zygisk.hpp` 来自官方 zygisk-module-sample，已内置。仓库的 Actions 里也有手动触发的 workflow，ubuntu-latest 预装了 NDK 和 CMake，点一下就能出 zip。

## 实现笔记

几个时序坑，都是在这台机器上真踩过的，代码里的顺序别随便动。

**线程起在 `postAppSpecialize`。** 一开始放在 pre 里，zygote 刚 fork、还没 specialize，ART 没初始化完，native 线程跟 specialize 抢跑，游戏点开 5 秒内黑屏闪退，日志只有一行 `worker up`。

**单 so。** 早期版本宿主在 post 里 `dlopen` 独立的 `libfps_worker.so` 再 `DLCLOSE_MODULE_LIBRARY` 自卸。覆盖安装同 ID 模块时 KSU 把新内容放在 `modules_update/`、重启才替换，这段时间 Zygisk 仍加载着缓存的宿主 so，按绝对路径找 worker 库就报 `dlopen worker failed`。现在 launcher 和 worker 一起编进 `zygisk/arm64-v8a.so`，不 dlclose。

**`libil2cpp.so` 进 maps ≠ VM 可用。** 早期"轮询到 so 就动手"，tombstone 一路 `__pthread_start → 我们的 so → 一堆 libil2cpp.so → abort`，内部断言失败。`il2cpp_init` 还没跑完，用 `START_DELAY_MS` 等这段窗口，UFU 要手调 `delay` 也是这个原因。

**先 attach，再碰 VM API。** 自建线程必须先 `il2cpp_thread_attach(domain)`，然后才 `domain_get_assemblies` / `class_from_name` / `runtime_invoke`。写反过一次，一进 `libil2cpp.so` 就 abort。现在顺序是：等 so → 延迟 → 等 domain → attach → 找 setter → invoke。

**找 setter 不依赖 assembly 名。** 遍历 domain 里所有 assembly，直接试 `il2cpp_class_from_name(image, "UnityEngine", "Application")`，比写死 `UnityEngine.CoreModule.dll` 跨版本稳。`set_targetFrameRate` 一个参数，primitive 传值地址，静态方法 `obj` 传 `nullptr`。`runtime_invoke` 抛托管异常时停掉重刷。

**50ms 够用。** 2 秒刷一次压不住 90 帧档，500ms 还有空窗，50ms 实测连刷 6200 次无异常。开销可以忽略。

## 已知问题

- Zygisk 注入本身是另一类检测面：maps 里的模块 so、Zygote 痕迹、root 环境检查。拿环境检测工具扫会报 `Suspicious library injection`，这是真实结果。这个项目不处理这一层。
- 在线对抗网游的帧率上限常由服务端或机型白名单下发，客户端注入可能不生效，也可能违反其条款。开发时用的是训练岛场景。
- `libil2cpp.so` 导出符号被裁剪或加密时 `dlsym` 拿不到 API，得针对具体版本做符号定位。
- 和 UFU 的 `mod_opcode` 比，这里不禁掉写回指令，写回和刷回之间可能掉几帧。

## License

MIT
