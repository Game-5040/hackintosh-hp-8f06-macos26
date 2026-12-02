#!/bin/bash
# 判断 S5UsbKill 装了哪一版 + 钩子有没有跑
ESP=/Volumes/SYSTEM
K="$ESP/EFI/OC/Kexts/S5UsbKill.kext"

echo "=== 时间 ==="; date "+现在 %H:%M:%S"; sysctl -n kern.boottime

echo "=== ESP 上这一版（装的是什么）==="
diskutil mount disk0s1 >/dev/null 2>&1 || true
if [ -x "$K/Contents/MacOS/S5UsbKill" ]; then
    ls -l "$K/Contents/MacOS/S5UsbKill" | awk '{print "  二进制: "$5" 字节  "$6" "$7" "$8}'
    echo -n "  debugDelay: "; /usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:debugDelay" "$K/Contents/Info.plist" 2>/dev/null || echo "(无 → 老版本)"
    echo -n "  本地构建: "; ls -l "$(dirname "$0")/S5UsbKill.kext/Contents/MacOS/S5UsbKill" 2>/dev/null | awk '{print $5" 字节  "$6" "$7" "$8}'
    echo "  工作区版本:"; /usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:debugDelay" "$(dirname "$0")/Info.plist" 2>/dev/null | sed 's/^/    debugDelay /'
else
    echo "  ESP 上没有 S5UsbKill.kext"
fi
diskutil unmount "$ESP" >/dev/null 2>&1 || true

echo "=== 运行中的实例 ==="
ioreg -rc S5UsbKill 2>/dev/null | grep -cE '"state" = "loaded"' | sed 's/^/  实例数 /'
ioreg -rc S5UsbKill 2>/dev/null | grep -E "pmInterest|pmTree" | head -4

echo "=== NVRAM 面包屑 ==="
nvram -p 2>/dev/null | grep -i s5usbkill || echo "  没有（钩子没跑，或关机末期没落盘）"

echo "=== 日志里 S5UsbKill 的痕迹 ==="
log show --last 3h --predicate 'process == "kernel"' 2>/dev/null | grep -iE "S5UsbKill: |killing xHCI" | tail -20 || true
