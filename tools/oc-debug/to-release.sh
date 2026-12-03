#!/bin/bash
# 把 ESP 上的 OpenCore 从 DEBUG 换回官方 RELEASE 1.0.8，并把调试用的日志级别恢复。
set -u
ESP=/Volumes/SYSTEM
DST="$ESP/EFI/OC/OpenCore.efi"
CFG="$ESP/EFI/OC/config.plist"
REL="/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/X64/EFI/OC/OpenCore.efi"
TS=$(date +%Y%m%d-%H%M%S)

die() { echo "错误：$*" >&2; exit 1; }
[ -d "$ESP/EFI/OC" ] || die "ESP 没挂载"
[ -f "$REL" ] || die "找不到 RELEASE 版：$REL"
[ "$(stat -f%z "$REL")" = "626688" ] || die "RELEASE 版大小不对：$(stat -f%z "$REL")"

echo "改前：OpenCore.efi $(stat -f%z "$DST") 字节，Target=$(/usr/libexec/PlistBuddy -c 'Print :Misc:Debug:Target' "$CFG")"

cp -p "$DST" "$DST.debug-$TS" || die "备份 OpenCore.efi 失败"
cp -p "$CFG" "$CFG.bak-release-$TS" || die "备份 config 失败"

cp "$REL" "$DST" || die "复制 RELEASE 失败"
chmod 644 "$DST"

/usr/libexec/PlistBuddy -c "Set :Misc:Debug:Target 65" "$CFG" || die "改 Target 失败"
/usr/libexec/PlistBuddy -c "Set :Misc:Debug:DisplayLevel 2147483650" "$CFG" || die "改 DisplayLevel 失败"
plutil -lint "$CFG" >/dev/null || { cp "$CFG.bak-release-$TS" "$CFG"; cp "$DST.debug-$TS" "$DST"; die "config 校验失败，已回滚"; }

echo "改后：OpenCore.efi $(stat -f%z "$DST") 字节（626688=RELEASE），Target=$(/usr/libexec/PlistBuddy -c 'Print :Misc:Debug:Target' "$CFG")，DisplayLevel=$(/usr/libexec/PlistBuddy -c 'Print :Misc:Debug:DisplayLevel' "$CFG")"
echo "备份：${DST}.debug-${TS} 与 ${CFG}.bak-release-${TS}"
