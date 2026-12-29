---
name: mitv-android6-cleanhome
version: 1.0.2
display_name: 小米电视 Android 6 极简桌面改造
description: 把小米电视（Android 6 / SDK 23，如 MiTV4-ANSM0）改造成 cleanyourtv 极简玻璃桌面并长期维护。覆盖：环境检查与备份、把 minSdk 26 的项目降级到 Android 6 编译、无 root 下用无障碍服务接管 Home 键与开机自动进桌面、预置国产视频应用到 Dock、恢复被停用的系统「无线投屏」并加入 Dock、720p 轻量 MP4 动态壁纸适配、降动效/动画提速与测速、清理后台进程、应用降级回退。当用户说「给这台/别的电视装极简桌面」「cleanyourtv 适配」「小米电视 Android 6 改造」「开机自动进极简界面」「Home 键回桌面」「电视动态壁纸」「电视测速/卡顿排查」「恢复小米投屏」时使用。
agent_created: true
---

# 小米电视 Android 6 极简桌面改造（cleanyourtv 兼容分支）

把基于 `cleanyourtv-living` 的极简玻璃桌面装到 Android 6（SDK 23）的小米电视上，并在**不 root、不禁用原桌面**的前提下做到：开机自动进极简桌面、Home 键 0.2 秒返回且不闪原桌面、Dock 预置国产视频应用、可测速、可回退。

整套方法已在一台 **MiTV4-ANSM0（Android 6.0.1 / SDK 23 / 1GB RAM / 1280×720）** 上验证通过。给出的补丁与脚本是那次改造的最终状态，换电视时按第 0～2 步核对差异后再套用。

## 使用前必读（红线）

1. **绝不 `am force-stop com.gathin.tvhome`**。Android 6 会因此把它的无障碍服务从 `enabled_accessibility_services` 移除，Home 接管和开机接管全部失效；恢复要重写该设置（`scripts/tv.sh enable-a11y`）。测冷启动用 `scripts/tv.sh speedtest`，别强停桌面。
2. **不要试图 root / 禁用原桌面来完成默认 Home**：`pm disable-user`、`pm hide`、`set-home-activity`、`clearPackagePreferredActivities` 在未 root 的小米电视上全部被拒（签名权限）。唯一可行路径是「无障碍服务 `HomeKeyService` + 保留原桌面」。
3. **adb 注入的按键（`input keyevent`）不经过无障碍按键过滤**，验证 Home 键即时接管必须让用户用**实体遥控器**按一次，再读日志。
4. **国产 TV 版 APK（腾讯/优酷/爱奇艺/芒果/央视频）不声明 `LEANBACK_LAUNCHER`**，不会自动进桌面应用库；必须写进 `res/values/config.xml` 的 `dock_apps` 和 `library_apps`。
5. **无线 ADB 在电视重启后自动关闭**，每次重启后要请用户在电视上重开；大包用 `adb push /sdcard/...` + `pm install -r`，不要直接 `adb install`。
6. 系统后台 `dex2oat`（开机预编译或新装/升级应用后触发）能占 30–60% CPU 并堵住磁盘，期间一切测速都不准，先 `ps | grep dex2oat` 等它结束。
7. **系统应用被停用（`dumpsys package` 里 `enabled=2/3`）时，`pm enable` / `pm disable` 会被 uid 1000 权限拒绝**；用原包同版本重装即可把 enabled 还原为 0：`adb pull /data/app/<pkg>-1/base.apk` 后 `pm install -r`（小米原生「无线投屏」`com.xiaomi.mitv.smartshare` 就是这样恢复的，随后写进 `dock_apps` 才会显示在极简桌面）。
8. **上游动态壁纸写死要求 4K MP4**（`VideoWallpaper.is4k`）；1GB 内存的 Android 6 电视不宜播 4K，本补丁已放宽到横屏 MP4（下界 640×360、上界 4096×2304）。附 720p 无缝循环样例 `assets/sample-blue-silk-720p.mp4`（蓝黑）/ `sample-green-silk-720p.mp4`（绿黑）。**MiTV4-ANSM0 的 `MediaMetadataRetriever` 会报一半尺寸**（1280×720 读回 640×360，而 `MediaPlayer` 实际以 1280×720 硬解播放），所以下半区门槛是 640×360，别用它判断 720p。
9. **Android 6 上应用要能列出自己 `Android/data/<pkg>` 里的文件，必须有存储运行时权限**：没有 `READ/WRITE_EXTERNAL_STORAGE` 时 `listFiles()` 返回空，能「推」文件进去却看不到，「动态壁纸」候选列表里只有「关闭 / 导入本地视频」。补丁已在 Manifest 声明这两项权限；安装后 `scripts/tv.sh grant-storage`（`pm grant`），必要时重启电视让进程拿到新的用户组。另外这台电视**没有文档选择器**（点「导入本地视频」不会有文件界面），唯一可行流程是 adb 推文件 + 在列表里选。

## 工作流

### 第 0 步：检查设备与准备（只读）
- 读 `references/device-notes.md` 的「设备基线」核对机型和限制。
- 让用户打开「帐号与安全 → ADB 调试 → 允许」和「无线 ADB」，记下 IP。
- 执行 `scripts/tv.sh connect <ip>`、`scripts/tv.sh preflight`，确认 `ro.build.version.sdk`。
- 执行 `scripts/tv.sh backup` 保存原桌面包名、无障碍原值、已装应用与动画缩放，输出到 `private/backups/`。
- 若 SDK ≥ 26，本 skill 的降级补丁**不需要**，直接用上游项目即可；本 skill 只针对 SDK ≤ 25。

### 第 1 步：取代码并套用 Android 6 兼容补丁
- `git clone https://github.com/mastermindwdx-coder/cleanyourtv-living.git`，切到 `launcher/`。
- `git apply assets/cleanyourtv-android6.patch`（补丁基于 2026-12 的上游 HEAD；有冲突就按 `references/code-changes.md` 逐项手工改）。
- 关键改动概览（细节与完整清单见 `references/code-changes.md`）：
  - `build.gradle`：`minSdk 23`、开启 `coreLibraryDesugaring`（`desugar_jdk_libs:2.1.4`）。
  - 所有 API 24/26 调用加 `Build.VERSION.SDK_INT` 守卫（`forceHasOverlappingRendering`、`registerDefaultNetworkCallback`/`unregisterNetworkCallback`、`getLocales()`、`isUserUnlocked()`、`createDeviceProtectedStorageContext()`、`disableSelf()`、`getChangedPackages`、`res.getFont`、`TvInputInfo.isHidden/loadCustomLabel`）。
  - `HomeKeyService`：`stock_home_redirect=com.mitv.tvhome` 时补「开机 3 分钟窗口内按时间表反复把极简桌面拉到前台」；`home_long_press_home` 改为 **ACTION_DOWN 按下即 `openHome()`**；加按键/生命周期日志到 `files/cleanhome.log`。
  - `CleanHomeController`：开机接管与日志（`CleanHomeController.note()` 写 logcat + `files/cleanhome.log`，adb 可 `run-as` 读）。
  - `config.xml`：`stock_home_redirect`、`home_long_press_home=true`、`reduced_motion=true`、`dock_apps`/`library_apps`。
  - `AndroidManifest.xml`：给主 Activity 加普通 `LAUNCHER` intent-filter，让小米「我的应用」能看到「主屏幕」；声明 `READ/WRITE_EXTERNAL_STORAGE`（Android 6 列出自身动态壁纸目录需要，装好后 `scripts/tv.sh grant-storage`）。
  - `VideoWallpaper.java` / `VideoWallpaperActivity.java` / `values*/clean_strings.xml`：动态壁纸校验从 4K 放宽到 640×360～4K 横屏 MP4（`is4k`→`validVideo`，`verified4k`→`verifiedVideo`）；`directory()` 找不到外部目录时回退 `/sdcard/Android/data/<pkg>/files` 并自动 `mkdirs`；`pick()` / `verifiedVideo()` / `start()` / `surfaceCreated` 写 `TvHome.Video` 日志，便于无人值守验收。
- 环境变量：`JAVA_HOME=$HOME/Library/Android/cyt/jdk-17.0.21.1+2/Contents/Home`，`./gradlew --offline assembleDebug`，产物在 `launcher/app/build/outputs/apk/debug/app-debug.apk`（约 3.5MB）。

### 第 2 步：装机与无障碍接管
- 安装：`scripts/tv.sh install-apk <apk>`（自动 push + `pm install -r`；升级桌面是安全的，不会移除无障碍启用项）。两个本机坑：① 新 APK 的权限集合变化时，这台电视会弹系统「安装确认（您正在从其它设备安装应用…）」，`pm install` 会一直等到有人点「确定」——用 `uiautomator dump` 找 `android:id/button1` 的 bounds 后 `input tap` 即可；② 向 `/sdcard` 覆盖已有文件偶发「显示 pushed 但内容还是旧的」，所以先 `rm -f` 再 push，并 `md5sum` 对照，不一致就重推（否则会得到 `INSTALL_PARSE_FAILED_NO_CERTIFICATES`）。
- 装视频应用：`scripts/tv.sh install-apk <apk>` 通用；把包名写入 `config.xml` 的 `dock_apps`、`library_apps` 后**重新编译安装桌面**（改配置必须重编，`run-as` 写 `files/library_apps.txt` 在 Android 6 受限）。
- 恢复被停用的系统应用（如无线投屏）：`scripts/tv.sh restore-sysapp <pkg>`（pull 原包 → `pm install -r` → enabled 归 0），再把它加入 `dock_apps`/`library_apps` 重编桌面；最终 Dock 示例为 腾讯 / 芒果 / 央视频 / 无线投屏。
- 启用 Home 接管：`scripts/tv.sh enable-a11y`（把 `com.gathin.tvhome/.HomeKeyService` 追加进 `enabled_accessibility_services` 并确保 `accessibility_enabled=1`），然后 `scripts/tv.sh status` 确认 `dumpsys accessibility` 出现 `Service[label=主页键 ...]`。
- 验证：
  - 开机冷启动：重启后不碰遥控器，等系统起来后应自动进极简桌面；日志 `run-as com.gathin.tvhome cat files/cleanhome.log` 应出现 `bootAttempt #0 home opened` → `bootCatch stop (ours)`。**不要为了测冷启去 force-stop 桌面。**
  - Home 键：请用户用实体遥控器按 Home，日志出现 `key KEYCODE_HOME dev=… scan=102` 且约 200ms 后 `main resumed=true`，即按下即接管成功（本例 208ms，改前约 5 秒且闪原桌面）。
  - 若用户按 Home 仍先闪原桌面约 5 秒再跳回，说明走的是旧「窗口事件」路径，检查 `home_long_press_home` 是否 true、`keyFilter` 是否生效、以及服务是否真的绑定。
  - 覆盖安装新版桌面（`pm install -r`）后，`enabled_accessibility_services` 保持不变；服务会重新绑定，`cleanhome.log` 出现新的 `service connected` 与 `config stockActivities=1 … keyFilter=true longPress=true` 即恢复接管。

### 第 3 步：提速配置
- 系统动画：`adb shell settings put global window_animation_scale 0.5`、`transition_animation_scale 0.5`、`animator_duration_scale 0.5`（属性动画原本常是 1.0）。
- 桌面 `reduced_motion=true`（5 帧内收敛、动画 ≤90ms、无入场、滚动直达、焦点不再建硬件层），玻璃观感不变；如用户要保留完整动效再改回 `false`。
- **动态壁纸（可选）**：桌面内置本地 MP4 壁纸（静音循环、离开页面即停、独立 SurfaceView，不占 UI 纹理）。
  1. 首次：`scripts/tv.sh grant-storage`（让桌面能列出自己目录里的壁纸文件，否则候选列表是空的）。
  2. 推素材：`scripts/tv.sh wallpaper <mp4>`（经 `run-as` 写进 `/sdcard/Android/data/com.gathin.tvhome/files/dynamic-wallpapers/` 并核对 md5）。
  3. 电视上：`简洁桌面设置 → 动态壁纸 → 主页壁纸`（或「待机时钟壁纸」）→ 选文件名（主页叠 12% 暗幕、时钟 30%）。
  4. 验收：`logcat -d | grep TvHome.Video` 应依次出现 `pick home dir=… files=1` → `verify blue-silk-720p.mp4 640x360 rot=0 -> true` → `home start choice='…' file=true` → `surfaceCreated` → **`home playing 1280x720`**；`shared_prefs/video_wallpaper.xml` 里 `home=文件名`。**`screencap` 截不到视频层**（HWC 硬件叠加，截图里是黑的），要看 `dumpsys SurfaceFlinger` 里的 `HWC … SurfaceView 1280x720` 与上面的日志；`MemAvailable` 约 360–400MB、`top` 里 `mediaserver` 3% 左右即正常。若选完回到主页没播，`am start -n com.gathin.tvhome/.MainActivity` 重新拉起，或重启电视一次（本 TV 设置变更会触发 `recreate()`，偶发 resume 抖动）。
  5. 素材建议：720p、≤3MB、10–15s 无缝循环，如 `assets/sample-blue-silk-720p.mp4`（蓝黑）或 `sample-green-silk-720p.mp4`（绿黑），也可用 `scripts/gen-flow-wallpaper.swift <blue|green> <out.mp4>` 自生成；不要用 4K 或高码率长视频。AI 生成的人物动画也可用：用 `AVAssetReader` + 交叉淡入（约 0.5s）转成无缝循环 MP4。
- 应用精简：1GB 内存的电视只留 3 个常用视频应用（本例最终保留：腾讯 `com.ktcp.svideo`、芒果 `com.starcor.mango`、央视频 `com.newtv.cboxtv`；另加系统「无线投屏」`com.xiaomi.mitv.smartshare` 共 4 个 Dock 图标）；不用的卸载（`pm uninstall`，安装包留在 `private/apk/` 可回装），**用户明确同意再删**。

### 第 4 步：测速验收
执行 `scripts/tv.sh speedtest`（或读 `references/device-notes.md` 的「基线数据」对照）：
- 桌面冷启动 `Displayed com.gathin.tvhome`（目标 ≤1s）；
- 三个应用冷/热启动 `Displayed <pkg>`（腾讯约 1.3–1.4s、央视频约 1.5–1.8s、芒果旧版约 2s、新版首启后约 0.3s 热启）；
- 焦点移动 `dumpsys gfxinfo com.gathin.tvhome`；
- `MemAvailable`（空闲 420–520MB）与 `top` 空闲 CPU（0–1%）。
- 测速前确认 `ps | grep dex2oat` 为空、没有视频应用在前台抢 CPU。

### 第 5 步：日常维护与故障处理
按 `references/playbook.md` 的「故障速查」处理：应用卡死（先查 dex2oat/ANR）、应用自升级后变卡或跳出（`scripts/tv.sh downgrade <apk>`，`pm install -r -d` 可保留数据）、后台常驻进程（`scripts/tv.sh clean-apps`，腾讯保活进程清不掉属正常）、桌面卡（清后台、确认 `reduced_motion` 与动画缩放没被改回）。
收尾提醒用户：可以关掉 ADB 调试与无线 ADB，但 **无障碍「主页键」必须保持开启**，且不要卸载「主屏幕」。

## 资源
- `references/playbook.md`：完整命令清单、从零到交付的分阶段操作、故障速查、回退步骤。
- `references/code-changes.md`：15 个改动文件的逐项说明与易错点。
- `references/device-notes.md`：MiTV4-ANSM0 设备基线、Android 6 限制、实测数据、应用包名与版本。
- `assets/cleanyourtv-android6.patch`：对上游 `cleanyourtv-living` 的完整 diff（15 个文件）。
- `assets/sample-blue-silk-720p.mp4` / `sample-green-silk-720p.mp4`：自生成的 720p 12s 无缝循环流光动态壁纸样例（蓝黑/绿黑，各约 2.3MB，可直接 `scripts/tv.sh wallpaper` 使用）。
- `scripts/gen-flow-wallpaper.swift`：AVFoundation 生成脚本（`blue` / `green` 两套配色）。
- `scripts/tv.sh`：连接/预检/备份/安装/恢复系统应用/动态壁纸/启用无障碍/清后台/测速/降级/状态 一条命令搞定（恢复系统应用：`restore-sysapp <pkg>`；动态壁纸：`wallpaper <mp4>`）。
