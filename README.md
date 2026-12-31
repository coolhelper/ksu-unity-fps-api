# ksu_unity_fps_api — 120FPS 升级版（v2.1）

在原项目 [coolhelper/ksu-unity-fps-api](https://github.com/coolhelper/ksu-unity-fps-api) 上做同 ID 升级：保留 `ksu_unity_fps_api` 模块身份，直接覆盖旧版即可，不需要再装第二个插件。原机制不变：Zygisk 注入 Unity 主进程，通过 `libil2cpp.so` 导出的 C API 调用 `UnityEngine.Application.set_targetFrameRate`；**不 patch 游戏代码段、不写游戏内存、不写游戏全局变量**。

## 这一版做了什么

- 目标帧率从 165 改为 **120**，用于解锁后对齐 K Pad 2 当前的 120Hz 显示上限（游戏自身没有开放 120 档）。
- 每 **50ms** 重新调用一次 setter，保留游戏写回目标帧率后的解锁保持能力（原项目实测 50ms 可用）。
- 120 / 50ms / 3000ms 全部编译进 `zygisk/arm64-v8a.so`，**游戏进程不读取外部配置文件，游戏数据目录不落文件**。
- 只注入主进程 `com.tencent.rmcn`；不再给 `:xg_vip_service` 等没有 il2cpp 的子进程起 worker（旧版会白等 120 秒后报错）。
- 新增 root 守护进程（`service.sh` → `daemon.sh`）：游戏进入前台时临时关闭系统悬浮通知（Heads-up），切后台或退出后恢复原值，避免通知横幅造成掉帧尖峰。守护进程只读取 `/data/adb/ksu_unity_fps_api.conf`，不访问游戏数据目录。
- 不含任何反检测、隐藏 root/Zygisk/模块痕迹或绕过游戏环境检测的代码。

## 文件位置

- 模块：`/data/adb/modules/ksu_unity_fps_api/`
- root 配置：`/data/adb/ksu_unity_fps_api.conf`
- 守护日志：`/data/adb/ksu_unity_fps_api.log`
- 帧率日志：`logcat -s UnityFpsApi`

正常帧率日志：

```
worker up, target=120, reapply=50ms (compiled)
il2cpp API resolved
thread attached to il2cpp domain
called Application.set_targetFrameRate(120) via il2cpp API
reapplied 200 times (target=120)
```

## root 配置

```sh
CONFIG_VERSION=3
HEADS_UP_GUARD=1   # 游戏前台时临时关闭悬浮通知；0=关闭本功能
```

修改 `HEADS_UP_GUARD` 后守护进程约 2 秒内生效；如果处于游戏前台，需要回到桌面或重启游戏后重新进入前台才会重新套用。帧率参数是编译期常量，修改 `src/config.h` 后重新编译，再覆盖模块并重启。

## 安全与回滚

- 只改 `/data/adb/modules/ksu_unity_fps_api` 内的模块文件、`/data/adb` 下的配置/状态日志；不碰 boot、vbmeta、dtbo、内核、分区、CPU 电压或温控上限。
- 首次升级会备份旧配置为 `/data/adb/ksu_unity_fps_api.conf.bak-pre-v3`。
- 失败时可在 KernelSU 管理器禁用/卸载本模块，或把原 v1.4 模块目录与配置放回后重启。
- 解锁帧率仍依赖 Zygisk 注入。原项目 README 已明确说明 Zygisk 注入/root 环境属于另一类可检测面，在线游戏可能违反其条款；本项目不处理、不隐藏、不绕过这一层，也无法保证账号零封号风险。

## 编译

GitHub Actions 手动触发 `.github/workflows/build.yml`；或本地 Android NDK r25+：

```sh
ANDROID_NDK_HOME=/path/to/ndk ./build.sh
```

产出 `ksu_unity_fps_api.zip`。

## License

MIT（继承原项目）
