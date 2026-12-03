#!/usr/bin/env bash
# 只读诊断：ESP 上到底是什么、系统里到底加载了什么
set -u
ESP="/Volumes/SYSTEM"
K="$ESP/EFI/OC/Kexts/VoodooI2C.kext/Contents/MacOS/VoodooI2C"
say() { printf '%s\n' "$*"; }

[ "$(id -u)" = "0" ] || { say "请用 sudo 运行"; exit 1; }
[ -d "$ESP/EFI" ] || diskutil mount disk0s1 >/dev/null 2>&1 || true
[ -d "$ESP/EFI" ] || { say "ESP 没挂上"; exit 1; }

say "== ESP 上的 VoodooI2C =="
if [ -f "$K" ]; then
  say "大小 : $(stat -f %z "$K") 字节"
  say "sha  : $(shasum -a 256 "$K" | awk '{print $1}')"
  say "mtime: $(stat -f %Sm "$K")"
else
  say "缺失！"
fi
say ""
say "== 官方备份（应约为 174528 字节）=="
[ -f "$ESP/VoodooI2C.orig" ] && say "     : $(stat -f %z "$ESP/VoodooI2C.orig") 字节" || say "     没有备份"
say ""
say "== plist =="
/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$ESP/EFI/OC/Kexts/VoodooI2C.kext/Contents/Info.plist" 2>/dev/null | sed 's/^/可执行: /'
say ""
say "== 系统里加载的 Voodoo 系 =="
kmutil showloaded 2>/dev/null | grep -i voodoo | sed 's/^/  /' || say "  （一条都没有）"
say ""
say "== ACPI/PCI 上的实例 =="
say "  controller: $(ioreg -rc VoodooI2CControllerDriver 2>/dev/null | grep -c '+-o')"
say "  hidDevice : $(ioreg -rc VoodooI2CHIDDevice 2>/dev/null | grep -c '+-o')"
say "  classList : $(ioreg -l -w0 2>/dev/null | grep -c 'VoodooI2CControllerDriver')"
say ""
say "== 启动时间 =="
sysctl -n kern.boottime
