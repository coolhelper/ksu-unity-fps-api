# ksu_unity_fps_api — 失控进化 120FPS + 游戏内低分辨率守护（v2.2）

在原项目 [coolhelper/ksu-unity-fps-api](https://github.com/coolhelper/ksu-unity-fps-api) 上做同 ID 升级，并把原 `LowerSize` 的分辨率缩放并入同一个模块。安装后只需保留一个 `ksu_unity_fps_api`，旧 `LowerSize` 会被自动停用（卸载本模块时恢复它的启用状态）。

原帧率机制不变：Zygisk 只注入游戏主进程，通过 `libil2cpp.so` 导出的 C API 调用 `UnityEngine.Application.set_targetFrameRate`；**不 patch 游戏代码段、不写游戏内存/全局变量、不读写游戏数据目录、不读取任何外部配置文件**。

## 这一版做了什么

- 目标帧率从 165 改为 **120**，对齐 K Pad 2 当前 120Hz 显示上限（游戏自身未开放 120 档，由本模块解锁）。
- 每 **50ms** 重新调用一次 setter，保留游戏写回目标帧率后的解锁能力（原项目实测 50ms 可用）。
- 120 / 50ms / 3000ms 全部编译进 `zygisk/arm64-v8a.so`；游戏 UID 不读任何配置文件，游戏数据目录不落文件。
- 只注入主进程 `com.tencent.rmcn`，不再给 `:xg_vip_service` 等无 il2cpp 子进程起 worker。
- 新增 root 守护（`service.sh` → `daemon.sh`），**只读** `/data/adb/ksu_unity_fps_api.conf`：
  - **游戏进程存活期间**：按 `RES_SCALE_PCT` 等比例降低 `wm size`/`wm density`；默认 65% = 1220×1954 / 292dpi。
  - **游戏进程退出后**：立即 `wm size reset` / `wm density reset`，恢复 100% 物理分辨率（1880×3008 / 450dpi）。
  - 开机先把分辨率重置为 100%，只在游戏进程存在时切换，不影响日常桌面/其他应用。
  - 游戏进入前台时临时关闭系统悬浮通知（Heads-up），切后台或退出后恢复原值。
- 不含任何反检测、隐藏 root/Zygisk/模块痕迹或绕过游戏环境检测的代码。不碰 boot/vbmeta/分区/内核/电压/温控上限。

## 实测记录（K Pad 2，2026-12-31，本机）

采集时排除了无线调试/消息悬浮通知的干扰；120Hz 显示上限保持开启。不同采样之间场景并非严格相同，数值用于看量级和瓶颈方向。

| 配置 | 采样时长 | 平均 FPS | 帧间隔 p50 / p95 / p99 | 同一测试下的观察 |
|---|---:|---:|---|---|
| 原插件（目标 165，50ms 重刷）+ 全局 75% | 173.7s | 81.4 | 8.36 / 24.95 / 25.06 ms | 约四成帧跨过至少一个垂直同步；修改 `/data/adb` 旧配置没有改变 worker 日志，旧配置读取路径在游戏 UID 下不可用 |
| 仅把目标改为 120、75% | 442.8s | 102.5 | 8.335 / 16.675 / 25.0 ms | UnityMain 经常 100%，GPU 未跑满；轻/中场景可达 115–120，重场景回落到约 85–109 |
| v2.2：目标 120 + 游戏内 65% | 245.4s | 104.0 | 8.335 / 16.668 / 24.984 ms | 轻/中场景持续 115–120；重场景约 85–100。此时 UnityMain 仍 95–100%（4.1–4.2GHz 超大核），GPU 约 61–69% 利用率 |
| 同局对照：65% → 60% | 45s → 42s | 92.9 → 94.4 | p50 均 8.34，p95 均约 16.7 ms | 降低到 60% 没有有意义的提升，证明剩余瓶颈是游戏主线程而非像素填充 |

另外做过 45 秒 GED 最低频实验（GPU 最低频抬到 1222MHz，温控上限与电压未动，脚本自动还原）：GPU 平均频率从约 401MHz 升到 1203MHz、GPU 温度约 +2°C，但同局 FPS 随场景波动，未观察到持续收益，因此**没有把 GPU 强制提频放进最终模块**。

结论：这一版把解锁目标对齐到 120 并修掉了旧配置不可读、子进程白等、悬浮通知掉帧等问题；但《失控进化》重场景的 Unity 主线程本身在 4.1–4.2GHz 单核上已跑满，纯系统层优化无法把它硬推到全程锁死 120。继续降低分辨率、抬 GPU 频率都没有持续收益。没有修改游戏代码/内存或加入反检测，因此也无法承诺账号零风险。

## 文件位置

- 模块：`/data/adb/modules/ksu_unity_fps_api/`
- root 配置：`/data/adb/ksu_unity_fps_api.conf`（仅 root 守护读取）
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

正常守护日志示例：

```
daemon started (pid ..., root config only)
game resolution -> 1220x1954/292 (65%)
game foreground
heads-up guard ON
...
game process ended -> resolution restored to 100%
heads-up guard restored to 1
```

## root 配置

```sh
CONFIG_VERSION=4
HEADS_UP_GUARD=1   # 游戏前台时临时关闭悬浮通知；0=关闭本功能
RES_GUARD=1        # 游戏进程存活时切低分辨率；0=关闭分辨率守护
RES_SCALE_PCT=65   # 游戏内线性缩放：40~100；65=1220x1954/292dpi，100=不缩放
```

- 改 `HEADS_UP_GUARD` 约 2 秒内生效；若在游戏中，需要切后台/重启游戏再回前台才会重新套用。
- 改 `RES_SCALE_PCT` 后，若游戏正在运行，守护会在下一轮检测到变化并重新应用；下次启动新游戏进程也按新值生效。想保留 75% 可以改成 75；不想要游戏内缩放可设 `RES_GUARD=0`。
- 帧率/重刷/启动延迟为编译期常量，修改 `src/config.h` 后重新编译、覆盖模块并重启。

## 安全与回滚

- 只改 `/data/adb/modules/ksu_unity_fps_api` 内的模块文件、`/data/adb` 下配置/状态日志，以及游戏运行时的 `wm size/density` 与悬浮通知开关；不碰分区、内核、电压或温控上限。
- 首次升级会备份旧配置为 `/data/adb/ksu_unity_fps_api.conf.bak-pre-v4`；旧 `LowerSize` 的 `disable` 标记会在卸载本模块时移除。
- 失败时可把原 v1.4 模块目录与配置放回后重启；当前设备保留有原模块和原配置备份。
- 解锁帧率仍依赖 Zygisk 注入。原项目 README 已明确说明 Zygisk 注入/root 环境属于另一类检测面，在线游戏可能违反其条款；本模块不处理、不隐藏、不绕过这一层，也无法保证账号零封号风险。

## 编译

GitHub Actions 手动触发 `.github/workflows/build.yml`；或本地 Android NDK r25+：

```sh
ANDROID_NDK_HOME=/path/to/ndk ./build.sh
```

产出 `ksu_unity_fps_api.zip`。

## License

MIT（继承原项目）
