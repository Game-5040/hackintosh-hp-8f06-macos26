#!/bin/bash
# 编译 S5UsbKill.kext（不需要 Xcode，只需要 Command Line Tools）
set -euo pipefail
cd "$(dirname "$0")"

KDIR="$(xcrun --show-sdk-path)/System/Library/Frameworks/Kernel.framework/Headers"
OUT=S5UsbKill.kext
BIN=$OUT/Contents/MacOS/S5UsbKill

rm -rf build "$OUT"
mkdir -p build "$OUT/Contents/MacOS"

CFLAGS=(-std=c++11 -fapple-kext -DKERNEL -D__KERNEL__ -fno-rtti -fno-exceptions
        -fno-threadsafe-statics -O2 -w -target x86_64-apple-macos11.0 -I"$KDIR")

clang++ "${CFLAGS[@]}" -c S5UsbKill.cpp -o build/S5UsbKill.o
clang++ "${CFLAGS[@]}" -c kmod_info.cpp -o build/kmod_info.o

ld -r -o "$BIN" build/S5UsbKill.o build/kmod_info.o -kext
cp Info.plist "$OUT/Contents/Info.plist"

echo "== 产物 =="
ls -l "$BIN" | awk '{print "  size:", $5}'
file "$BIN" | sed 's/^/  /'

if ! nm -m "$BIN" 2>/dev/null | grep -q "(__DATA,__data) external _kmod_info"; then
    echo "!! 缺少 _kmod_info 符号，OpenCore 会拒绝注入" >&2
    exit 1
fi
echo "  _kmod_info: OK"

echo "== 未定义符号（应只有内核符号）=="
nm -u "$BIN" 2>/dev/null | sed 's/^/  /' | head -20
