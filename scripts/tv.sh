#!/bin/bash
# Helper for the mitv-android6-cleanhome skill.
# Usage: scripts/tv.sh <command> [args]
#   connect [ip]          connect wireless ADB (default 192.168.31.5:5555)
#   preflight             print device model / sdk / abi / screen
#   backup                save baseline (device, a11y list, packages, home, anim) to ./private/backups/
#   status                focus, a11y bound?, mem, launcher/service state
#   install-apk <apk>     push to /sdcard and pm install -r (large APKs safe)
#   downgrade <apk>       push and pm install -r -d (keeps data)
#   restore-sysapp <pkg>  pull /data/app/<pkg>-*/base.apk and pm install -r it (re-enables disabled system app, e.g. com.xiaomi.mitv.smartshare)
#   grant-storage         pm grant READ/WRITE_EXTERNAL_STORAGE to the launcher (Android 6 needs it to list its own
#                         dynamic-wallpapers dir; without it the picker shows no files)
#   wallpaper <mp4>       push a landscape MP4 (>=720p) into the launcher's dynamic-wallpapers dir via run-as, vary md5
#   enable-a11y           add com.gathin.tvhome/.HomeKeyService to enabled list (idempotent)
#   clean-apps            force-stop the three kept video apps (never the launcher!)
#   speedtest             print launch/warm timings + memory + top
#   logs [n]              tail cleanhome.log (default 20 lines)
#   home                  bring the minimal launcher to the front (no force-stop)
set -u

ADB="${ADB:-$HOME/Library/Android/cyt/platform-tools/adb}"
[ -x "$ADB" ] || ADB="$(command -v adb || true)"
[ -n "$ADB" ] || { echo "adb not found; set ADB=/path/to/adb"; exit 1; }

IP="${TV_IP:-192.168.31.5}"
PKG_HOME="com.gathin.tvhome"
PKG_MANGO="com.starcor.mango"
PKG_TENCENT="com.ktcp.svideo"
PKG_CCTV="com.newtv.cboxtv"
PKG_CAST="com.xiaomi.mitv.smartshare"
A11Y_COMP="$PKG_HOME/.HomeKeyService"

sh_adb() { "$ADB" "$@"; }
need_device() {
  if ! sh_adb get-state >/dev/null 2>&1; then
    echo "no device; run: $0 connect $IP (and turn on ADB + wireless ADB on the TV)"; exit 1
  fi
}
disp() { # disp <pkg> -> last 'Displayed <pkg>' line from logcat
  sh_adb logcat -d 2>/dev/null | grep "Displayed $1" | tail -1 | sed 's/.*Displayed/Displayed/'
}
launch_measure() { # launch_measure <pkg> <component>
  sh_adb logcat -c
  sh_adb shell am start -n "$2" >/dev/null 2>&1
  sleep 6
  disp "$1"
}

case "${1:-}" in
  connect)
    IP="${2:-$IP}"
    "$ADB" connect "$IP:5555"; "$ADB" devices
    ;;
  preflight)
    need_device
    echo "sdk=$("$ADB" shell getprop ro.build.version.sdk | tr -d '\r') release=$("$ADB" shell getprop ro.build.version.release | tr -d '\r')"
    echo "model=$("$ADB" shell getprop ro.product.model | tr -d '\r') device=$("$ADB" shell getprop ro.product.device | tr -d '\r')"
    echo "abi=$("$ADB" shell getprop ro.product.cpu.abi | tr -d '\r') build=$("$ADB" shell getprop ro.build.display.id | tr -d '\r')"
    "$ADB" shell wm size 2>/dev/null | tr -d '\r'
    "$ADB" shell wm density 2>/dev/null | tr -d '\r'
    echo "memtotal=$("$ADB" shell cat /proc/meminfo | grep MemTotal | tr -d '\r')"
    ;;
  backup)
    need_device
    D="$(pwd)/private/backups/tv-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"
    "$ADB" shell getprop > "$D/getprop.txt"
    "$ADB" shell settings get secure enabled_accessibility_services > "$D/a11y-services.txt"
    "$ADB" shell settings get secure accessibility_enabled > "$D/a11y-enabled.txt"
    "$ADB" shell pm list packages -3 > "$D/packages-thirdparty.txt"
    "$ADB" shell pm list packages > "$D/packages-all.txt"
    "$ADB" shell dumpsys package com.mitv.tvhome 2>/dev/null | grep -E "versionName|versionCode" > "$D/stock-home.txt"
    for k in window_animation_scale transition_animation_scale animator_duration_scale; do
      echo "$k=$("$ADB" shell settings get global $k | tr -d '\r')"
    done > "$D/anim-scales.txt"
    "$ADB" shell cat /proc/meminfo | grep -E "MemTotal|MemAvailable" > "$D/meminfo.txt"
    "$ADB" shell dumpsys activity activities 2>/dev/null | grep mFocusedActivity | head -1 > "$D/focus.txt"
    echo "backup -> $D"
    ls "$D"
    ;;
  status)
    need_device
    echo "focus : $("$ADB" shell dumpsys activity activities 2>/dev/null | grep mFocusedActivity | head -1 | sed 's/.*u0 //;s/ .*//')"
    echo "a11y  : $("$ADB" shell dumpsys accessibility 2>/dev/null | grep -c 'label=主页键') (1=enabled)"
    echo "setting: $("$ADB" shell settings get secure enabled_accessibility_services | tr -d '\r' | tr ':' '\n' | grep -c 'gathin.tvhome')"
    echo "mem   : $("$ADB" shell cat /proc/meminfo | grep MemAvailable | tr -d '\r')"
    echo "dex2oat: $("$ADB" shell ps 2>/dev/null | grep -c dex2oat)"
    for p in $PKG_HOME $PKG_TENCENT $PKG_MANGO $PKG_CCTV $PKG_CAST; do
      echo "$p: $("$ADB" shell dumpsys package $p 2>/dev/null | grep versionName | head -1 | tr -d ' ') $("$ADB" shell dumpsys package $p 2>/dev/null | grep -m1 'enabled=' | sed 's/.*\(enabled=[0-9]*\).*/\1/' | tr -d '\r')"
    done
    echo "storage: $("$ADB" shell dumpsys package $PKG_HOME 2>/dev/null | grep -m1 'READ_EXTERNAL_STORAGE: granted' | tr -d ' \r')"
    echo "wallpref: $("$ADB" shell run-as $PKG_HOME cat shared_prefs/video_wallpaper.xml 2>/dev/null | grep -oE '<string name="[a-z]+">[^<]*' | tr '\n' ' ')"
    echo "videolog: $("$ADB" shell logcat -d 2>/dev/null | grep 'TvHome.Video' | tail -1)"
    ;;
  install-apk|downgrade)
    need_device
    [ -f "${2:-}" ] || { echo "usage: $0 ${1} <path-to.apk>"; exit 1; }
    "$ADB" push "$2" /sdcard/_cyt_update.apk 2>&1 | tail -1
    if [ "$1" = "downgrade" ]; then
      "$ADB" shell pm install -r -d /sdcard/_cyt_update.apk 2>&1 | tail -2
    else
      "$ADB" shell pm install -r /sdcard/_cyt_update.apk 2>&1 | tail -2
    fi
    "$ADB" shell rm -f /sdcard/_cyt_update.apk
    ;;
  restore-sysapp)
    need_device
    PKG="${2:-}"
    [ -n "$PKG" ] || { echo "usage: $0 restore-sysapp <package>"; exit 1; }
    echo "before: $("$ADB" shell dumpsys package "$PKG" 2>/dev/null | grep -m1 'enabled=' | tr -d '\r')"
    APK="$("$ADB" shell "ls /data/app/${PKG}-*/base.apk 2>/dev/null | head -1" | tr -d '\r')"
    [ -n "$APK" ] || { echo "base.apk not found under /data/app for $PKG"; exit 1; }
    mkdir -p private/apk
    SAVE="private/apk/${PKG}-restore.apk"
    "$ADB" pull "$APK" "$SAVE" 2>&1 | tail -1
    "$ADB" push "$SAVE" /sdcard/_cyt_restore.apk 2>&1 | tail -1
    "$ADB" shell pm install -r /sdcard/_cyt_restore.apk 2>&1 | tail -2
    "$ADB" shell rm -f /sdcard/_cyt_restore.apk
    echo "after : $("$ADB" shell dumpsys package "$PKG" 2>/dev/null | grep -m1 'enabled=' | tr -d '\r')"
    ;;
  grant-storage)
    need_device
    "$ADB" shell "pm grant $PKG_HOME android.permission.READ_EXTERNAL_STORAGE; pm grant $PKG_HOME android.permission.WRITE_EXTERNAL_STORAGE" 2>&1 | tail -2
    "$ADB" shell dumpsys package $PKG_HOME | grep -E 'READ_EXTERNAL_STORAGE: granted|WRITE_EXTERNAL_STORAGE: granted' | tr -d '\r'
    ;;
  wallpaper)
    need_device
    [ -f "${2:-}" ] || { echo "usage: $0 wallpaper <path-to.mp4> (720p+ landscape H.264)"; exit 1; }
    DIR="/sdcard/Android/data/$PKG_HOME/files/dynamic-wallpapers"
    NAME="$(basename "$2")"
    SUM="$(md5 -q "$2" 2>/dev/null || md5sum "$2" | awk '{print $1}')"
    # Write through run-as so the file is created by the launcher's uid; then verify the md5 on the TV.
    # (adb push straight into the app dir works too once storage is granted, but adb push over an existing
    #  file sometimes left the old content behind on this TV - delete first or use this path.)
    "$ADB" shell "mkdir -p '$DIR'" >/dev/null 2>&1
    "$ADB" push "$2" /sdcard/_cyt_wallpaper.mp4 2>&1 | tail -1
    "$ADB" shell "run-as $PKG_HOME sh -c 'cp /sdcard/_cyt_wallpaper.mp4 $DIR/$NAME'" 2>&1 | tail -1
    "$ADB" shell "rm -f /sdcard/_cyt_wallpaper.mp4"
    GOT="$("$ADB" shell "md5sum '$DIR/$NAME' 2>/dev/null || md5 '$DIR/$NAME'" | awk '{print $1}' | tr -d '\r')"
    echo "pushed -> $DIR/$NAME (md5 ${GOT:-?} / local $SUM)"
    echo "If the picker lists no files run: $0 grant-storage  (Android 6 masks 'other' read on the media mount)"
    echo "On the TV: 简洁桌面设置 → 动态壁纸 → 主页壁纸 → $NAME; back on Home check: logcat | grep TvHome.Video  =>  home playing 1280x720"
    ;;
  enable-a11y)
    need_device
    CUR="$("$ADB" shell settings get secure enabled_accessibility_services | tr -d '\r')"
    case ":$CUR:" in
      *":$A11Y_COMP:"*) echo "already enabled" ;;
      *)
        if [ "$CUR" = "null" ] || [ -z "$CUR" ]; then NEW="$A11Y_COMP"; else NEW="${CUR}:${A11Y_COMP}"; fi
        "$ADB" shell settings put secure enabled_accessibility_services "$NEW"
        echo "enabled list -> $NEW"
        ;;
    esac
    "$ADB" shell settings put secure accessibility_enabled 1
    sleep 3
    echo "bound: $("$ADB" shell dumpsys accessibility 2>/dev/null | grep -c 'label=主页键')"
    ;;
  clean-apps)
    need_device
    for p in $PKG_TENCENT $PKG_CCTV $PKG_MANGO; do
      "$ADB" shell am force-stop "$p"; echo "stopped $p"
    done
    sleep 3
    echo "left: $("$ADB" shell ps 2>/dev/null | grep -E 'ktcp|newtv|starcor' | awk '{print $2, $9}' | tr '\n' ' ')"
    echo "$("$ADB" shell cat /proc/meminfo | grep MemAvailable | tr -d '\r')"
    ;;
  speedtest)
    need_device
    echo "== preconditions =="
    echo "dex2oat=$("$ADB" shell ps 2>/dev/null | grep -c dex2oat) focus=$("$ADB" shell dumpsys activity activities 2>/dev/null | grep mFocusedActivity | head -1 | sed 's/.*u0 //;s/ .*//')"
    "$ADB" shell cat /proc/meminfo | grep MemAvailable
    echo "== apps (cold = force-stopped first; warm = just launched) =="
    "$ADB" shell am start -n $PKG_HOME/.MainActivity >/dev/null 2>&1; sleep 2
    for pair in "$PKG_TENCENT:$PKG_TENCENT/com.ktcp.video.activity.OpenJumpActivity" \
                "$PKG_CCTV:$PKG_CCTV/tv.newtv.cboxtv.SplashActivity" \
                "$PKG_MANGO:$PKG_MANGO/com.mgtv.tv.jump.view.ActionParseActivity"; do
      p="${pair%%:*}"; c="${pair#*:}"
      "$ADB" shell am force-stop "$p"; sleep 2
      echo "$p cold : $(launch_measure "$p" "$c")"
      sleep 2
      "$ADB" shell am start -n $PKG_HOME/.MainActivity >/dev/null 2>&1; sleep 2
      echo "$p warm : $(launch_measure "$p" "$c")"
      sleep 2
    done
    "$ADB" shell am start -n $PKG_HOME/.MainActivity >/dev/null 2>&1
    echo "== after =="
    "$ADB" shell cat /proc/meminfo | grep MemAvailable
    "$ADB" shell top -n 1 -m 5 2>/dev/null | tail -5
    ;;
  logs)
    need_device
    "$ADB" shell run-as $PKG_HOME cat files/cleanhome.log 2>&1 | tail -"${2:-20}"
    ;;
  home)
    need_device
    "$ADB" shell am start -n $PKG_HOME/.MainActivity >/dev/null 2>&1
    sleep 2
    "$ADB" shell dumpsys activity activities 2>/dev/null | grep mFocusedActivity | head -1
    ;;
  *)
    sed -n '2,18p' "$0"
    ;;
esac
