# mitv-android6-cleanhome — 小米电视 Android 6 极简桌面改造 Skill

把 [cleanyourtv-living](https://github.com/mastermindwdx-coder/cleanyourtv-living) 极简玻璃桌面装到 Android 6（SDK 23）的小米电视（如 MiTV4-ANSM0）上的可复用 Skill。

## 能力
- 把 minSdk 26 的项目降级到 Android 6 编译（minSdk 23 + desugaring + 逐项 API 守卫）
- 不 root、不禁用原桌面的前提下：开机自动进极简桌面、Home 键按下即返回（约 0.2s，不闪原桌面）
- 把国产 TV 版视频应用（无 LEANBACK_LAUNCHER）预置进 Dock / 应用库
- 恢复被停用的系统应用（如小米「无线投屏」`com.xiaomi.mitv.smartshare`）并加入 Dock
- 720p 轻量 MP4 动态壁纸适配（放宽上游 4K 校验）+ 自生成无缝循环样例（蓝黑 / 绿黑）
- 降动效 + 系统动画 0.5 提速，测速脚本，应用回退（`pm install -r -d`）与后台清理
- 记录踩过的坑：force-stop 会移除无障碍、dex2oat 干扰、芒果自升级、腾讯保活、`pm enable` 被拒需用原包重装等

## 安装为 WorkBuddy Skill
```bash
git clone https://github.com/yangocean-1024/mitv-android6-cleanhome-skill.git \
  ~/.workbuddy/skills/mitv-android6-cleanhome
```
之后直接说「给这台小米电视装极简桌面」即可触发。

## 目录
- `SKILL.md` — 入口与红线
- `references/playbook.md` — 分阶段操作手册与故障速查
- `references/code-changes.md` — 15 个改动文件逐项说明
- `references/device-notes.md` — 设备基线、限制、实测数据、应用包名
- `assets/cleanyourtv-android6.patch` — 对上游仓库的补丁（15 个文件）
- `assets/sample-blue-silk-720p.mp4` / `sample-green-silk-720p.mp4` — 蓝黑 / 绿黑基调 720p 无缝循环流光壁纸样例
- `scripts/gen-flow-wallpaper.swift` — 用 AVFoundation 生成任意时长/色调的循环流光 MP4（`swift scripts/gen-flow-wallpaper.swift blue out.mp4`）
- `scripts/tv.sh` — 连接/预检/备份/安装/恢复系统应用/存储授权(`grant-storage`)/动态壁纸(`wallpaper`)/启用无障碍/清后台/测速/降级/状态

## 注意
- 本 Skill 为个人维护的兼容分支经验（非官方支持 Android 6），仅在 MiTV4-ANSM0 上实测通过；换机型先跑 `scripts/tv.sh preflight` 和 `backup`。
- 不提供任何 APK 安装包（版权原因），请自行准备。
