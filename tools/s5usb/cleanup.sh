#!/bin/bash
# 撤销所有「关机变重启」实验留下的 ACPI 改动。
# 用法： sudo bash cleanup.sh
# 说明：只删除本实验添加的条目（SSDT-S5USB / SSDT-S5T / _PTS 改名 / _PRW 补丁），
#       其它 ACPI 条目与补丁一律不动。

set -euo pipefail

ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"
ACPI="$ESP/EFI/OC/ACPI"
TS=$(date +%Y%m%d-%H%M%S)
BK="/Users/shang/Documents/deepseek-harness/default-workspace/tools/s5usb/backup-cleanup-$TS"

red()  { printf '\033[31m%s\033[0m\n' "$*"; }
grn()  { printf '\033[32m%s\033[0m\n' "$*"; }
ylw()  { printf '\033[33m%s\033[0m\n' "$*"; }

[ "$(id -u)" = 0 ] || { red "请用 sudo 运行"; exit 1; }

ylw "== 1. 挂载 ESP =="
diskutil mount disk0s1 >/dev/null 2>&1 || true
if [ ! -f "$CFG" ]; then
  red "找不到 $CFG"
  echo "ESP 没挂上？手动执行： sudo diskutil mount disk0s1"
  exit 1
fi
grn "ESP 就绪：$CFG"

mkdir -p "$BK"
cp "$CFG" "$BK/config.plist.before"
cp "$ACPI/SSDT-S5USB.aml" "$BK/" 2>/dev/null || true
cp "$ACPI/SSDT-S5T.aml"   "$BK/" 2>/dev/null || true
grn "备份：$BK"

ylw "== 2. 删除 ACPI 条目与补丁 =="
/usr/bin/python3 - "$CFG" <<'PY'
import plistlib, sys

path = sys.argv[1]
with open(path, 'rb') as f:
    cfg = plistlib.load(f)

acpi = cfg.get('ACPI', {})
adds = acpi.get('Add', [])
patches = acpi.get('Patch', [])

drop_files = {'SSDT-S5USB.aml', 'SSDT-S5T.aml'}
new_adds = [e for e in adds if e.get('Path') not in drop_files]
removed_adds = [e.get('Path') for e in adds if e.get('Path') in drop_files]

def is_ours(p):
    c = str(p.get('Comment', ''))
    return ('FixShutdown' in c) or ('S5:' in c) or ('_PRW wake' in c) or ('_PTS -> ZPTS' in c)

new_patches = [p for p in patches if not is_ours(p)]
removed_patches = [p.get('Comment') for p in patches if is_ours(p)]

acpi['Add'] = new_adds
acpi['Patch'] = new_patches
cfg['ACPI'] = acpi

with open(path, 'wb') as f:
    plistlib.dump(cfg, f, sort_keys=False)

print(f"  ACPI.Add   : {len(adds)} -> {len(new_adds)}  删除 {removed_adds}")
print(f"  ACPI.Patch : {len(patches)} -> {len(new_patches)}  删除 {removed_patches}")
PY

ylw "== 3. 删除 AML 文件 =="
rm -f "$ACPI/SSDT-S5USB.aml" "$ACPI/SSDT-S5T.aml"
grn "已删除 SSDT-S5USB.aml / SSDT-S5T.aml"

ylw "== 4. 校验 =="
plutil -lint "$CFG"
OCVALIDATE=/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate
if [ -x "$OCVALIDATE" ]; then
  if "$OCVALIDATE" "$CFG" > /tmp/ocv.txt 2>&1; then
    grn "ocvalidate: OK"
  else
    red "ocvalidate 报错，正在回滚："
    cat /tmp/ocv.txt
    cp "$BK/config.plist.before" "$CFG"
    exit 1
  fi
fi

grn "== 完成 =="
cat <<EOF
现在的状态：
  - 没有 SSDT-S5USB / SSDT-S5T
  - DSDT 的 _PTS 不再被改名（补丁已删）
  - XHC 的 _PRW 唤醒等级恢复原样（补丁已删）
重启生效。

如果以后想重来，备份在：
  $BK/config.plist.before
EOF
