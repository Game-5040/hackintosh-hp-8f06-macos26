#!/bin/bash
# Remove USB wake capability from XHC0/XHC1 (GPE 0x19) and XHC2 (GPE 0x1A) by
# rewriting their _PRW return package's lowest-wake-state argument 3 -> 0.
set -u
ESP=/Volumes/SYSTEM
CFG="$ESP/EFI/OC/config.plist"
OCV="/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate"
DIR="$(cd "$(dirname "$0")" && pwd)"
cmd="${1:-install}"
die(){ echo "错误：$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "需要 sudo：sudo bash $0 $cmd"
[ -d "$ESP/EFI/OC" ] || { diskutil mount disk0s1 >/dev/null 2>&1 || true; }
[ -d "$ESP/EFI/OC" ] || die "ESP 没挂上"

case "$cmd" in
install)
  TS=$(date +%Y%m%d-%H%M%S); BK="$DIR/backup-prw-$TS"; mkdir -p "$BK"; cp -p "$CFG" "$BK/config.plist"
  /usr/bin/python3 - "$CFG" <<'PY' || { cp -p "$BK/config.plist" "$CFG"; die "打补丁失败，已回滚"; }
import plistlib,sys
p=sys.argv[1]; c=plistlib.load(open(p,'rb')); pat=c['ACPI']['Patch']
def add(comment, f, r, count):
    if any((x.get('Comment') or '').startswith(comment) for x in pat): return
    b=dict(pat[0])
    b.update({'Base':'','BaseSkip':0,'Comment':comment,'Count':count,'Enabled':True,
              'Find':f,'Limit':0,'Mask':b'','OemTableId':b'','Replace':r,
              'ReplaceMask':b'','TableLength':0,'TableSignature':b'DSDT'})
    pat.append(b)
add('FixShutdown: XHC0/XHC1 _PRW wake 3 -> 0', bytes.fromhex('475052570a190a03'), bytes.fromhex('475052570a190a00'), 2)
add('FixShutdown: XHC2 _PRW wake 3 -> 0',      bytes.fromhex('475052570a1a0a03'), bytes.fromhex('475052570a1a0a00'), 1)
add('FixShutdown: GP17 bridge _PRW wake 4 -> 0', bytes.fromhex('475052570a190a04'), bytes.fromhex('475052570a190a00'), 1)
plistlib.dump(c,open(p,'wb'))
print("Patch 条数:", len(pat))
PY
  plutil -lint "$CFG" >/dev/null || { cp -p "$BK/config.plist" "$CFG"; die "plutil 失败，已回滚"; }
  OUT=$("$OCV" "$CFG" 2>&1 | tail -2); echo "$OUT"
  case "$OUT" in *"No issues found"*) ;; *) cp -p "$BK/config.plist" "$CFG"; die "ocvalidate 报错，已回滚：$OUT";; esac
  echo "已禁用 XHC0/XHC1/XHC2 的 USB 唤醒（_PRW 唤醒等级 3 -> 0）。备份：$BK"
  echo "回滚：sudo bash $0 rollback"
  ;;
rollback)
  BK=$(ls -dt "$DIR"/backup-prw-* 2>/dev/null | head -1); [ -n "$BK" ] || die "没有 backup-prw-*"
  cp -p "$BK/config.plist" "$CFG" && echo "已还原：$BK/config.plist"
  ;;
*) die "用法：sudo bash $0 [install|rollback]" ;;
esac
