# 代码改动清单（Android 6 兼容分支）

完整 diff 见 `assets/cleanyourtv-android6.patch`（基于 2026-12-29 上游 `main`，15 个文件、约 +305/-51 行）。
应用方式：在仓库根目录 `git apply -p1 <skill>/assets/cleanyourtv-android6.patch`；上游有更新时按本文件逐条手工合并。

## 1. `launcher/app/build.gradle`
- `minSdk 26` → `minSdk 23`。
- `compileOptions` 加 `coreLibraryDesugaringEnabled true`；`dependencies` 加 `coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'`（离线缓存需已有该 jar，否则改用 2.0.4 或联网构建）。
- 产物由约 2.0MB 变为约 3.5MB。

## 2. `AndroidManifest.xml`
- `MainActivity` 增加普通 `MAIN/LAUNCHER/DEFAULT` intent-filter（保留 `HOME` 与 `LEANBACK_LAUNCHER`），让小米「我的应用」能列出「主屏幕」，可作为手动兜底入口。

## 3. `res/values/config.xml`
- `dock_apps` = 实际安装并要展示的包名（例：`com.ktcp.svideo`、`com.starcor.mango`、`com.newtv.cboxtv`、`com.xiaomi.mitv.smartshare`）；`library_apps` 同值。系统「无线投屏」被停用时先用 `scripts/tv.sh restore-sysapp` 恢复，再加入数组才会在 Dock 出现。
- `stock_home_redirect` = `com.mitv.tvhome`（引导 `HomeKeyService` 识别原桌面并在其出现时把极简桌面拉回）。
- `home_long_press_home` = `true`（Home 键由 `HomeKeyService` 直接拦截）。
- `reduced_motion` = `true`（降动效，弱机提速；观感保持玻璃样式不变）。

## 4. `HomeKeyService.java`
- 新增开机接管：`BOOT_CATCH_WINDOW_MS = 3 分钟`，`BOOT_ATTEMPTS_MS = {500,1000,1700,2600,3800,5500,8000,11000,15000,20000,27000,36000,50000,70000,95000,125000}`。
  - `serviceConnected → loadConfig()` 末尾：有 stockHome 且 `elapsedRealtime < 窗口` 时 `startBootCatch()`。
  - `bootAttempt` 每次执行 `openHome()` 并写日志 `bootAttempt #n home opened`；用户在遥控器上按任意键（非 power/wake、非虚拟键盘）→ `stopBootCatch("key …")`；窗口事件显示已到新桌面 → `stopBootCatch("ours")`；到别的非原桌面包 → `stopBootCatch("other …")`；用尽 → `exhausted`。
- `onKeyEvent`：
  - 记录真实遥控器键（非虚拟键盘、非方向/确定键）到 `cleanhome.log`：`key KEYCODE_… dev=… scan=…`。
  - 开机接管期间有真实按键则停止接管（不抢用户操作）。
  - `home_long_press_home`：`ACTION_UP` 才 `openHome()` 改为 **`ACTION_DOWN && repeatCount==0` 立即 `openHome()`**（这是 Home 从 ~5s 降到 ~0.2s 的关键）。
- `onServiceConnected` 中 `users.isUserUnlocked()` 加 `users == null || SDK_INT < N ||` 守卫（两处）。
- `onDestroy` 清理 `bootCatch` 回调。
- `onAccessibilityEvent` 最前：`bootCatch` 时根据窗口包名停止接管。
- `loadConfig` 后写配置日志 `config stockActivities=… stock=… keyFilter=… longPress=…`。

## 5. `CleanHomeController.java`（CleanHome 模式备用，本次电视未启用该模式，但已一并兼容）
- 新增 `note(Context, String)`：写 logcat + `files/cleanhome.log`（带时间与 `up=` 秒数，超 128KB 轮转删除）。
- 加 `unlocked()` 的 `SDK_INT < N` 短路；`main resumed=… (no controller)` 等日志。
- 增加开机接管（`1.2s → 100s` 重试表）及 `bootCatch` 相关日志与 `filter()` 条件。
- 未启用 CleanHome 模式时（`SharedPreferences clean_home` 无 `enabled`）这些逻辑全不生效，只用 `HomeKeyService` 的 `stock_home_redirect` 路径。

## 6. 兼容性守卫（API 24/26 调用）
- `MainActivity.java`
  - `View.forceHasOverlappingRendering(false)`（ambient / hero / heroArt 三处）→ `SDK_INT >= N` 才调用。
  - `registerDefaultNetworkCallback` → 仅 N+ 注册；`unregisterNetworkCallback` → N+ 才注销 `networkCallback`，两个注销都包 `try/catch (IllegalArgumentException)`（否则退出时崩溃）。
  - `getLocales().get(0)` → `primaryLocale()` helper（N+ 用 `getLocales()`，否则 `getConfiguration().locale`）。
  - `getChangedPackages` / `currentPackageSequence` → `SDK_INT < O` 直接返回（API 26 专属，回退为视为有变化 / 原值）。
  - `TvInputInfo.isHidden(this)` → `inputHidden(info)` helper：`SDK_INT >= N && info.isHidden(this)`（**注意：别写成 `inputHidden(info)` 递归调用**，上游补丁初版曾犯此错，现已修正；SDK 23 永远短路为 false）。
  - `TvInputInfo.loadCustomLabel(this)` → `inputCustomLabel(info)`：N+ 才调用，否则 `null`（调用方用 `InputNames.tidy(null)` 安全）。
- `UiFont.java`：`res.getFont(...)`（API 26）→ `SDK_INT >= O ? res.getFont(...) : Typeface.DEFAULT`。
- `CleanHomeMode.java`：`createDeviceProtectedStorageContext()` → N+ 才用，否则用 `c`。
- `GuardKeep.java`：`isUserUnlocked()` → N+ 才调用；`disableSelf()`（API 24）→ N+ 才调用，否则 `stopSelf()`。
- `GuardRevival.java`：`isUserUnlocked()` → N+ 才调用（两处）。
- `CleanBootReceiver.java`：加日志与 AlarmManager 三段延迟（2.5s/5.5s/9s）拉起桌面。**在 Android 6 上因包 `stopped=true` 收不到 `BOOT_COMPLETED`，实际不生效**，保留仅为兼容与新系统兜底。

## 7. 动态壁纸分辨率适配（720p 弱机）
- `VideoWallpaper.java`：
  - `is4k(width,height,rotation)` → `validVideo(...)`，门槛从 `>=3840×2160` 改为 `width>=640 && height>=360 && width<=4096 && height<=2304 && width>=height && rotation%180==0`（下限 640×360 是因为 MiTV4-ANSM0 的 `MediaMetadataRetriever` 把 1280×720 报成 640×360；`MediaPlayer` 实际仍按 1280×720 解码）。`verified4k(File)` → `verifiedVideo(File)`，`onPreparedListener` 也改调 `validVideo`。
  - `directory(c)`：`getExternalFilesDir(null)` 为 null 时回退 `/sdcard/Android/data/<pkg>/files`，并 `mkdirs()`。
  - 日志（tag `TvHome.Video`）：`verify <name> WxH rot=… -> bool`（含异常栈）、`<slot> start choice='…' file=bool`、`<slot> surfaceCreated active=… failed=…`、`<slot> playing WxH`、`<slot> released`。
- `VideoWallpaperActivity.java`：`verifyAndUse()` 改调 `verifiedVideo()`；`pick()` 增加 `pick <slot> dir=… files=N` 日志。
- `AndroidManifest.xml`：声明 `READ_EXTERNAL_STORAGE` / `WRITE_EXTERNAL_STORAGE`。Android 6 的媒体挂载对无此权限的应用按 other 权限计算，`Android/data/<pkg>` 目录是 `771 root:sdcard_rw`，不授权时 `listFiles()` 直接返回 null → 候选列表只剩「关闭 / 导入本地视频」。安装后 `pm grant`（`scripts/tv.sh grant-storage`）。
- `values-zh-rCN/clean_strings.xml` / `values/clean_strings.xml`：标题「4K 动态壁纸」→「动态壁纸 / Video wallpapers」，导入「导入本地视频 / Import local video」，提示改为横屏 720p～4K。
- 原因：Android 6 / 1GB RAM / 720p 输出的电视硬解 4K 不可靠，且 4K 素材体积大；720p 轻量循环（样例 2.3MB / 12s）只占一个 SurfaceView + MediaPlayer，静音、无唤醒锁，离开桌面自动释放。
- 验收注意：视频走 HWC 硬件叠加层，`screencap` 截不到（黑）；用 `home playing 1280x720` 日志 + `dumpsys SurfaceFlinger` 的 HWC `SurfaceView` 层判断。

## 构建
```bash
cd cleanyourtv-living/launcher
JAVA_HOME="$HOME/Library/Android/cyt/jdk-17.0.21.1+2/Contents/Home" ./gradlew --offline assembleDebug -q
# 产物 launcher/app/build/outputs/apk/debug/app-debug.apk
```
Gradle 离线构建需要 `local.properties` 指向 SDK（`sdk.dir=$HOME/Library/Android/sdk`）。
常见坑：改 `config.xml` 后必须重编 APK 再装；改 Java 后若报 `NoSuchMethodError` 先检查是否有漏守卫的 API 24+ 调用（logcat crash buffer 看栈）。
