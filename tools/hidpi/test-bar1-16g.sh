#!/usr/bin/env bash
# test-bar1-16g.sh —— 测试 16 GB BAR1（ResizeGpuBars=14 + ResizeAppleGpuBars=-1 + -nvrmkeepbar1）
# 目的：让 RTX 5070 12 GB 满足 BAR1 (16384 MB) >= VRAM (12231 MB)，触发与朋友 5060 8 GB 相同的 Static BAR1 路径。
# 同时顺手清理上轮已证伪的 nvregdwords=RMInstLoc=0x01000001 及 ESP 旧临时备份（1 次 sudo + 1 次重启）。
# 安全机制：
#   - 写入前校验 NVRAM.Delete 含 boot-args
#   - 备份干净基线到 ~/EFI-Backups/bar1-16g-<TS>/ 与 ESP EFI/OC/config.plist.before-bar1-16g（供 Windows 2 条命令恢复）
#   - 写后 plutil + 读回校验，失败自动回滚
# 用法：
#   bash tools/display-hidpi/test-bar1-16g.sh status
#   sudo bash tools/display-hidpi/test-bar1-16g.sh apply
#   bash tools/display-hidpi/test-bar1-16g.sh bench
#   sudo bash tools/display-hidpi/test-bar1-16g.sh rollback [备份目录]
#   sudo bash tools/display-hidpi/test-bar1-16g.sh cleanup
set -euo pipefail

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
ACTION="${1:-status}"
ESP_BAK_NAME="config.plist.before-bar1-16g"
OLD_PT_BAK="config.plist.before-pt-sysmem"

TARGET_USER="${SUDO_USER:-$(id -un)}"
REAL_HOME="$(dscl . -read "/Users/${TARGET_USER}" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
[ -n "${REAL_HOME}" ] || REAL_HOME="${HOME}"
BK_ROOT="${REAL_HOME}/EFI-Backups"
TS="$(date +%Y%m%d-%H%M%S)-$$"

ESP_DEV=""
ESP_MOUNT=""
ESP_MOUNTED_BY_US=0

say()  { printf '%s\n' "$*"; }
ok()   { printf '✔ %s\n' "$*"; }
warn() { printf '! %s\n' "$*"; }
die()  { printf '✘ %s\n' "$*" >&2; exit 1; }

need_root() {
  if [ "$(id -u)" != 0 ]; then
    die "需要 root：sudo bash ${SELF} $*"
  fi
}

cleanup_esp() {
  if [ "${ESP_MOUNTED_BY_US}" = 1 ] && [ -n "${ESP_DEV}" ]; then
    diskutil unmount "${ESP_DEV}" >/dev/null 2>&1 || true
  fi
}
trap cleanup_esp EXIT

detect_esp() {
  local rootdev phys p whole disk
  rootdev="$(df / | awk 'NR==2 {print $1}')"
  phys="$(diskutil info "${rootdev}" 2>/dev/null | awk -F': *' '/APFS Physical Store:/ {print $2}' || true)"
  if [ -z "${phys}" ]; then
    phys="$(diskutil info "${rootdev}" 2>/dev/null | awk -F': *' '/Part of Whole:/ {print $2}' || true)"
  fi
  [ -n "${phys}" ] || die "无法确定启动盘"
  whole="${phys}"
  while true; do
    p="$(diskutil info "${whole}" 2>/dev/null | awk -F': *' '/Part of Whole:/ {print $2}' || true)"
    [ -n "${p}" ] && [ "${p}" != "${whole}" ] || break
    whole="${p}"
  done
  disk="$(printf '%s' "${whole}" | sed 's/s[0-9][0-9]*$//')"
  printf '%ss1\n' "${disk}"
}

mount_esp() {
  ESP_DEV="$(detect_esp)"
  ESP_MOUNT="$(diskutil info "${ESP_DEV}" 2>/dev/null | awk -F': *' '/Mount Point:/ {print $2}' || true)"
  if [ -z "${ESP_MOUNT}" ] || [ ! -d "${ESP_MOUNT}/EFI/OC" ]; then
    if ! diskutil mount "${ESP_DEV}" >/dev/null 2>&1; then
      warn "ESP (${ESP_DEV}) 挂载失败，尝试修复脏标记..."
      diskutil repairVolume "${ESP_DEV}" >/dev/null 2>&1 || die "ESP 修复失败，请手动运行 diskutil repairVolume ${ESP_DEV}"
      diskutil mount "${ESP_DEV}" >/dev/null 2>&1 || die "修复后仍无法挂载 ${ESP_DEV}"
    fi
    ESP_MOUNTED_BY_US=1
    ESP_MOUNT="$(diskutil info "${ESP_DEV}" 2>/dev/null | awk -F': *' '/Mount Point:/ {print $2}' || true)"
  fi
  [ -n "${ESP_MOUNT}" ] && [ -f "${ESP_MOUNT}/EFI/OC/config.plist" ] || die "找不到 ${ESP_MOUNT:-<未挂载>}/EFI/OC/config.plist"
}

bootargs_now() {
  nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//' || true
}

status() {
  local ba
  ba="$(bootargs_now)"
  say "== 当前 boot-args (BAR1 相关) =="
  if printf '%s\n' "${ba}" | grep -q -e "-nvrmkeepbar1"; then
    ok "已含 -nvrmkeepbar1"
  else
    say "  未含 -nvrmkeepbar1"
  fi
  say "== 当前 BAR1 / VRAM =="
  ioreg -r -c IOPCIDevice -l 2>/dev/null | grep -E '"(nvrm-bar1-firmware-mb|nvrm-bar1-mb|nvrm-rebar|VRAM,totalMB)"' | sort -u || say "  （需在正常终端查看）"
  say "== 最近本地备份 =="
  ls -dt "${BK_ROOT}"/bar1-16g-* 2>/dev/null | head -3 || say "  （无）"
}

apply() {
  need_root apply
  mount_esp
  local oc_cfg="${ESP_MOUNT}/EFI/OC/config.plist"
  local esp_bak="${ESP_MOUNT}/EFI/OC/${ESP_BAK_NAME}"
  local old_pt="${ESP_MOUNT}/EFI/OC/${OLD_PT_BAK}"

  plutil -lint "${oc_cfg}" >/dev/null 2>&1 || die "修改前 config.plist 校验失败，已中止"

  # 若存在上一轮 RMInstLoc 留下的干净基线，先以其作为干净基线基准（不含 nvregdwords）
  local base_src="${oc_cfg}"
  if [ -f "${old_pt}" ] && plutil -lint "${old_pt}" >/dev/null 2>&1; then
    base_src="${old_pt}"
    ok "检测到上轮干净基线 ${OLD_PT_BAK}，将以此为还原基线并清除 RMInstLoc"
  fi

  # 校验 NVRAM.Delete 含 boot-args
  if ! python3 - "${base_src}" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
dels = d.get("NVRAM", {}).get("Delete", {}).get(guid, [])
if "boot-args" not in dels:
    raise SystemExit(1)
PY
  then
    die "安全检查未通过：config.plist 的 NVRAM.Delete 不含 boot-args，已中止"
  fi

  local bk="${BK_ROOT}/bar1-16g-${TS}"
  mkdir -p "${bk}"
  cp -p "${base_src}" "${bk}/config.plist"
  md5 -q "${bk}/config.plist" > "${bk}/config.plist.md5"
  bootargs_now > "${bk}/boot-args.txt"

  if [ ! -f "${esp_bak}" ]; then
    cp -p "${bk}/config.plist" "${esp_bak}"
  fi
  plutil -lint "${esp_bak}" >/dev/null 2>&1 || { rm -f "${esp_bak}"; die "ESP 备份校验失败，已中止"; }
  local m_bk m_esp
  m_bk="$(md5 -q "${bk}/config.plist")"
  m_esp="$(md5 -q "${esp_bak}")"
  ok "干净基线双备份完成:"
  say "  macOS 备份: ${bk}/config.plist (md5=${m_bk})"
  say "  ESP 备份:   EFI/OC/${ESP_BAK_NAME} (md5=${m_esp})"

  # 从干净基线出发写入 16 GB BAR1 配置
  cp -p "${bk}/config.plist" "${oc_cfg}"
  if ! python3 - "${oc_cfg}" <<'PY'
import plistlib, sys

p = sys.argv[1]
guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
d = plistlib.load(open(p, "rb"))

bq = d.setdefault("Booter", {}).setdefault("Quirks", {})
uq = d.setdefault("UEFI", {}).setdefault("Quirks", {})
bq["ResizeAppleGpuBars"] = -1
uq["ResizeGpuBars"] = 14

add = d.setdefault("NVRAM", {}).setdefault("Add", {}).setdefault(guid, {})
old = str(add.get("boot-args", "")).split()
out = [t for t in old if not t.startswith("nvregdwords=") and t != "-nvrmkeepbar1" and t != "-nvrmsmallbar"]
out.append("-nvrmkeepbar1")
new_str = " ".join(out)
add["boot-args"] = new_str

plistlib.dump(d, open(p, "wb"), sort_keys=False)

# 读回校验
d2 = plistlib.load(open(p, "rb"))
if d2["Booter"]["Quirks"]["ResizeAppleGpuBars"] != -1:
    raise SystemExit("读回校验失败: ResizeAppleGpuBars != -1")
if d2["UEFI"]["Quirks"]["ResizeGpuBars"] != 14:
    raise SystemExit("读回校验失败: ResizeGpuBars != 14")
got = str(d2["NVRAM"]["Add"][guid]["boot-args"]).split()
if "-nvrmkeepbar1" not in got or any(t.startswith("nvregdwords=") for t in got):
    raise SystemExit(f"读回校验失败: boot-args={got!r}")
PY
  then
    cp -p "${bk}/config.plist" "${oc_cfg}"
    die "config.plist 写入或读回校验失败，已自动回滚"
  fi

  if ! plutil -lint "${oc_cfg}" >/dev/null 2>&1; then
    cp -p "${bk}/config.plist" "${oc_cfg}"
    die "写后 plutil 校验失败，已自动回滚"
  fi

  if [ -f "${old_pt}" ]; then
    rm -f "${old_pt}"
    ok "已顺手清理上轮临时备份: EFI/OC/${OLD_PT_BAK}"
  fi
  ok "已写入: ResizeGpuBars=14, ResizeAppleGpuBars=-1, boot-args +'-nvrmkeepbar1'（已移除 RMInstLoc）"

  say ""
  say "=== 若卡在启动期/黑屏，进 Windows 2 条命令恢复（开机按 F9 选 Windows Boot Manager 绕开 OC）==="
  say "  (管理员 CMD)"
  say "  mountvol S: /S"
  say "  copy /Y S:\\EFI\\OC\\${ESP_BAK_NAME} S:\\EFI\\OC\\config.plist"
  say "=== 正常进桌面后 ==="
  say "  1) 跑核验与基准: bash ${SELF} bench"
  say "  2) 若无效回滚:   sudo bash ${SELF} rollback"
  say "  3) 若有效保留:   sudo bash ${SELF} cleanup"
  say "下一步重启生效: sudo shutdown -r now"
}

bench() {
  say "== BAR1 / Static BAR1 生效核验 =="
  ioreg -r -c IOPCIDevice -l 2>/dev/null | grep -E '"(nvrm-bar1-firmware-mb|nvrm-bar1-mb|nvrm-rebar|VRAM,totalMB)"' | sort -u || true
  /usr/bin/log show --last 15m --predicate 'sender == "NVRM" AND (eventMessage CONTAINS[c] "bar1" OR eventMessage CONTAINS[c] "static" OR eventMessage CONTAINS "scanout")' --style compact 2>/dev/null | tail -10 || true
  say "== 3200x2000 Private Texture alloc/free (基线 ~54ms | 朋友 5060 = 4.4ms) =="
  local src="/tmp/bar1-16g-bench-$$.m"
  local bin="/tmp/bar1-16g-bench-$$"
  cat <<'EOF' > "${src}"
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <mach/mach_time.h>
int main(void){@autoreleasepool{
  id<MTLDevice> d=MTLCreateSystemDefaultDevice();
  MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:3200 height:2000 mipmapped:NO];
  td.storageMode=MTLStorageModePrivate; td.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;
  {id<MTLTexture> w=[d newTextureWithDescriptor:td];(void)w;}
  mach_timebase_info_data_t tb; mach_timebase_info(&tb);
  for(int i=0;i<3;i++){
    uint64_t t0=mach_absolute_time(); id<MTLTexture> t=[d newTextureWithDescriptor:td];
    uint64_t t1=mach_absolute_time(); t=nil; uint64_t t2=mach_absolute_time();
    printf("  iter %d: alloc=%.2f ms free=%.2f ms (total=%.2f ms)\n",i,
      (double)(t1-t0)*tb.numer/tb.denom/1e6,(double)(t2-t1)*tb.numer/tb.denom/1e6,(double)(t2-t0)*tb.numer/tb.denom/1e6);
  }
}}
EOF
  clang -O2 -fobjc-arc "${src}" -framework Foundation -framework Metal -o "${bin}"
  "${bin}"
  rm -f "${src}" "${bin}"
}

rollback() {
  need_root rollback "${2:-}"
  mount_esp
  local oc_cfg="${ESP_MOUNT}/EFI/OC/config.plist"
  local esp_bak="${ESP_MOUNT}/EFI/OC/${ESP_BAK_NAME}"

  local src_plist=""
  local want_md5=""
  local dir="${2:-}"
  if [ -z "${dir}" ]; then
    dir="$(ls -dt "${BK_ROOT}"/bar1-16g-* 2>/dev/null | head -1 || true)"
  fi
  if [ -n "${dir}" ] && [ -f "${dir}/config.plist" ]; then
    src_plist="${dir}/config.plist"
    want_md5="$(cat "${dir}/config.plist.md5" 2>/dev/null || md5 -q "${src_plist}")"
  elif [ -f "${esp_bak}" ]; then
    src_plist="${esp_bak}"
    want_md5="$(md5 -q "${esp_bak}")"
  else
    die "找不到可用备份（${BK_ROOT}/bar1-16g-* 或 ESP ${ESP_BAK_NAME}）"
  fi

  plutil -lint "${src_plist}" >/dev/null 2>&1 || die "备份文件 plutil 校验失败: ${src_plist}"
  cp -p "${src_plist}" "${oc_cfg}"
  plutil -lint "${oc_cfg}" >/dev/null 2>&1 || die "还原后 config.plist 校验失败"

  local got_md5
  got_md5="$(md5 -q "${oc_cfg}")"
  [ "${want_md5}" = "${got_md5}" ] || die "还原后 md5 不一致 (${got_md5} != ${want_md5})"

  rm -f "${esp_bak}" "${ESP_MOUNT}/EFI/OC/${OLD_PT_BAK}"
  ok "已从 ${src_plist} 完整还原 config.plist（plutil + md5 校验通过，并清理 ESP 临时备份）"
  say "重启生效: sudo shutdown -r now"
}

cleanup() {
  need_root cleanup
  mount_esp
  local removed=0
  for f in "${ESP_MOUNT}/EFI/OC/${ESP_BAK_NAME}" "${ESP_MOUNT}/EFI/OC/${OLD_PT_BAK}"; do
    if [ -f "${f}" ]; then
      rm -f "${f}"
      ok "已清理 ESP 临时备份: $(basename "${f}")"
      removed=1
    fi
  done
  [ "${removed}" = 1 ] || say "ESP 上无临时备份文件"
}

case "${ACTION}" in
  status)   status ;;
  apply)    apply ;;
  bench)    bench ;;
  rollback) rollback "$@" ;;
  cleanup)  cleanup ;;
  *)        die "用法: sudo bash ${SELF} status|apply|bench|rollback [备份目录]|cleanup" ;;
esac
