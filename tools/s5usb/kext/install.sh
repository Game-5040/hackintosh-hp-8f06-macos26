#!/bin/bash
# 安装 / 卸载 / 切换档位 S5UsbKill.kext
#   sudo bash install.sh install      # 装（killMode=1，只清 PME + D3hot）
#   sudo bash install.sh install 2    # 装（killMode=2，额外停控制器、端口断电）
#   sudo bash install.sh mode 2       # 只改档位（不用重编）
#   sudo bash install.sh uninstall
#   sudo bash install.sh status
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"
KEXTS="$ESP/EFI/OC/Kexts"
SRC="$HERE/S5UsbKill.kext"
NAME="S5UsbKill.kext"
TS=$(date +%Y%m%d-%H%M%S)
WORK=/Users/shang/Documents/deepseek-harness/default-workspace/tools/s5usb
BK="$WORK/backup-kext-$TS"
OCVALIDATE=/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate

red() { printf '\033[31m%s\033[0m\n' "$*"; }
grn() { printf '\033[32m%s\033[0m\n' "$*"; }
ylw() { printf '\033[33m%s\033[0m\n' "$*"; }

need_root() { [ "$(id -u)" = 0 ] || { red "请用 sudo 运行"; exit 1; }; }

banner() {
    ylw "=============================================="
    ylw "  S5UsbKill kext 安装器（kext/install.sh）"
    ylw "  目标：$ESP/EFI/OC/Kexts/S5UsbKill.kext"
    ylw "=============================================="
}

mount_esp() {
    diskutil mount disk0s1 >/dev/null 2>&1 || true
    [ -f "$CFG" ] || { red "ESP 未挂载或找不到 $CFG"; exit 1; }
}

do_install() {
    need_root
    banner
    local mode="${1:-1}"
    [ -x "$SRC/Contents/MacOS/S5UsbKill" ] || { red "还没编译：先跑 ./build.sh"; exit 1; }
    mount_esp
    mkdir -p "$BK"
    cp "$CFG" "$BK/config.plist.before"
    [ -d "$KEXTS/$NAME" ] && cp -R "$KEXTS/$NAME" "$BK/$NAME.old"
    grn "备份：$BK"

    [ -f "$SRC/Contents/Info.plist" ] || {
        red "找不到 $SRC/Contents/Info.plist"
        echo "  说明 kext 还没编译。先在你自己（非 root）的终端跑："
        echo "    cd $HERE && ./build.sh"
        exit 1
    }
    /usr/libexec/PlistBuddy -c "Set :IOKitPersonalities:S5UsbKill:killMode $mode" "$SRC/Contents/Info.plist" >/dev/null 2>&1 \
      || /usr/libexec/PlistBuddy -c "Add :IOKitPersonalities:S5UsbKill:killMode integer $mode" "$SRC/Contents/Info.plist"
    echo "  Info.plist killMode = $(/usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:killMode" "$SRC/Contents/Info.plist")"

    rm -rf "$KEXTS/$NAME"
    cp -R "$SRC" "$KEXTS/$NAME"
    chown -R root:wheel "$KEXTS/$NAME"
    chmod -R u+rwX,go+rX "$KEXTS/$NAME"

    local a b
    a=$(stat -f '%z' "$SRC/Contents/MacOS/S5UsbKill")
    b=$(stat -f '%z' "$KEXTS/$NAME/Contents/MacOS/S5UsbKill")
    [ "$a" = "$b" ] || { red "二进制复制不完整（$a != ${b}）"; exit 1; }
    grn "已复制 ${NAME}（$a 字节）"

    /usr/bin/python3 - "$CFG" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, 'rb') as f:
    cfg = plistlib.load(f)
add = cfg['Kernel']['Add']
add[:] = [e for e in add if e.get('BundlePath') != 'S5UsbKill.kext']
entry = {
    'Arch': 'Any',
    'BundlePath': 'S5UsbKill.kext',
    'Comment': 'Shutdown: power down xHCI wake (fix reboot-on-shutdown)',
    'Enabled': True,
    'ExecutablePath': 'Contents/MacOS/S5UsbKill',
    'MaxKernel': '',
    'MinKernel': '25.0.0',
    'PlistPath': 'Contents/Info.plist',
}
# 放在 VoodooI2C 之后、AppleALC 之前；找不到就追加到末尾
idx = len(add)
for i, e in enumerate(add):
    if e.get('BundlePath', '').startswith('VoodooI2C.kext'):
        idx = i + 1
add.insert(idx, entry)
with open(path, 'wb') as f:
    plistlib.dump(cfg, f, sort_keys=False)
print(f"  Kernel.Add 现在 {len(add)} 条，S5UsbKill 在第 {idx + 1} 位")
PY

    plutil -lint "$CFG" >/dev/null
    if [ -x "$OCVALIDATE" ]; then
        if ! "$OCVALIDATE" "$CFG" > /tmp/ocv.txt 2>&1; then
            red "ocvalidate 报错，回滚："; cat /tmp/ocv.txt
            cp "$BK/config.plist.before" "$CFG"
            rm -rf "$KEXTS/$NAME"
            exit 1
        fi
        grn "ocvalidate: OK"
    fi

    cat > "$WORK/rollback-kext.sh" <<EOF
#!/bin/bash
set -e
diskutil mount disk0s1 >/dev/null 2>&1 || true
cp "$BK/config.plist.before" "$CFG"
rm -rf "$KEXTS/$NAME"
echo "已回滚到 $BK/config.plist.before"
EOF
    chmod +x "$WORK/rollback-kext.sh"
    # 安全网：把「没有 S5UsbKill 这一条」的 config 放到 ESP 根，进不去桌面时可在 Ubuntu 里一行恢复
    cp "$BK/config.plist.before" "$ESP/config.plist.nos5"
    grn "  安全副本：$ESP/config.plist.nos5（Ubuntu 里：sudo cp /boot/efi/config.plist.nos5 /boot/efi/EFI/OC/config.plist）"
    grn "完成。回滚： sudo bash $WORK/rollback-kext.sh"
    ylw "重启后：插着 USB 关机，观察是否还会自动上电。"
    ylw "看是否生效： ioreg -l -w0 | grep -iE 'S5UsbKill|didWork'"
}

do_mode() {
    need_root
    local mode="${1:?用法: mode 1|2}"
    mount_esp
    /usr/bin/python3 - "$KEXTS/$NAME/Contents/Info.plist" "$mode" <<'PY'
import plistlib, sys
p, mode = sys.argv[1], int(sys.argv[2])
with open(p, 'rb') as f:
    d = plistlib.load(f)
d['IOKitPersonalities']['S5UsbKill']['killMode'] = mode
with open(p, 'wb') as f:
    plistlib.dump(d, f, sort_keys=False)
print(f"  killMode -> {mode}")
PY
    grn "改好了，重启生效"
}

do_uninstall() {
    need_root
    mount_esp
    mkdir -p "$BK"
    cp "$CFG" "$BK/config.plist.before"
    /usr/bin/python3 - "$CFG" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, 'rb') as f:
    cfg = plistlib.load(f)
add = cfg['Kernel']['Add']
before = len(add)
add[:] = [e for e in add if e.get('BundlePath') != 'S5UsbKill.kext']
with open(path, 'wb') as f:
    plistlib.dump(cfg, f, sort_keys=False)
print(f"  Kernel.Add {before} -> {len(add)}")
PY
    rm -rf "$KEXTS/$NAME"
    plutil -lint "$CFG" >/dev/null
    [ -x "$OCVALIDATE" ] && "$OCVALIDATE" "$CFG" >/dev/null && grn "ocvalidate: OK"
    grn "已卸载"
}

do_status() {
    mount_esp
    echo "== 配置 =="
    /usr/bin/python3 - "$CFG" <<'PY'
import plistlib, sys, datetime
with open(sys.argv[1], 'rb') as f:
    cfg = plistlib.load(f)
hits = [e for e in cfg['Kernel']['Add'] if e.get('BundlePath') == 'S5UsbKill.kext']
print("  Kernel.Add 条目:", hits if hits else "无")
print("  Kernel.Add 总数:", len(cfg['Kernel']['Add']))
PY
    echo "== 文件 =="
    ls -l "$KEXTS/$NAME/Contents/MacOS/S5UsbKill" 2>/dev/null || echo "  未安装"
    echo "== 当前档位 =="
    [ -f "$KEXTS/$NAME/Contents/Info.plist" ] && /usr/libexec/PlistBuddy -c "Print :IOKitPersonalities:S5UsbKill:killMode" "$KEXTS/$NAME/Contents/Info.plist" 2>/dev/null | sed 's/^/  killMode = /'
    echo "== 运行状态 =="
    ioreg -l -w0 2>/dev/null | grep -i "S5UsbKill" | head -5 || echo "  未加载（或本启动前还没装）"
}

case "${1:-status}" in
    install)   do_install "${2:-1}" ;;
    uninstall) do_uninstall ;;
    mode)      do_mode "${2:-1}" ;;
    status)    do_status ;;
    *) echo "用法: $0 {install [1|2]|mode 1|2|uninstall|status}"; exit 1 ;;
esac
