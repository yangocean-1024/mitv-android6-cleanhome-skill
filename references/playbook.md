# 操作手册（Playbook）

约定：`TV=scripts/tv.sh`（同目录脚本，`bash scripts/tv.sh …`）；`ADB=$HOME/Library/Android/cyt/platform-tools/adb`；`IP=192.168.31.5`；`REPO=cleanyourtv-living`。

## 阶段 0：连接与基线（只读）
```bash
$ADB connect $IP:5555 && $ADB devices
bash $TV preflight          # 记下 sdk/model/abi/分辨率/内存
bash $TV backup             # -> private/backups/tv-YYYYmmdd-HHMMSS/
```
向用户确认：电视上「帐号与安全 → ADB 调试 → 允许」+「无线 ADB」已开；IP 变了就 `connect <新IP>`。
注意：重启后无线 ADB 会关，需要用户重新打开。

## 阶段 1：构建兼容版桌面
```bash
git clone https://github.com/mastermindwdx-coder/cleanyourtv-living.git
cd cleanyourtv-living && git apply -p1 <skill>/assets/cleanyourtv-android6.patch
# 按需改 launcher/app/src/main/res/values/config.xml：dock_apps / library_apps / stock_home_redirect / home_long_press_home / reduced_motion
cd launcher
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
JAVA_HOME="$HOME/Library/Android/cyt/jdk-17.0.21.1+2/Contents/Home" ./gradlew --offline assembleDebug -q
ls -la app/build/outputs/apk/debug/app-debug.apk
```
打不开时按 `references/code-changes.md` 逐项核对；崩溃看 `$ADB logcat -d -b crash | tail -30`。
如果目标电视 SDK ≥ 26：不套补丁、不降 minSdk，直接上游构建。

## 阶段 2：安装应用与桌面
```bash
# 大包：先 push 再装，避免无线 adb 卡 offline
$ADB push tencent-tv.apk /sdcard/t.apk && $ADB shell pm install -r /sdcard/t.apk && $ADB shell rm /sdcard/t.apk
# 通用：
bash $TV install-apk private/apk/mango-tv.apk
```
- 国产 TV 版不声明 LEANBACK_LAUNCHER → 必须写进 `config.xml` 两个数组并重编桌面。
- 桌面重装（`pm install -r`）安全，不影响无障碍启用列表。
- 恢复被停用的系统应用（例：小米无线投屏）：`bash $TV restore-sysapp com.xiaomi.mitv.smartshare`，确认 `enabled=0` 后把它加入 `config.xml` 的 `dock_apps` / `library_apps` 并重编安装桌面。

## 阶段 3：启用 Home 接管与开机接管
```bash
bash $TV enable-a11y                         # 追加 com.gathin.tvhome/.HomeKeyService
bash $TV status                              # a11y 行应为 1；setting 行应为 1
$ADB shell am start -n com.gathin.tvhome/.MainActivity
bash $TV logs 20                             # 应看到 service connected / config stockActivities=1 …
```
- 实体遥控器按 Home → `bash $TV logs 8` 应见 `key KEYCODE_HOME dev=5 scan=102` 后 `main resumed=true`。
- 开机接管验证：`$ADB reboot` → 等 1–2 分钟 → 用户确认屏幕是否自动进极简桌面；读日志（重启后无线 ADB 通常已关，先在电视上重开）：
  `bootCatch start` → `bootAttempt #0 home opened` → `bootCatch stop (ours)`。
- 若 `HomeKeyService` 没启动/被系统清理：`bash $TV enable-a11y` 重来；`dumpsys accessibility` 应出现 `Service[label=主页键 …]`。

## 阶段 4：提速
```bash
for k in window_animation_scale transition_animation_scale animator_duration_scale; do
  $ADB shell settings put global $k 0.5
done
# 桌面 reduced_motion=true 写进 config.xml 后重编安装
```
可选：卸载不用的视频应用（先征得同意）：
```bash
$ADB uninstall com.cibn.tv        # 优酷
$ADB uninstall com.gitvdemo.video # 爱奇艺
```
安装包统一归档在 `private/apk/`（tencent-tv / youku-tv / iqiyi-tv / mango-tv / cctv-tv / smartshare-tv），便于回装。

## 阶段 4.5：动态壁纸（可选）
```bash
# 1) 一次：给桌面存储权限（否则壁纸候选列表是空的，只有「关闭/导入本地视频」）
bash $TV grant-storage
# 2) 推 720p 无缝循环 MP4（经 run-as 写进桌面自己的目录并校验 md5）
bash $TV wallpaper assets/sample-blue-silk-720p.mp4   # 绿黑基调可换 sample-green-silk-720p.mp4
# 3) 在电视上：简洁桌面设置 → 动态壁纸 → 主页壁纸（也可设「待机时钟壁纸」）→ 选文件名
# 4) 验收
adb logcat -d | grep TvHome.Video      # 期望见 home playing 1280x720
bash $TV status                        # wallpref / videolog 两行直接给出结果
```
- 必须先用带 `VideoWallpaper` 补丁的桌面 APK（补丁已把 4K 校验放宽到 640×360～4K 横屏），否则会出现「请选择至少 3840×2160 的横屏视频」。
- 视频要求：横屏 H.264 MP4、≥1280×720、≤3MB、10–15s 无缝循环，避免 4K/高码率/长视频拖垮 1GB 内存。
- 播放时静音循环，主页叠加 12% 暗幕、时钟屏 30%；日志 `logcat -d | grep TvHome.Video` 应出现 `home playing 1280x720`；用 `dumpsys meminfo` 与 `top` 检查内存/CPU（实测 `MemAvailable`≈360–400MB，`mediaserver`≈3%，桌面前台正常）。
- **验收别只看截图**：视频走 HWC 硬件叠加层，`screencap` 截出来是黑的；看 `dumpsys SurfaceFlinger | grep -E 'HWC|SurfaceView'` 里有 `HWC … SurfaceView … 1280x720` 才算真正在渲染。
- 选完壁纸回到主页若没立刻播放：`am start -n com.gathin.tvhome/.MainActivity` 再触发一次 resume，或重启电视；本 TV 从设置返回会 `recreate()`，偶发 resume 抖动。
- 电视上没有文档选择器（`DocumentsUI` 缺失），「导入本地视频」点了没反应属正常，只能靠 adb 推文件后在列表里选。

## 阶段 5：测速验收
```bash
bash $TV speedtest
```
记录：桌面 Displayed（冷启动 ≤1s）、各应用冷/热 Displayed、MemAvailable、top。
比数据更快的办法：对照 `references/device-notes.md` 的基线表。
测前检查：`ps | grep dex2oat` 为空、前台是桌面、没有应用正在升级。

## 阶段 6：收尾与告知用户
- 可关闭：开发者选项、ADB 调试、无线 ADB。
- 不可关：设置 → 无障碍 →「主页键」；不可卸载「主屏幕」（`com.gathin.tvhome`）。
- 「安装未知来源的应用」留「允许」即可，方便以后 U 盘装应用。
- 告知：不 root 无法彻底去掉开机时的小米桌面首屏，但会自动闪过；Home 键即时接管；设备重启后如需远程协助要重开 ADB。

## 故障速查
| 现象 | 首查 | 处理 |
|---|---|---|
| 按 Home 不跳回/开机不接管 | `bash $TV status`（a11y 是否 1） | `bash $TV enable-a11y`；不要 force-stop 桌面 |
| 开机停在小米桌面 | `cleanhome.log` 有无 `service connected`/`bootCatch` | 服务未绑定→`enable-a11y`；绑定晚→重启再试；仍失败看是否被系统清理/权限 |
| 打开应用转圈/ANR | `ps | grep dex2oat`、`top`、`logcat -d -b crash` | 等 dex2oat 结束（~1min）；反复 ANR 的旧/重应用考虑换版本或卸载 |
| 应用升级后变慢/跳出 | `dumpsys package <pkg> | grep version` | 用 `bash $TV downgrade private/apk/<old>.apk` 回退（保留数据）；提醒勿点升级 |
| 后台占用高 | `clean-apps`；`dumpsys jobscheduler | grep -i <pkg>` | 腾讯保活清不掉属正常；其余 3 个可用 `clean-apps` 清理 |
| 桌面滑动卡 | `dumpsys gfxinfo com.gathin.tvhome`、动画缩放、reduced_motion | 确认 0.5 缩放 + `reduced_motion=true`；清后台 |
| 无线 ADB 连不上 | 电视是否重启/休眠 | 电视上重开无线 ADB；必要时 `adb kill-server` 重连 |
| 系统应用（投屏/设置）不见了 | `dumpsys package <pkg> | grep enabled=` | `enabled=2/3` → `bash $TV restore-sysapp <pkg>` 用原包重装；确需有它进 Dock 就加进 `dock_apps` 重编桌面 |
| 加进 `dock_apps` 但 Dock 没出现 | 装的是不是重编后的 APK、包名是否拼对 | 重编并 `install-apk`；`pm list packages | grep <pkg>` 确认存在 |
| 动态壁纸提示分辨率不符/播放失败 | `logcat -d \| grep 'TvHome.Video'`（`verify … -> true/false`、`home playing`） | 套用 v1.0.2 补丁重编安装；本机 retriever 报半数尺寸，`640x360` 才算合格；改用 720p H.264 短视频 |
| 壁纸候选列表只有「关闭/导入本地视频」 | `dumpsys package com.gathin.tvhome \| grep EXTERNAL_STORAGE`；日志 `pick … files=-1` | 没授权 → `bash $TV grant-storage`（必要时重启电视）；文件被推到了却仍为空→确认目录是 `/sdcard/Android/data/com.gathin.tvhome/files/dynamic-wallpapers/` |
| 选了壁纸但桌面还是黑底，日志无 `home playing` | `cleanhome.log` 是否 `resumed=true` 后又立刻 `resumed=false` | 设置返回触发的 recreate 抖动 → `am start -n com.gathin.tvhome/.MainActivity` 再触发一次 resume，或重启电视 |
| `screencap` 里壁纸是黑的但日志说在播 | 视频走 HWC 叠加层，截图天然截不到 | 看 `dumpsys SurfaceFlinger \| grep -E 'HWC\|SurfaceView'` 是否有 1280×720 的 SurfaceView；以电视实际画面为准 |
| `pm install` 卡住不返回 | 电视是否弹了「安装确认」系统弹窗 | `uiautomator dump` 找 `android:id/button1` 的 bounds 后 `input tap` 点确定 |
| 推送 APK 后安装报 `INSTALL_PARSE_FAILED_NO_CERTIFICATES` | `md5sum /sdcard/_cyt_update.apk` 与本地比 | 先 `rm -f` 再重推并核对 md5（本机覆盖已有文件偶发不生效） |

## 回退
- 关闭 Home 接管：设置 → 无障碍 → 关闭「主页键」；或 `settings put secure enabled_accessibility_services <基准备份里的原值>`（`private/backups/.../a11y-services.txt`）。
- 删桌面：`$ADB uninstall com.gathin.tvhome`（原桌面一直在，不受影响）。
- 恢复默认 Home 选择：无需操作（系统 Home 一直是 `com.mitv.tvhome`）。
- 恢复动画：`settings put global window_animation_scale 1`（其余同理）。
