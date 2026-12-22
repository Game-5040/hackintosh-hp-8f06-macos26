#!/usr/bin/env bash
# restore-hidpi-bootargs.sh —— 恢复被 NullMoth/1401 重装清掉的 HiDPI 启动参数（nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1）
# 并核验 16 GB BAR1（ResizeGpuBars=14 / ResizeAppleGpuBars=-1 / -nvrmkeepbar1）与内屏 Display Override。
# 用法：
#   bash tools/display-hidpi/restore-hidpi-bootargs.sh status
#   sudo bash tools/display-hidpi/restore-hidpi-bootargs.sh apply
#   sudo bash tools/display-hidpi/restore-hidpi-bootargs.sh rollback [备份目录]
set -euo pipefail

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
ACTION="${1:-status}"
ESP_BAK_NAME="config.plist.before-hidpi-restore"
OVERRIDE_FILE="/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-9e5/DisplayProductID-cd1"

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
  local ba tok
  ba="$(bootargs_now)"
  say "== 当前运行 boot-args (HiDPI / BAR1 关键项) =="
  for tok in nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1 -nvrmkeepbar1; do
    if printf '%s\n' "${ba}" | grep -qw -- "${tok}"; then
      ok "已启用: ${tok}"
    else
      warn "缺失: ${tok}"
    fi
  done
  if printf '%s\n' "${ba}" | grep -qw -- "nvfbvrr=1"; then
    warn "检测到 nvfbvrr=1（240 Hz 内屏建议关闭以避免合成器冲突）"
  fi
  say "== 内屏 Display Override =="
  if [ -f "${OVERRIDE_FILE}" ] && plutil -lint "${OVERRIDE_FILE}" >/dev/null 2>&1; then
    ok "存在且合法: ${OVERRIDE_FILE}"
  else
    warn "缺失或损坏: ${OVERRIDE_FILE}"
  fi
  say "== 最近备份 =="
  ls -dt "${BK_ROOT}"/hidpi-bootargs-* 2>/dev/null | head -3 || say "  （无）"
}

ensure_override() {
  if [ -f "${OVERRIDE_FILE}" ] && plutil -lint "${OVERRIDE_FILE}" >/dev/null 2>&1; then
    ok "内屏 Display Override 已完好: ${OVERRIDE_FILE}"
    return 0
  fi
  mkdir -p "$(dirname "${OVERRIDE_FILE}")"
  python3 - "${OVERRIDE_FILE}" <<'PY'
import plistlib, struct, sys
backing = [(2560,1600),(2880,1800),(3200,2000),(3360,2100),(3456,2160),(3840,2400),(4096,2560)]
plist = {
    "DisplayProductID": 3281,
    "DisplayVendorID": 2533,
    "DisplayProductName": "HP OMEN 16 Built-in Retina Display",
    "scale-resolutions": [struct.pack(">III", w, h, 1) for w, h in backing],
}
with open(sys.argv[1], "wb") as f:
    plistlib.dump(plist, f)
PY
  plutil -lint "${OVERRIDE_FILE}" >/dev/null 2>&1 || die "Display Override 写入校验失败"
  ok "已补建内屏 Display Override: ${OVERRIDE_FILE}"
}

apply() {
  need_root apply
  mount_esp
  local oc_cfg="${ESP_MOUNT}/EFI/OC/config.plist"
  local esp_bak="${ESP_MOUNT}/EFI/OC/${ESP_BAK_NAME}"

  plutil -lint "${oc_cfg}" >/dev/null 2>&1 || die "修改前 config.plist 校验失败，已中止"

  if ! python3 - "${oc_cfg}" <<'PY'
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

  local bk="${BK_ROOT}/hidpi-bootargs-${TS}"
  mkdir -p "${bk}"
  cp -p "${oc_cfg}" "${bk}/config.plist"
  md5 -q "${bk}/config.plist" > "${bk}/config.plist.md5"
  bootargs_now > "${bk}/boot-args.txt"
  cp -p "${bk}/config.plist" "${esp_bak}"
  plutil -lint "${esp_bak}" >/dev/null 2>&1 || { rm -f "${esp_bak}"; die "ESP 备份校验失败，已中止"; }
  ok "已备份: ${bk}/config.plist (md5=$(cat "${bk}/config.plist.md5"))"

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
tokens = str(add.get("boot-args", "")).split()
# 移除旧值避免重复，并确保不带 nvfbvrr=1
drop_prefixes = ("nvfbhidpi=", "nvfbhdr=", "nvfbdsr=", "nvfbvrr=")
out = [t for t in tokens if not any(t.startswith(px) for px in drop_prefixes) and t != "-nvrmkeepbar1"]
out.extend(["nvfbhidpi=1", "nvfbhdr=1", "nvfbdsr=1", "-nvrmkeepbar1"])
add["boot-args"] = " ".join(out)

plistlib.dump(d, open(p, "wb"), sort_keys=False)

# 读回校验
d2 = plistlib.load(open(p, "rb"))
got = str(d2["NVRAM"]["Add"][guid]["boot-args"]).split()
for req in ("nvfbhidpi=1", "nvfbhdr=1", "nvfbdsr=1", "-nvrmkeepbar1"):
    if req not in got:
        raise SystemExit(f"读回校验失败: 缺少 {req}")
if any(t.startswith("nvfbvrr=") for t in got):
    raise SystemExit("读回校验失败: 仍残留 nvfbvrr")
if d2["UEFI"]["Quirks"]["ResizeGpuBars"] != 14 or d2["Booter"]["Quirks"]["ResizeAppleGpuBars"] != -1:
    raise SystemExit("读回校验失败: BAR1 Quirks 不一致")
print("已写入 boot-args:", " ".join(got))
PY
  then
    cp -p "${bk}/config.plist" "${oc_cfg}"
    die "config.plist 写入或读回校验失败，已自动回滚"
  fi

  if ! plutil -lint "${oc_cfg}" >/dev/null 2>&1; then
    cp -p "${bk}/config.plist" "${oc_cfg}"
    die "写后 plutil 校验失败，已自动回滚"
  fi

  ensure_override
  ok "HiDPI 启动参数（nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1）+ 16 GB BAR1 + Display Override 全部就绪"
  say "回滚命令: sudo bash ${SELF} rollback"
  say "重启生效: sudo shutdown -r now"
}

rollback() {
  need_root rollback "${2:-}"
  mount_esp
  local oc_cfg="${ESP_MOUNT}/EFI/OC/config.plist"
  local esp_bak="${ESP_MOUNT}/EFI/OC/${ESP_BAK_NAME}"

  local src_plist="" want_md5="" dir="${2:-}"
  if [ -z "${dir}" ]; then
    dir="$(ls -dt "${BK_ROOT}"/hidpi-bootargs-* 2>/dev/null | head -1 || true)"
  fi
  if [ -n "${dir}" ] && [ -f "${dir}/config.plist" ]; then
    src_plist="${dir}/config.plist"
    want_md5="$(cat "${dir}/config.plist.md5" 2>/dev/null || md5 -q "${src_plist}")"
  elif [ -f "${esp_bak}" ]; then
    src_plist="${esp_bak}"
    want_md5="$(md5 -q "${esp_bak}")"
  else
    die "找不到可用备份（${BK_ROOT}/hidpi-bootargs-* 或 ESP ${ESP_BAK_NAME}）"
  fi

  plutil -lint "${src_plist}" >/dev/null 2>&1 || die "备份校验失败: ${src_plist}"
  cp -p "${src_plist}" "${oc_cfg}"
  plutil -lint "${oc_cfg}" >/dev/null 2>&1 || die "还原后 config.plist 校验失败"
  local got_md5
  got_md5="$(md5 -q "${oc_cfg}")"
  [ "${want_md5}" = "${got_md5}" ] || die "还原后 md5 不一致 (${got_md5} != ${want_md5})"
  rm -f "${esp_bak}"
  ok "已完整还原 config.plist（来源: ${src_plist}，plutil + md5 通过）"
  say "重启生效: sudo shutdown -r now"
}

case "${ACTION}" in
  status)   status ;;
  apply)    apply ;;
  rollback) rollback "$@" ;;
  *)        die "用法: bash ${SELF} status | sudo bash ${SELF} apply|rollback [备份目录]" ;;
esac
