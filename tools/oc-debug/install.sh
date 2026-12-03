#!/usr/bin/env bash
#
# 临时换上 DEBUG 版 OpenCore，用来读懂"kext 注入为什么失败"。
#
# DEBUG 构建保留 OCAK/OC: 调试输出（RELEASE 全被剥掉了），
# 所以这是唯一能看到"缺哪个符号 / 哪个检查失败"的办法。
#
# 用法：sudo bash install.sh debug   换上 DEBUG 并开日志
#       sudo bash install.sh release 换回官方 RELEASE
#       sudo bash install.sh status  查看当前是哪版

set -u
BASE="/Users/shang/Documents/deepseek-harness/default-workspace"
ESP="/Volumes/SYSTEM"
DBG="$BASE/efi-backup-20261113-125201/EFI/OC/OpenCore.efi"
DST="$ESP/EFI/OC/OpenCore.efi"
KEEP="$ESP/OpenCore.release.efi"
CFG="$ESP/EFI/OC/config.plist"

die() { printf '\033[31m错误：%s\033[0m\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }

[ "$(id -u)" = "0" ] || die "请用 sudo 运行"
[ -d "$ESP/EFI" ] || diskutil mount disk0s1 >/dev/null 2>&1 || true
[ -d "$ESP/EFI" ] || die "ESP 没挂上"

case "${1:-status}" in
debug)
    [ -f "$DBG" ] || die "找不到 DEBUG 版：$DBG"
    [ "$(stat -f %z "$DBG")" = "872448" ] || die "DEBUG 版大小不对（期望 872448）"
    cp "$CFG" "$BASE/tools/oc-debug/config.plist.before" || die "备份 config 失败"
    [ -f "$KEEP" ] || cp "$DST" "$KEEP" || die "备份现有 OpenCore.efi 失败"
    cp "$DBG" "$DST" || die "复制失败"
    /usr/libexec/PlistBuddy -c "Set :Misc:Debug:Target 67" "$CFG" 2>/dev/null || \
        /usr/libexec/PlistBuddy -c "Add :Misc:Debug:Target integer 67" "$CFG"
    /usr/libexec/PlistBuddy -c "Set :Misc:Debug:DisplayLevel 2151678018" "$CFG" 2>/dev/null || \
        /usr/libexec/PlistBuddy -c "Add :Misc:Debug:DisplayLevel integer 2151678018" "$CFG"
    plutil -lint "$CFG" >/dev/null || { cp "$BASE/tools/oc-debug/config.plist.before" "$CFG"; die "config 校验失败，已回滚"; }
    say "已换上 DEBUG OpenCore：$(stat -f %z "$DST") 字节"
    say "  Target=67（屏幕+文件）、DisplayLevel=0x80400042（INFO|VERBOSE|WARN|ERROR）"
    say "  RELEASE 版保存在：$KEEP"
    say ""
    say "重启后把 /Volumes/SYSTEM/ 下最新的 opencore-*.txt 里的 OCAK/OC: 行贴给我："
    say "  sudo diskutil mount disk0s1"
    say "  grep -aE 'OCAK|Prelinked injection|VoodooI2C' /Volumes/SYSTEM/opencore-*.txt | tail -40"
    say ""
    say "如果 DEBUG 版起不来（关机黑屏/卡住）：Ubuntu 里执行"
    say "  sudo cp /boot/efi/OpenCore.release.efi /boot/efi/EFI/OC/OpenCore.efi"
    ;;
release)
    [ -f "$KEEP" ] || die "没有保存 RELEASE 版，无法换回"
    cp "$KEEP" "$DST" || die "复制失败"
    [ -f "$BASE/tools/oc-debug/config.plist.before" ] && \
        cp "$BASE/tools/oc-debug/config.plist.before" "$CFG"
    say "已换回 RELEASE OpenCore：$(stat -f %z "$DST") 字节"
    ;;
status)
    say "当前 OpenCore.efi：$(stat -f %z "$DST" 2>/dev/null || echo 缺失) 字节（626688=RELEASE，872448=DEBUG）"
    say "保存的 RELEASE ：$(stat -f %z "$KEEP" 2>/dev/null || echo 无) 字节"
    say "Target         ：$(/usr/libexec/PlistBuddy -c 'Print :Misc:Debug:Target' "$CFG" 2>/dev/null || echo '?')"
    ;;
*) die "用法：$0 [debug|release|status]" ;;
esac
