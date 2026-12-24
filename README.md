# ksu-unity-fps-api

给 Unity il2cpp 游戏把 `Application.targetFrameRate` 拉到屏幕刷新率的 Zygisk 模块。

和常见的解锁帧率工具走的路子不一样：它不 patch `libil2cpp.so` 的指令，不改函数体，也不写 Unity 的全局变量。注入之后通过 `libil2cpp.so` 自己导出的 C API，找到 `UnityEngine.Application.set_targetFrameRate`，正常 `il2cpp_runtime_invoke` 一次传 165。行为上等同于游戏脚本自己写了一行 `Application.targetFrameRate = 165`，代码段没有任何差异。

开发时的目标机是 Redmi K Pad 2（yili / HyperOS 3 / Android 16，165Hz），目标包 `com.tencent.rmcn`。包名是编译期常量，写在 `src/config.h`，换游戏要重编译。

## 为什么不 patch

UnityFPSUnlocker 的 `mod_opcode` 是把游戏写回 30/60 帧的那段指令禁掉，效果直接，但会在 `libil2cpp.so` 的代码段留下差异。段 CRC、opcode 自检、完整性扫描查的就是这块，项目 README 里自己也标了"由于修改内存，可能被反作弊检测到"。

替代思路不是把 patch 藏得更好，而是根本不 patch。游戏把帧率写回去也没关系，用高频重新调用 setter 把值刷回来就行。代价是写回和刷回之间可能掉几帧，好处是不产生代码段差异——"内存修改被检测"这一类问题从实现上就不存在了。

这不等于反反作弊。Zygisk 注入本身是另一类检测面：maps 里的模块 so、Zygote 痕迹、root 环境检查。拿"春秋 Native check-Eros"这类工具扫，会报 `[Hook] Suspicious library injection (zygisk/riru/xposed)`，这是真实结果，不是误报。这个项目不处理、也不打算处理这一层。

## 165 这个数不能随便填

Unity 移动端忽略 `QualitySettings.vSyncCount`，只认 `Application.targetFrameRate`，而且渲染帧率只能是刷新率的整数分之一，请求值向下取整到最近的整除档。165Hz 屏上：

- 165 → 165/1，正好
- 120 → 掉到 82，60 → 掉到 55，帧率对不上会抖
- `targetFrameRate = -1` 在移动端固定 30 帧，跟屏幕刷新率无关

`OnDemandRendering.renderFrameInterval` 是除法因子，只能降不能升。所以升帧只有 setter 这一条路。

实际上限还受算力约束。165 只是"允许的上限"，每帧得在 6.06ms 内画完才能跑满；实测这台机器上加载页 119、对局 111 左右，CPU 已经 87%，再降重刷间隔也榨不出来，得从渲染负载下手。

## 刷入

Release 里那个 zip 直接刷，KSU 管理器 → 从本地安装 → 重启。需要 Zygisk 或 Zygisk Next 提供 Zygisk API。

配置在 `/data/adb/ksu_unity_fps_api.conf`，刷入时自动生成：

```
TARGET_FPS=165          # 165Hz 屏只能填整除档
REAPPLY_MS=50           # 重刷间隔，毫秒；0=只调一次
START_DELAY_MS=3000     # 载入 il2cpp 后、首次调用 VM API 前的等待
```

改完**彻底结束游戏进程再重开**，worker 只在进程启动时读一次配置，不用重启手机也不用重编译。

看日志：

```
logcat -s UnityFpsApi
```

正常顺序应该是：

```
worker up, target=165, reapply=50ms
il2cpp API resolved
thread attached to il2cpp domain
called Application.set_targetFrameRate(165) via il2cpp API
reapplied 200 times (target=165)
```

出现 `libil2cpp.so not loaded after 120s` 说明不是 Unity il2cpp，或者 so 改过名（`IL2CPP_LIB_NAME`）；`set_targetFrameRate not found` 多半是导出符号被裁了。

## 几个时序坑

都是在这台机器上真踩过的，代码里的顺序别随便动。

**线程起在 `postAppSpecialize`，不是 `preAppSpecialize`。** 一开始把 `dlopen` 和 `pthread_create` 放在 pre 里，zygote 刚 fork、还没 specialize，ART 没初始化完，uid/SELinux 上下文马上要切。这时候冒出来的 native 线程跟 specialize 抢跑，游戏点开 5 秒内黑屏闪退，日志只有一行 `worker up`。挪到 post 就好了。

**单 so。** 早期版本是宿主 so 在 post 里 `dlopen` 一个独立的 `libfps_worker.so`，再 `DLCLOSE_MODULE_LIBRARY` 自卸。覆盖安装同 ID 模块时 KSU 会把新内容放在 `modules_update/`、重启才替换，这段时间 Zygisk 仍加载着缓存的宿主 so，按绝对路径找 worker 库就找不到了，日志刷两行 `dlopen worker failed`。现在 launcher 和 worker 一起编进 `zygisk/arm64-v8a.so`，不再 dlclose，只要 Zygisk 能加载模块就一定能起线程。

**`libil2cpp.so` 进 maps ≠ 能调 VM API。** 早期"轮询到 so 就动手"，结果 tombstone 里 `__pthread_start → 我们的 so → 一堆 libil2cpp.so → abort`，il2cpp 内部断言失败。`il2cpp_init` 还没跑完，这段窗口得等，UFU 要手调 `delay` 也是这个原因，这里用 `START_DELAY_MS` 兜住。

**先 attach，再碰任何 VM API。** 自建 native 线程必须先 `il2cpp_thread_attach(domain)`，然后才能 `domain_get_assemblies` / `class_from_name` / `runtime_invoke`。曾经写反了——先遍历 assembly 找 setter、最后才 attach，一进 `libil2cpp.so` 就 abort。现在顺序是：等 so → 延迟 → 等 domain → attach → 找 setter → invoke。

**找 setter 不依赖 assembly 名。** 遍历 domain 里所有 assembly，直接试 `il2cpp_class_from_name(image, "UnityEngine", "Application")`，比写死 `UnityEngine.CoreModule.dll` 跨版本稳。返回值是 `Il2CppMethod*`，`set_targetFrameRate` 一个参数，primitive 传值地址即可，静态方法 `obj` 传 `nullptr`。`runtime_invoke` 抛托管异常时直接停掉重刷，不再反复触发。

**50ms 够用。** 一开始 2 秒刷一次，游戏写回 90 档后能稳住 90；改成 500ms 仍有空窗；50ms 实测连刷 6200 次（约 5 分钟）无异常，把 90 帧档顶到了 111~119。开销可以忽略。

## 编译

需要 Android NDK r25+ 和 cmake：

```
ANDROID_NDK_HOME=/path/to/ndk ./build.sh
```

产出 `ksu_unity_fps_api.zip`。`src/zygisk.hpp` 来自官方 zygisk-module-sample，已内置，不用另找。

仓库的 Actions 里也有个手动触发的 workflow，ubuntu-latest 镜像预装了 NDK 和 CMake，点一下就能出可刷 zip，不用本地装环境。

## 边界

- 只解决"内存 patch 被扫"这一类问题。注入痕迹、root 环境、反作弊和风控都不在这个项目的范围里，也不提供绕过做法。
- 在线对抗网游的帧率上限常由服务端或机型白名单下发，客户端注入可能不生效，也可能违反条款。开发时用的是训练岛场景，正式对局请自己掂量账号风险。
- `libil2cpp.so` 导出符号被裁剪或加密时 `dlsym` 拿不到 API，得针对具体版本做符号定位，那是另一件事了。
