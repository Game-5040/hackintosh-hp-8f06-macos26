#!/bin/bash
# Toggle USB mapping kext / USB ACPI tables to find what makes shutdown re-power the machine.
# usage: sudo bash usb-toggle.sh map|reset on|off|status
set -u
ESP=/Volumes/SYSTEM; CFG="$ESP/EFI/OC/config.plist"
OCV=/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate
DIR="$(cd "$(dirname "$0")" && pwd)"
target="${1:-map}"; act="${2:-status}"
die(){ echo "错误：$*" >&2; exit 1; }

case "$target" in
  map)   KIND=kext;  NAME="UTBMap.kext" ;;
  reset) KIND=acpi;  NAME="SSDT-USB-Reset.aml" ;;
  usbx)  KIND=acpi;  NAME="SSDT-USBX.aml" ;;
  *) die "用法：sudo bash $0 map|reset on|off|status" ;;
esac

if [ "$act" != status ]; then
  [ "$(id -u)" = 0 ] || die "需要 sudo"
fi
[ -d "$ESP/EFI/OC" ] || { diskutil mount disk0s1 >/dev/null 2>&1 || true; }
[ -f "$CFG" ] || die "ESP 未挂载或找不到 config.plist"

if [ "$act" = status ]; then
  /usr/bin/python3 - "$CFG" "$KIND" "$NAME" <<'PY'
import plistlib,sys
c=plistlib.load(open(sys.argv[1],'rb')); kind,name=sys.argv[2],sys.argv[3]
key='BundlePath' if kind=='kext' else 'Path'
lst=c['Kernel']['Add'] if kind=='kext' else c['ACPI']['Add']
hits=[e for e in lst if (e.get(key) or '').split('/')[-1]==name]
print(f"{name}: {len(hits)} 条", [(e.get('Enabled'), e.get(key)) for e in hits])
PY
  exit 0
fi

WANT=False; [ "$act" = on ] && WANT=True
TS=$(date +%Y%m%d-%H%M%S); BK="$DIR/backup-usbtoggle-$TS"; mkdir -p "$BK"; cp -p "$CFG" "$BK/config.plist"
/usr/bin/python3 - "$CFG" "$KIND" "$NAME" "$WANT" <<'PY' || { cp -p "$BK/config.plist" "$CFG"; die "改配置失败，已回滚"; }
import plistlib,sys
p,kind,name,want=sys.argv[1],sys.argv[2],sys.argv[3],sys.argv[4]=='True'
c=plistlib.load(open(p,'rb'))
key='BundlePath' if kind=='kext' else 'Path'
lst=c['Kernel']['Add'] if kind=='kext' else c['ACPI']['Add']
n=0
for e in lst:
    if (e.get(key) or '').split('/')[-1]==name:
        e['Enabled']=want; n+=1
if n==0: print("未找到", name); sys.exit(3)
plistlib.dump(c,open(p,'wb')); print(f"已把 {name} 的 {n} 条设为 Enabled={want}")
PY
plutil -lint "$CFG" >/dev/null || { cp -p "$BK/config.plist" "$CFG"; die "plutil 失败，已回滚"; }
OUT=$("$OCV" "$CFG" 2>&1 | tail -2); echo "$OUT"
case "$OUT" in *"No issues found"*) ;; *) cp -p "$BK/config.plist" "$CFG"; die "ocvalidate 报错，已回滚：$OUT";; esac
echo "备份：$BK"
