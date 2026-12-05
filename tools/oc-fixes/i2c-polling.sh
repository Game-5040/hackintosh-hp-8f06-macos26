#!/usr/bin/env bash
# 控制 OpenCore config 里的 -vi2c-force-polling
#   触控板走 GPIO 中断（真·中断）比分时轮询顺滑；强制轮询会让指针一顿一顿。
#   status  看当前状态
#   off     移除该参数（改用中断）
#   on      恢复该参数（回到轮询）
set -u

ARG="-vi2c-force-polling"
ESP="/Volumes/SYSTEM"
CFG="$ESP/EFI/OC/config.plist"

die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

mount_esp() {
  [ -f "$CFG" ] && return 0
  say "ESP 未挂载，正在挂载 disk0s1 ……"
  diskutil mount disk0s1 >/dev/null 2>&1 || true
  [ -f "$CFG" ] || die "挂载失败：找不到 ${CFG}（请手动 sudo diskutil mount disk0s1）"
}

read_args() {
  V="$(/usr/libexec/PlistBuddy -c 'Print :NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82:boot-args' "$CFG" 2>/dev/null)"
  [ -n "${V:-}" ] || die "读不到 boot-args"
}

show() {
  mount_esp
  read_args
  say "当前 boot-args："
  say "  ${V}"
  case " ${V} " in
    *" ${ARG} "*) say "→ 含 ${ARG}：触控板用【轮询】" ;;
    *)            say "→ 不含 ${ARG}：触控板用【中断】" ;;
  esac
}

write_args() {  # $1 = new boot-args
  local new="$1" ts bak ocv out
  # refuse empty：new 为空说明上游解析失败（例如 grep 把 -vi2c... 当成选项），
  # 绝不能把 boot-args 清空写进 config，否则下次开机会丢 amfi/revpatch 等关键参数。
  [ -n "${new}" ] || die "新 boot-args 为空，拒绝写入（检查 ARG 解析）"
  ts="$(date +%Y%m%d-%H%M%S)"
  bak="${CFG}.bak-i2cpoll-${ts}-$$"
  cp "${CFG}" "${bak}" || die "备份失败"
  /usr/libexec/PlistBuddy -c "Set :NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82:boot-args ${new}" "${CFG}" \
    || { cp "${bak}" "${CFG}"; die "写入失败，已回滚"; }
  plutil -lint "${CFG}" >/dev/null || { cp "${bak}" "${CFG}"; die "plist 校验失败，已回滚"; }
  ocv="/Users/shang/Documents/deepseek-harness/default-workspace/oc-release/Utilities/ocvalidate/ocvalidate"
  if [ -x "${ocv}" ]; then
    out="$("${ocv}" "${CFG}" 2>&1)"
    case "${out}" in
      *"No issues found"*) say "ocvalidate: No issues found" ;;
      *) cp "${bak}" "${CFG}"; printf '%s\n' "${out}" | head -5; die "ocvalidate 报错，已回滚" ;;
    esac
  fi
  say "备份：${bak}"
  say "新 boot-args："
  say "  ${new}"
}

case "${1:-status}" in
  status|"") show ;;
  off)
    show
    case " ${V} " in
      *" ${ARG} "*) ;;
      *) say "已经是【中断】模式，无需改动"; exit 0 ;;
    esac
    new="$(printf '%s' "${V}" | tr ' ' '\n' | grep -vxF -e "${ARG}" | paste -sd' ' -)"
    write_args "${new}"
    say
    say "重启后触控板将走 GPIO 中断。若触控板完全不响应，运行："
    say "  sudo bash $0 on"
    ;;
  on)
    show
    case " ${V} " in
      *" ${ARG} "*) say "已经是【轮询】模式，无需改动"; exit 0 ;;
    esac
    write_args "${V} ${ARG}"
    say
    say "重启后恢复轮询。"
    ;;
  *) die "用法：$0 [status|off|on]" ;;
esac
