#!/usr/bin/env bash
# fix-nvmtl-icons.sh —— 修复独显直连（NullMoth 3.4.1 / NVMTLDriver）下 macOS 26 应用图标大面积消失/空白
# 根因（实测已验证）：
#   nvrm610.conf 中的 NVMTL_FC_SPEC=1（Vulkan Specialization Constants 路径）与 macOS 26 RenderBox
#   函数常量着色器不兼容，且与 NVMTL_FC_SPEC=0 共用 .fc1.sha256-*.spv 磁盘缓存键；
#   一旦清掉旧图标缓存，iconservicesagent 在 NVMTL_FC_SPEC=1 下重渲染会生成 380 个坏 .fc1 着色器
#   并把全部静态 App 图标渲染为全透明（nzA=0, nzRGB=0）写入 com.apple.iconservices.store。
# 修复：将 NVMTL_FC_SPEC 设为 0、清理被污染的 .fc1 / Mesa / IconServices / Dock 缓存并重启相关进程（免重启）。
# 用法：
#   bash tools/hidpi/fix-nvmtl-icons.sh status
#   sudo bash tools/hidpi/fix-nvmtl-icons.sh apply
#   sudo bash tools/hidpi/fix-nvmtl-icons.sh rollback
set -euo pipefail

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
CONF="/Library/GPUBundles/nvmtl/nvrm610.conf"
TARGET_USER="${SUDO_USER:-$(id -un)}"
REAL_HOME="$(dscl . -read "/Users/${TARGET_USER}" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
[ -n "${REAL_HOME}" ] || REAL_HOME="${HOME}"
BK_ROOT="${REAL_HOME}/EFI-Backups"
TS="$(date +%Y%m%d-%H%M%S)"
ACTION="${1:-status}"

say() { printf '%s\n' "$*"; }
ok()  { printf '✔ %s\n' "$*"; }
die() { printf '✘ %s\n' "$*" >&2; exit 1; }

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    die "需要 root 权限：sudo bash ${SELF} $*"
  fi
}

probe_icons() {
  local run_cmd=(swift -)
  if [ "$(id -u)" -eq 0 ] && [ "${TARGET_USER}" != "root" ]; then
    run_cmd=(sudo -u "${TARGET_USER}" swift -)
  fi
  "${run_cmd[@]}" <<'SWIFT' 2>/dev/null || echo "  (图标实时探测未能执行)"
import AppKit

let apps = [
    "/System/Applications/Books.app",
    "/System/Applications/Weather.app",
    "/System/Applications/Notes.app",
    "/Applications/Safari.app",
    "/System/Applications/Utilities/Terminal.app",
    "/Applications/Antigravity.app",
]
let sz = 128
var okCount = 0
for p in apps {
    guard FileManager.default.fileExists(atPath: p) else { continue }
    let img = NSWorkspace.shared.icon(forFile: p)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: sz, pixelsHigh: sz,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: sz * 4, bitsPerPixel: 32
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: sz, height: sz), from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()
    let ptr = rep.bitmapData!
    let count = sz * sz * 4
    let buf = UnsafeBufferPointer(start: ptr, count: count)
    var nzA = 0, col = 0
    for i in stride(from: 0, to: count, by: 4) {
        if buf[i + 3] > 0 { nzA += 1 }
        if abs(Int(buf[i]) - Int(buf[i + 1])) > 20 || abs(Int(buf[i + 1]) - Int(buf[i + 2])) > 20 { col += 1 }
    }
    let pass = nzA > 4000
    if pass { okCount += 1 }
    let name = (p as NSString).lastPathComponent.padding(toLength: 16, withPad: " ", startingAt: 0)
    let state = pass ? "OK" : "EMPTY"
    print("  \(name) nzA=\(nzA)/\(sz * sz) col=\(col) \(state)")
}
print("  汇总: \(okCount)/\(apps.count) 正常")
SWIFT
}

clear_poisoned_caches() {
  # 1. 清理系统与用户 IconServices / Dock 脏图标缓存
  rm -rf /Library/Caches/com.apple.iconservices.store 2>/dev/null || true
  find /private/var/folders -maxdepth 4 -name "com.apple.iconservices" -type d -exec rm -rf {} + 2>/dev/null || true
  find /private/var/folders -maxdepth 4 -name "com.apple.iconservicesagent" -type d -exec rm -rf {} + 2>/dev/null || true
  find /private/var/folders -maxdepth 4 -name "com.apple.dock.iconcache" -type f -delete 2>/dev/null || true
  # 2. 清理被 NVMTL_FC_SPEC=1 污染的 .fc1 着色器缓存与 Mesa 管线缓存
  if [ -d "${REAL_HOME}/Library/Caches/nvmtl/spvcache" ]; then
    find "${REAL_HOME}/Library/Caches/nvmtl/spvcache" -maxdepth 1 -name "*.fc1.*.spv" -type f -delete 2>/dev/null || true
  fi
  rm -rf "${REAL_HOME}/.cache/mesa_shader_cache" 2>/dev/null || true
  # 3. 重启图标服务与桌面/启动台，使新配置免重启立即生效
  killall -9 iconservicesd iconservicesagent Spotlight Dock 2>/dev/null || true
  sleep 2
}

status() {
  say "=== 独显 NullMoth 图标修复状态 ==="
  if [ -f "${CONF}" ]; then
    local val
    val="$(grep -E -- '^NVMTL_FC_SPEC=' "${CONF}" | tail -n 1 || echo 'NVMTL_FC_SPEC=(未设置)')"
    say "  配置 (${CONF}): ${val}"
  else
    say "  配置 (${CONF}): 不存在"
  fi
  local fc1_cnt
  fc1_cnt="$(find "${REAL_HOME}/Library/Caches/nvmtl/spvcache" -maxdepth 1 -name "*.fc1.*.spv" 2>/dev/null | wc -l | tr -d ' ' || echo 0)"
  say "  用户 spvcache .fc1 文件数: ${fc1_cnt}"
  local bk_latest
  bk_latest="$(ls -dt "${BK_ROOT}"/nvmtl-icons-* 2>/dev/null | head -n 1 || true)"
  say "  最近备份: ${bk_latest:-无}"
  say "=== 实时图标抽检 (128x128) ==="
  probe_icons
}

apply() {
  need_root apply
  [ -f "${CONF}" ] || die "找不到 ${CONF}"
  local bk="${BK_ROOT}/nvmtl-icons-${TS}"
  mkdir -p "${bk}"
  cp -p "${CONF}" "${bk}/nvrm610.conf"
  local bk_md5
  bk_md5="$(md5 -q "${bk}/nvrm610.conf")"
  ok "已备份配置: ${bk}/nvrm610.conf (md5=${bk_md5:0:12})"

  if ! python3 - "${CONF}" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
out = []
found = False
for l in lines:
    s = l.strip()
    if s and not s.startswith("#") and "=" in s and s.split("=", 1)[0].strip() == "NVMTL_FC_SPEC":
        out.append("NVMTL_FC_SPEC=0")
        found = True
    else:
        out.append(l)
if not found:
    out.append("NVMTL_FC_SPEC=0")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    if "=" not in s:
        raise SystemExit(f"非法行: {s!r}")
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
if actual.get("NVMTL_FC_SPEC") != "0":
    raise SystemExit(f"读回不匹配: NVMTL_FC_SPEC={actual.get('NVMTL_FC_SPEC')!r}")
PY
  then
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
    die "写入或读回校验失败，已自动回滚 ${CONF}"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "已设置 NVMTL_FC_SPEC=0 并读回校验通过"

  clear_poisoned_caches
  ok "已清理脏图标缓存与 .fc1 / Mesa 着色器缓存，并重启 iconservicesd / iconservicesagent / Spotlight / Dock"

  say "=== 修复后实时图标验收 (128x128) ==="
  probe_icons
}

rollback() {
  need_root rollback
  local last
  last="$(ls -dt "${BK_ROOT}"/nvmtl-icons-* 2>/dev/null | head -n 1 || true)"
  [ -n "${last}" ] && [ -f "${last}/nvrm610.conf" ] || die "找不到可回滚的备份 (${BK_ROOT}/nvmtl-icons-*)"
  local want_md5 got_md5
  want_md5="$(md5 -q "${last}/nvrm610.conf")"
  cp -p "${last}/nvrm610.conf" "${CONF}"
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  got_md5="$(md5 -q "${CONF}")"
  [ "${want_md5}" = "${got_md5}" ] || die "回滚后 md5 不一致 (${got_md5} != ${want_md5})"
  ok "已回滚 ${CONF} (md5=${got_md5:0:12})"
  clear_poisoned_caches
  ok "已清理缓存并重启图标服务"
}

case "${ACTION}" in
  status)   status ;;
  apply)    apply ;;
  rollback) rollback ;;
  *)        die "用法: bash ${SELF} status | sudo bash ${SELF} apply | sudo bash ${SELF} rollback" ;;
esac
