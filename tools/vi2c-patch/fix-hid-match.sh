#!/bin/bash
# 调整 VoodooI2CHID 的匹配条件，让它在 AMD 板上能匹配到 VoodooI2CDeviceNub。
#
# 背景：nub 的 compatible 是 Data(<"PNP0C50">)，而 plist 里写的是 String，
#      IOPropertyMatch 比较类型不相等 → VoodooI2CHIDDevice 从不为 0。
#
# 用法：
#   sudo bash fix-hid-match.sh status
#   sudo bash fix-hid-match.sh ioname      # 用 IOName = SYNA3533（字符串对字符串）
#   sudo bash fix-hid-match.sh noprops     # 去掉 IOPropertyMatch，匹配所有 nub
#   sudo bash fix-hid-match.sh data        # compatible 改成 Data
#   sudo bash fix-hid-match.sh restore     # 还原原始 plist
set -u

ESP="/Volumes/SYSTEM"
KDIR="$ESP/EFI/OC/Kexts/VoodooI2CHID.kext"
PLIST="$KDIR/Contents/Info.plist"
HERE="$(cd "$(dirname "$0")" && pwd)"
BK="$HERE/backup"
PB=/usr/libexec/PlistBuddy
KEY=":IOKitPersonalities:VoodooI2CHIDDevice"

say() { printf '%s\n' "$*"; }
die() { printf '错误：%s\n' "$*" >&2; exit 1; }

mount_esp() {
    if [ ! -f "$PLIST" ]; then
        say "挂载 ESP ..."
        diskutil mount disk0s1 >/dev/null || die "挂载 disk0s1 失败"
    fi
    [ -f "$PLIST" ] || die "找不到 $PLIST"
}

dump_log() {
    local f
    f=$(ls -t "$ESP"/opencore-*.txt 2>/dev/null | head -1)
    [ -n "$f" ] || return 0
    say ""
    say "最近一次启动日志：$(basename "$f")"
    grep -a "VoodooI2CHID\|VoodooI2C.kext (" "$f" | tail -6
}

case "${1:-status}" in
status)
    mount_esp
    say "plist：$PLIST"
    say "mtime：$(stat -f '%Sm' "$PLIST")"
    say ""
    say "当前的 VoodooI2CHIDDevice personality："
    $PB -c "Print $KEY" "$PLIST" 2>/dev/null || die "读不到 personality"
    say ""
    say "运行中的实例数："
    ioreg -l -w0 2>/dev/null | grep -oE '"VoodooI2C(HIDDevice|DeviceNub|MultitouchInterface)"=[0-9]+' | sed 's/^/  /'
    dump_log
    ;;
ioname)
    mount_esp
    [ -f "$BK/VoodooI2CHID.Info.plist.orig" ] || { mkdir -p "$BK"; cp "$PLIST" "$BK/VoodooI2CHID.Info.plist.orig"; }
    $PB -c "Delete $KEY:IOPropertyMatch" "$PLIST" >/dev/null 2>&1 || true
    $PB -c "Add $KEY:IOPropertyMatch dict" "$PLIST" || die "添加 IOPropertyMatch 失败"
    $PB -c "Add $KEY:IOPropertyMatch:IOName string SYNA3533" "$PLIST" || die "添加 IOName 失败"
    plutil -lint "$PLIST" || die "plist 校验失败"
    say "已改为 IOPropertyMatch = { IOName = SYNA3533 }"
    $PB -c "Print $KEY:IOPropertyMatch" "$PLIST"
    say ""
    say "重启后验证：ioreg -rc VoodooI2CHIDDevice -w0 | head -6"
    ;;
noprops)
    mount_esp
    [ -f "$BK/VoodooI2CHID.Info.plist.orig" ] || { mkdir -p "$BK"; cp "$PLIST" "$BK/VoodooI2CHID.Info.plist.orig"; }
    $PB -c "Delete $KEY:IOPropertyMatch" "$PLIST" >/dev/null 2>&1 || true
    plutil -lint "$PLIST" || die "plist 校验失败"
    say "已去掉 IOPropertyMatch（匹配任何 VoodooI2CDeviceNub）"
    ;;
data)
    mount_esp
    [ -f "$BK/VoodooI2CHID.Info.plist.orig" ] || { mkdir -p "$BK"; cp "$PLIST" "$BK/VoodooI2CHID.Info.plist.orig"; }
    /usr/bin/python3 - "$PLIST" <<'PY' || die "写 Data 失败"
import plistlib, sys
p = sys.argv[1]
d = plistlib.load(open(p, 'rb'))
d['IOKitPersonalities']['VoodooI2CHIDDevice']['IOPropertyMatch']['compatible'] = b'PNP0C50'
plistlib.dump(d, open(p, 'wb'))
PY
    plutil -lint "$PLIST" || die "plist 校验失败（Data 版可能不被接受，用 restore 还原）"
    say "已把 compatible 改成 Data"
    ;;
restore)
    mount_esp
    [ -f "$BK/VoodooI2CHID.Info.plist.orig" ] || die "没有备份可还原"
    cp "$BK/VoodooI2CHID.Info.plist.orig" "$PLIST" || die "还原失败"
    plutil -lint "$PLIST" || die "还原后校验失败"
    say "已还原原始 plist"
    ;;
*)
    die "用法：$0 [status|ioname|noprops|data|restore]"
    ;;
esac
