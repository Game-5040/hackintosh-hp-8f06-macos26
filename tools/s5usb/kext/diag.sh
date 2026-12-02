#!/bin/bash
# 一次性诊断：S5UsbKill 为什么没加载 / 装了没装
# 用法： sudo bash diag.sh
set -uo pipefail

ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"
K="$ESP/EFI/OC/Kexts/S5UsbKill.kext"
IPL="$K/Contents/Info.plist"

say() { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }

say "1. 挂载 ESP"
diskutil mount disk0s1 >/dev/null 2>&1 || true
if [ ! -f "$CFG" ]; then
    echo "  ESP 挂不上：$CFG 不存在"
    echo "  试： sudo fsck_msdos -y /dev/disk0s1 && sudo diskutil mount disk0s1"
    exit 1
fi
echo "  OK：$CFG"

say "2. 系统与启动时间"
sw_vers -productVersion
sysctl -n kern.boottime

say "2b. OpenCore 日志级别"
/usr/bin/python3 - "$CFG" <<'PY2'
import plistlib, sys
cfg = plistlib.load(open(sys.argv[1], 'rb'))
dbg = cfg.get('Misc', {}).get('Debug', {})
print("  Target =", dbg.get('Target'), " DisplayLevel =", dbg.get('DisplayLevel'))
print("  提示：DisplayLevel 只有 ERROR|WARN(0x80000002) 时，注入成功/失败都不会写进日志。")
PY2

say "3. 配置里的条目"
/usr/bin/python3 - "$CFG" <<'PY'
import plistlib, sys
cfg = plistlib.load(open(sys.argv[1], 'rb'))
add = cfg['Kernel']['Add']
hits = [e for e in add if 'S5UsbKill' in e.get('BundlePath', '')]
print("  Kernel.Add 总数:", len(add))
if not hits:
    print("  !! 没有 S5UsbKill 条目 —— install 没成功")
else:
    for e in hits:
        print(f"  Enabled={e.get('Enabled')} Min={e.get('MinKernel')!r} Max={e.get('MaxKernel')!r}")
        print(f"  BundlePath={e.get('BundlePath')} Exec={e.get('ExecutablePath')} Plist={e.get('PlistPath')}")
        print(f"  Arch={e.get('Arch')!r} Comment={e.get('Comment')!r}")
PY

say "4. ESP 上的 kext"
if [ -d "$K" ]; then
    ls -l "$K/Contents/MacOS/" 2>/dev/null
    echo "  Info.plist:"
    [ -f "$IPL" ] && /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$IPL" 2>/dev/null | sed 's/^/    id: /'
    [ -f "$IPL" ] && /usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:killMode" "$IPL" 2>/dev/null | sed 's/^/    killMode: /'
    [ -f "$IPL" ] && /usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:IOPCIMatch" "$IPL" 2>/dev/null | sed 's/^/    match: /'
    echo "  _kmod_info 符号:"
    nm -m "$K/Contents/MacOS/S5UsbKill" 2>/dev/null | grep -c "_kmod_info" | sed 's/^/    命中 /'
else
    echo "  !! ESP 上没有 S5UsbKill.kext"
fi

say "5. 是否加载"
kmutil showloaded 2>/dev/null | grep -i s5usbkill || echo "  未加载"

say "6. ioreg 节点"
ioreg -l -w0 2>/dev/null | grep -i "S5UsbKill" | head -5 || echo "  无"

say "7. 最近三次 OC 日志里的 S5UsbKill / Invalid"
for f in $(ls -t "$ESP"/opencore-*.txt 2>/dev/null | head -3); do
    echo "  --- $(basename "$f")"
    grep -a "S5UsbKill" "$f" | tail -3 | sed 's/^/      /' || echo "      （无 S5UsbKill 行）"
done

say "8. 结论提示"
echo "  条目在 + kext 在 + 未加载  -> OC 注入失败，看第 7 段"
echo "  条目不在                   -> 重跑 install.sh"
echo "  已加载但 ioreg 无节点      -> personality 没匹配上 PCI 设备"
