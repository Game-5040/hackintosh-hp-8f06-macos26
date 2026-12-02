#!/bin/bash
# 检查 SSDT 是否真的被加载，以及补丁是否在位。
set -u
ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"

echo "=== 启动与文件时间 ==="
bt=$(sysctl -n kern.boottime 2>/dev/null)
echo "本次启动：$bt"
[ -f "$ESP/EFI/OC/ACPI/SSDT-S5USB.aml" ] && echo "S5USB.aml mtime：$(stat -f '%Sm' "$ESP/EFI/OC/ACPI/SSDT-S5USB.aml")"
[ -f "$ESP/EFI/OC/ACPI/SSDT-S5T.aml" ] && echo "S5T.aml   mtime：$(stat -f '%Sm' "$ESP/EFI/OC/ACPI/SSDT-S5T.aml")"
[ -f "$CFG" ] && echo "config.plist mtime：$(stat -f '%Sm' "$CFG")"

echo "=== 标记节点（IOACPIPlane）==="
n5=$(ioreg -p IOACPIPlane 2>/dev/null | grep -c "S5MR" || true)
nt=$(ioreg -p IOACPIPlane 2>/dev/null | grep -c "S5T0" || true)
echo "S5MR（带 _PTS 的补丁表）：$n5"
echo "S5T0（只有标记、无 _PTS）：$nt"
if [ "$n5" -gt 0 ]; then echo "→ S5USB 已加载"; else echo "→ S5USB 未加载"; fi
if [ "$nt" -gt 0 ]; then echo "→ 标记表能加载（说明 SSDT 机制没问题）"; else echo "→ 标记表也没加载（可能是文件/引用问题）"; fi

echo "=== config 条目 ==="
if [ -f "$CFG" ]; then
/usr/bin/python3 - "$CFG" <<'PY'
import plistlib,sys
c=plistlib.load(open(sys.argv[1],'rb'))
for e in c['ACPI']['Add']:
    p=(e.get('Path') or '')
    if 'S5USB' in p or 'S5T' in p:
        print("Add:", p, "Enabled", e.get('Enabled'))
for p in c['ACPI']['Patch']:
    cm=p.get('Comment') or ''
    if cm.startswith('FixShutdown'):
        print("Patch:", cm, "| Enabled", p.get('Enabled'), "| Count", p.get('Count'),
              "| Find", p.get('Find'), "->", p.get('Replace'))
PY
else
  echo "读不到 ${CFG}（ESP 未挂载）"
fi
