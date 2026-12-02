#!/bin/bash
# S5 USB PME fix: rename DSDT _PTS -> ZPTS, add SSDT-S5USB.aml that clears XHCI PME_En at S5.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"
AML="$DIR/SSDT-S5USB.aml"
DST="$ESP/EFI/OC/ACPI/SSDT-S5USB.aml"
OCV="/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate"
cmd="${1:-install}"

die(){ echo "错误：$*" >&2; exit 1; }
need_root(){ [ "$(id -u)" = 0 ] || die "需要 sudo 运行：sudo bash $0 $cmd"; }
mount_esp(){
  [ -d "$ESP/EFI/OC" ] || { diskutil mount disk0s1 >/dev/null 2>&1 || true; }
  [ -d "$ESP/EFI/OC" ] || die "ESP 没挂上（试试 sudo diskutil mount disk0s1）"
}
pick_ocvalidate(){ [ -x "$OCV" ] && echo "$OCV"; }

case "$cmd" in
status)
  mount_esp
  /usr/bin/python3 - "$CFG" <<'PY'
import plistlib,sys
c=plistlib.load(open(sys.argv[1],'rb'))
a=c['ACPI']
print("ACPI.Add:", [e.get('Path') for e in a['Add']])
for p in a['Patch']:
    if p.get('Comment','').startswith('FixShutdown') or p.get('Comment','').startswith('S5'):
        print("patch:", p.get('Comment'), "count", p.get('Count'), "enabled", p.get('Enabled'))
print("含 S5USB 条目:", any('S5USB' in (e.get('Path') or '') for e in a['Add']))
PY
  ;;
rollback|uninstall)
  need_root; mount_esp
  BK=$(ls -dt "$DIR"/backup-* 2>/dev/null | head -1)
  [ -n "$BK" ] || die "找不到备份目录"
  cp -p "$BK/config.plist" "$CFG" || die "还原 config 失败"
  rm -f "$DST"
  echo "已还原 config：$BK/config.plist"; echo "已删除 $DST"
  ;;
install)
  need_root; mount_esp
  [ -f "$AML" ] || die "缺 ${AML}（先编译 SSDT-S5USB.dsl）"
  TS=$(date +%Y%m%d-%H%M%S)
  BK="$DIR/backup-$TS"; mkdir -p "$BK"; cp -p "$CFG" "$BK/config.plist"
  cp -p "$AML" "$DST" || die "复制 aml 失败"
  /usr/bin/python3 - "$CFG" <<'PY' || { cp -p "$BK/config.plist" "$CFG"; rm -f "$DST"; die "打补丁失败，已回滚"; }
import plistlib,sys
p=sys.argv[1]; c=plistlib.load(open(p,'rb')); a=c['ACPI']
add=a['Add']; pat=a['Patch']
if not any((e.get('Path') or '')=='SSDT-S5USB.aml' for e in add):
    e=dict(add[0]) if add else {}
    e.update({'Comment':'S5: clear XHCI PME enable for shutdown fix','Enabled':True,'Path':'SSDT-S5USB.aml'})
    for k in ('Path',): e[k]=e[k]
    add.append(e)
if not any((x.get('Comment') or '').startswith('FixShutdown: _PTS') for x in pat):
    b=dict(pat[0]) if pat else {}
    b.update({'Base':'','BaseSkip':0,'Comment':'FixShutdown: _PTS -> ZPTS','Count':1,'Enabled':True,
              'Find':b'_PTS','Limit':0,'Mask':b'','OemTableId':b'','Replace':b'ZPTS',
              'ReplaceMask':b'','TableLength':0,'TableSignature':b'DSDT'})
    pat.append(b)
plistlib.dump(c,open(p,'wb'))
PY
  plutil -lint "$CFG" >/dev/null || { cp -p "$BK/config.plist" "$CFG"; rm -f "$DST"; die "plutil 校验失败，已回滚"; }
  OCVBIN=$(pick_ocvalidate)
  if [ -n "$OCVBIN" ]; then
    OUT=$("$OCVBIN" "$CFG" 2>&1 | tail -3)
    echo "$OUT"
    case "$OUT" in *"No issues found"*) ;; *) cp -p "$BK/config.plist" "$CFG"; rm -f "$DST"; die "ocvalidate 报错，已回滚：$OUT";; esac
  fi
  echo "已安装：$DST"
  echo "已加 ACPI.Patch（_PTS -> ZPTS, DSDT, Count=1）与 ACPI.Add（SSDT-S5USB.aml）"
  echo "备份：$BK"
  echo "重启后请插着 USB 关机测试；不行就 sudo bash $0 rollback"
  ;;
*) die "用法：sudo bash $0 [install|rollback|status]" ;;
esac
