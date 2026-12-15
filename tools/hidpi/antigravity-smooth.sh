#!/usr/bin/env bash
# antigravity-smooth.sh —— 持久化 Antigravity 防显存风暴启动器（不动本体签名，兼容自动更新）
# 原理：通过 ~/Applications/Antigravity Smooth.app 调用系统原生 open -a /Applications/Antigravity.app，
#       传入 NVMTL_PROCESS_ENV=1 NVRM_EVENT_WAIT=1 与
#       --disable-gpu-memory-buffer-compositor-resources --disable-zero-copy，
#       避免 Electron/Chromium 每帧重建 11.5 MB (0xb80000) IOSurface 触发内核映射风暴。
# 用法：
#   bash tools/display-hidpi/antigravity-smooth.sh install   # 构建、签名并安装到 ~/Applications/
#   bash tools/display-hidpi/antigravity-smooth.sh status    # 查看安装状态与当前运行参数
#   bash tools/display-hidpi/antigravity-smooth.sh run       # 立即以防风暴参数启动 Antigravity
#   bash tools/display-hidpi/antigravity-smooth.sh rollback  # 卸载启动器（不动 Antigravity 本体）
#   bash tools/display-hidpi/antigravity-smooth.sh build     # 仅在工作区 build/ 下构建与自检
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
NAME="Antigravity Smooth"
BID="com.shang.antigravity-smooth"
TARGET_APP="/Applications/Antigravity.app"
ICON_SRC="${TARGET_APP}/Contents/Resources/icon.icns"
ASSETS_SRC="${TARGET_APP}/Contents/Resources/Assets.car"
STAGE_APP="${HERE}/build/${NAME}.app"
DEST_DIR="${HOME}/Applications"
DEST_APP="${DEST_DIR}/${NAME}.app"
BK_ROOT="${HOME}/EFI-Backups"
TS="$(date +%Y%m%d-%H%M%S)"
CMD="${1:-install}"

say() { printf '%s\n' "$*"; }

build_bundle() {
  [ -d "${TARGET_APP}" ] || { say "✘ 找不到 ${TARGET_APP}"; exit 1; }
  command -v clang >/dev/null 2>&1 || { say "✘ 找不到 clang，请先安装 Command Line Tools"; exit 1; }

  local src
  src="$(mktemp /tmp/ag-smooth.XXXXXX.c)"
  cat > "${src}" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    const char *base[] = {
        "/usr/bin/open",
        "-a", "/Applications/Antigravity.app",
        "--env", "NVMTL_PROCESS_ENV=1",
        "--env", "NVRM_EVENT_WAIT=1",
        "--args",
        "--remote-debugging-port=58321",
        "--disable-gpu-memory-buffer-compositor-resources",
        "--disable-zero-copy",
    };
    const int nbase = (int)(sizeof(base) / sizeof(base[0]));
    const char *args[(sizeof(base) / sizeof(base[0])) + 65];
    int k = 0;
    for (int i = 0; i < nbase; i++) args[k++] = base[i];
    for (int i = 1; i < argc && k < nbase + 64; i++) {
        if (strncmp(argv[i], "-psn_", 5) == 0) continue;
        args[k++] = argv[i];
    }
    args[k] = NULL;
    execv("/usr/bin/open", (char *const *)args);
    perror("execv /usr/bin/open");
    return 1;
}
C

  rm -rf "${STAGE_APP}"
  mkdir -p "${STAGE_APP}/Contents/MacOS" "${STAGE_APP}/Contents/Resources"
  clang -O2 -Wall -Wextra -o "${STAGE_APP}/Contents/MacOS/launcher" "${src}"
  rm -f "${src}"

  if [ -f "${ICON_SRC}" ]; then
    cp -p "${ICON_SRC}" "${STAGE_APP}/Contents/Resources/icon.icns"
  fi
  if [ -f "${ASSETS_SRC}" ]; then
    cp -p "${ASSETS_SRC}" "${STAGE_APP}/Contents/Resources/Assets.car"
  fi

  cat > "${STAGE_APP}/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>launcher</string>
<key>CFBundleIdentifier</key><string>${BID}</string>
<key>CFBundleName</key><string>${NAME}</string>
<key>CFBundleDisplayName</key><string>${NAME}</string>
<key>CFBundleIconFile</key><string>icon.icns</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL

  # 写后立刻校验 plist + Mach-O + 自签
  plutil -lint "${STAGE_APP}/Contents/Info.plist" >/dev/null
  [ -x "${STAGE_APP}/Contents/MacOS/launcher" ]
  strings "${STAGE_APP}/Contents/MacOS/launcher" | grep -q -- '--disable-zero-copy'
  codesign --force --sign - --identifier "${BID}" "${STAGE_APP}" >/dev/null 2>&1
  codesign --verify --strict "${STAGE_APP}" >/dev/null 2>&1
  say "✔ 构建与自检通过：${STAGE_APP} ($(stat -f %z "${STAGE_APP}/Contents/MacOS/launcher") 字节)"
}

install_app() {
  build_bundle
  mkdir -p "${DEST_DIR}" "${BK_ROOT}"
  local bk=""
  if [ -d "${DEST_APP}" ]; then
    bk="${BK_ROOT}/antigravity-smooth-${TS}/${NAME}.app"
    mkdir -p "$(dirname "${bk}")"
    mv "${DEST_APP}" "${bk}"
    say "备份旧启动器：${bk}"
  fi
  # 顺便清理旧版留在 ~/Applications 里的 .bak，避免启动台出现重复图标
  rm -rf "${DEST_DIR}/${NAME}.app.bak-"*

  if ! cp -R "${STAGE_APP}" "${DEST_APP}" || \
     ! plutil -lint "${DEST_APP}/Contents/Info.plist" >/dev/null || \
     ! codesign --verify --strict "${DEST_APP}" >/dev/null 2>&1; then
    say "✘ 安装或校验失败，自动回滚"
    rm -rf "${DEST_APP}"
    if [ -n "${bk}" ] && [ -d "${bk}" ]; then
      mv "${bk}" "${DEST_APP}"
    fi
    exit 1
  fi

  touch "${DEST_APP}"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${DEST_APP}" >/dev/null 2>&1 || true
  rm -rf "${HERE}/build"
  say "✔ 已安装并验证：${DEST_APP}"
  say "  参数：NVMTL_PROCESS_ENV=1 NVRM_EVENT_WAIT=1 + --remote-debugging-port=58321 --disable-gpu-memory-buffer-compositor-resources --disable-zero-copy"
  say "  用法：先 ⌘Q 退出当前 Antigravity，再从 访达 ~/Applications / Spotlight 打开「${NAME}」（可拖到程序坞替换原图标）。"
  say "  回滚：bash ${HERE}/antigravity-smooth.sh rollback"
}

run_now() {
  [ -d "${TARGET_APP}" ] || { say "✘ 找不到 ${TARGET_APP}"; exit 1; }
  /usr/bin/open -a "${TARGET_APP}" \
    --env NVMTL_PROCESS_ENV=1 \
    --env NVRM_EVENT_WAIT=1 \
    --args \
    --remote-debugging-port=58321 \
    --disable-gpu-memory-buffer-compositor-resources \
    --disable-zero-copy
  say "✔ 已通过 open -a 启动 Antigravity（若旧实例未 ⌘Q 退出，请先退出再运行一次）"
}

status() {
  say "== 启动器状态 =="
  if [ -d "${DEST_APP}" ]; then
    local sig="无效"
    codesign --verify --strict "${DEST_APP}" >/dev/null 2>&1 && sig="有效"
    say "  已安装：${DEST_APP}（签名：${sig}）"
  else
    say "  未安装（目标：${DEST_APP}）"
  fi
  say "== Antigravity 本体 =="
  [ -d "${TARGET_APP}" ] && say "  正常：${TARGET_APP}" || say "  ✘ 缺失：${TARGET_APP}"
  say "== 当前运行进程 =="
  local line
  line="$(ps -axo pid,pcpu,command 2>/dev/null | grep -F '/Applications/Antigravity.app/Contents/MacOS/Antigravity' | grep -v grep | head -1 || true)"
  if [ -z "${line}" ]; then
    say "  未运行"
  elif printf '%s\n' "${line}" | grep -q -- '--disable-zero-copy'; then
    say "  ✔ 运行中（已启用防风暴参数）：${line:0:110}"
  else
    say "  ⚠ 运行中（未启用防风暴参数，请 ⌘Q 后用「${NAME}」启动）：${line:0:100}"
  fi
}

rollback() {
  local removed=0
  if [ -d "${DEST_APP}" ]; then
    rm -rf "${DEST_APP}"
    removed=1
  fi
  rm -rf "${HERE}/build"
  local last_bk
  last_bk="$(ls -dt "${BK_ROOT}"/antigravity-smooth-*/"${NAME}.app" 2>/dev/null | head -1 || true)"
  if [ -n "${last_bk}" ] && [ -d "${last_bk}" ]; then
    mv "${last_bk}" "${DEST_APP}"
    say "✔ 已恢复上一版备份：${last_bk} -> ${DEST_APP}"
  elif [ "${removed}" -eq 1 ]; then
    say "✔ 已卸载：${DEST_APP}（Antigravity 本体未改动）"
  else
    say "无需回滚：${DEST_APP} 本来就不存在"
  fi
}

case "${CMD}" in
  build)    build_bundle ;;
  install)  install_app ;;
  run)      run_now ;;
  status)   status ;;
  rollback) rollback ;;
  *) say "用法: bash ${HERE}/antigravity-smooth.sh [install|status|run|rollback|build]"; exit 2 ;;
esac
