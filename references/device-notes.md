# MiTV4-ANSM0 / Android 6 设备基线与限制

## 设备基线（2026-12 实测）
- 机型：Xiaomi `MiTV4-ANSM0`（device `xmen`），Android **6.0.1 / SDK 23**，ABI `armeabi-v7a`，CPU 按 dex2oat 参数为 cortex-a9
- 屏幕：1280×720 @ 213dpi；固件 `21.11.13.2897`；内存 1GB，存储 eMMC
- 原桌面：`com.mitv.tvhome/.MainActivityUserMode`
- 无线 ADB：`<电视IP>:5555`（本例 `192.168.31.5`）；**每次重启电视后需在电视上重新打开无线 ADB**
- 工具链：adb `~/Library/Android/cyt/platform-tools/adb`，JDK 17 `~/Library/Android/cyt/jdk-17.0.21.1+2/Contents/Home`，SDK `~/Library/Android/sdk`（platforms;android-36、build-tools;35.0.0、aapt2）

## 已装应用（最终保留 3 个视频 + 系统无线投屏 + 桌面）
| 应用 | 包名 | 版本 | 入口 Activity |
|---|---|---|---|
| 极简桌面（主屏幕） | `com.gathin.tvhome` | 3.0-living.1（debug） | `.MainActivity` |
| 腾讯 云视听极光极速版 | `com.ktcp.svideo` | 4.7.2.30000 | `com.ktcp.video.activity.OpenJumpActivity`（落地 `HomeActivity`） |
| 芒果 TV | `com.starcor.mango` | 最终 7.1.701.383.3（旧版）；新版 7.2.302 会跳出 | `com.mgtv.tv.jump.view.ActionParseActivity`（落地 `ChannelHomeActivity` / `VodDynamicActivity`） |
| 央视频 TV 轻量版 | `com.newtv.cboxtv` | 5.9.8 | `tv.newtv.cboxtv.SplashActivity`（落地 `MainActivity`） |
| 小米无线投屏（系统） | `com.xiaomi.mitv.smartshare` | 1.8.79 / 1.8.92-20220125（两处版本号） | `com.xiaomi.mitv.smartshare.MainActivity` |
| 已卸载（包保留） | 优酷 `com.cibn.tv` 14.0.1.2、爱奇艺 `com.gitvdemo.video` 17.0.0.224560 | | 启动触发 dex2oat 反复 ANR / 过重 |

说明：三个视频包都**没有声明 `LEANBACK_LAUNCHER`**，靠 `config.xml` 的 `dock_apps` / `library_apps` 预置；桌面 Dock 顺序即 `dock_apps` 顺序，最终为 **腾讯 → 芒果 → 央视频 → 无线投屏**（`电视设置` 为桌面固定入口，不在数组里）。

### 系统「无线投屏」被停用的恢复
- 现象：`dumpsys package com.xiaomi.mitv.smartshare` 显示 `enabled=2`（`lastDisabledCaller=com.mitv.tvhome`），应用列表里没有它；`pm enable com.xiaomi.mitv.smartshare` 报 `uid 1000` 权限错误。
- 处理：`scripts/tv.sh restore-sysapp com.xiaomi.mitv.smartshare` —— `adb pull /data/app/com.xiaomi.mitv.smartshare-1/base.apk` 后用 `pm install -r` 同版本重装，`enabled` 自动归 0 且可正常启动；本地留一份 `private/apk/smartshare-tv.apk` 便于离线恢复。若 `dock_apps` 加包名后桌面没变化，说明桌面 APK 还没重编（改配置必须重编再装）。

## Android 6（未 root）限制与事实
- `cmd package set-home-activity` 不存在；`pm disable-user com.mitv.tvhome`、`pm hide` 被签名保护拒绝；`clearPackagePreferredActivities` 报 `SecurityException`（需 `SET_PREFERRED_APPLICATIONS`）。
- 开机广播 `BOOT_COMPLETED` 因包 `stopped=true` 不派发（且不能靠 force-stop 后自启）；所以开机接管由**无障碍服务 `HomeKeyService` 绑定后主动把桌面拉到前台**完成。
- `am force-stop com.gathin.tvhome` 会把它的无障碍条目从 `enabled_accessibility_services` 移除 → Home/开机接管失效，必须重写设置恢复（`scripts/tv.sh enable-a11y`）。
- `adb shell input keyevent` 注入的按键**不经过无障碍按键过滤**（日志没有 `key KEYCODE_HOME`），所以即时 Home 接管只能用实体遥控器验证。
- `run-as com.gathin.tvhome` 可读 `files/cleanhome.log`；Android 6 上 `run-as` 写文件受限（不能用改文件方式改应用库）。
- 系统无 `cmd`（`cmd notification`/`cmd jobscheduler` 不可用）。
- `appops set RUN_IN_BACKGROUND ignore`、`pm disable <component>` 等对第三方包需权限，shell 被拒。

## 实测基线数据（20:08–20:12，系统空闲、dex2oat=0）
| 项目 | 数值 |
|---|---|
| 极简桌面冷启动（Displayed） | +917ms |
| Home 键返回（实体遥控器，日志） | 208ms（改前约 5s 且先闪原桌面） |
| 开机自动接管 | 约开机后 17–20s 成功（`bootAttempt #0 home opened` → `bootCatch stop (ours)`） |
| 腾讯视频 冷 / 热 | 1.38s / 1.29s |
| 央视频 冷 / 热 | 1.75s / 1.46s（Splash 到达偏慢，wall 约 13s 为 adb 轮询假象，以 Displayed 为准） |
| 芒果 TV 7.2.302 稳定后 冷 / 热 | 2.23s / 0.26s；升级后首次冷启 4.7–5.3s（dex2oat 期间，不代表稳定值） |
| 芒果 TV 7.1.701 首启冷 | 4.2s（刚降级后首启），之后正常 |
| 空闲内存 MemAvailable | 424–517MB（清理后台后；总内存 1GB） |
| 空闲 CPU | 0–1% |

## 性能干扰源（测速/卡顿先查这些）
- `dex2oat`：开机 `BackgroundDexOptService` 或**安装/升级应用（含重装桌面）**后触发，能占 30–60% CPU 并堵磁盘；用 `ps | grep dex2oat` 观察，等它结束（约 1 分钟）再测速。优酷自身启动还会起子 dex2oat，反复 ANR 的直接原因。
- 腾讯视频 `:upgrade` 进程与 `DaemonJobService` 保活：force-stop 后约 3–5 秒被 JobScheduler 重新拉起，20–30MB 空闲进程常驻，**无 root 清不掉**（`appops`、`pm disable` 均被拒），不要反复强停。
- 芒果 TV 会**自行下载升级包并静默升级**（`/data/user/0/com.starcor.mango/cache/apk/HunanOTT_*.apk`），升级过程重、新版 7.2.302 打开后跳出 → 回退旧版：`scripts/tv.sh downgrade <mango-old.apk>`（`pm install -r -d` 成功且保留数据）。
- 安装大包用 `adb push /sdcard/x.apk` + `pm install -r`；直接 `adb install` 在无线 ADB 下易卡 offline（需重启电视恢复）。

## 动态壁纸（Android 6 适配）
- 上游要求 3840×2160 横屏 MP4；本 skill 补丁（`v1.0.2`）放宽到横屏 MP4（640×360～4096×2304）。**本机 `MediaMetadataRetriever` 报的尺寸是真实的一半**（1280×720 → `640x360`，见日志 `verify … 640x360`），但 `MediaPlayer` 实际以 `1280x720` 解码（日志 `home playing 1280x720`、`SurfaceFlinger` HWC 层 1280×720）。
- 目录：`/sdcard/Android/data/com.gathin.tvhome/files/dynamic-wallpapers/`，选择项存在 `shared_prefs/video_wallpaper.xml` 的 `home` / `clock` 键。
- 权限：桌面 Manifest 声明了 `READ/WRITE_EXTERNAL_STORAGE`，安装后须 `pm grant`（`scripts/tv.sh grant-storage`）；不授权时 `listFiles()` 返回空，壁纸推得进去但列表里看不见。`import` 需要系统文档选择器，本 TV 没有，点「导入本地视频」无反应。
- 推文件：`scripts/tv.sh wallpaper <mp4>` 会先 push 到 `/sdcard/_cyt_wallpaper.mp4`，再 `run-as com.gathin.tvhome cp` 到目标目录并核对 md5；直接 `adb push` 覆盖已有文件在本机曾出现「推成功但内容没变」。
- 样例：`assets/sample-blue-silk-720p.mp4`（蓝黑基调）与 `assets/sample-green-silk-720p.mp4`（绿黑基调），自生成 1280×720、12s、20fps、H.264、约 2.3MB 无缝循环流光；可用 `scripts/gen-flow-wallpaper.swift <blue|green> <out.mp4>` 重新生成。另有 AI 生成人物动画的循环化脚本参考 `/tmp/make_loop.swift` 的做法（AVAssetReader 解码 → CGContext 交叉淡入 0.5s → AVAssetWriter 重编码）。
- 播放机制：`VideoWallpaper` 独立 `SurfaceView` + `MediaPlayer`，静音、循环、无唤醒锁，离开页面即停；主页 12% 暗幕、时钟屏 30%。
- 电视实测（2026-12-29 13:30）：桌面 APK 3.6MB（`lastUpdateTime 13:30:45`，`versionName 3.0-living.1`），蓝黑流光主页壁纸 `blue-silk-720p.mp4` 选中并播放成功：`verify … 640x360 -> true` → `home start choice='blue-silk-720p.mp4' file=true` → `surfaceCreated` → `home playing 1280x720`；`dumpsys SurfaceFlinger` 见 HWC 层 `SurfaceView` 1280×720；`MemAvailable`≈362MB / `Used`≈450MB，`mediaserver` CPU≈3%，桌面无崩溃。注意 `screencap` 截不到视频层（黑），只能靠日志 + HWC 层确认。
