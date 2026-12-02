#!/bin/bash
# Mount ESP and decode the FADT/DSDT copied from Ubuntu's /sys/firmware/acpi/tables.
set -u
ESP=/Volumes/SYSTEM
[ "$(id -u)" = 0 ] || { echo "please run with sudo: sudo bash $0"; exit 1; }
[ -d "$ESP/EFI/OC" ] || diskutil mount disk0s1 >/dev/null 2>&1 || true
ls -l "$ESP/acpi" 2>/dev/null || { echo "no $ESP/acpi"; exit 1; }

/usr/bin/python3 - "$ESP/acpi/FACP" <<'PY'
import sys, os, struct
p = sys.argv[1]
if not os.path.exists(p):
    print("missing FACP"); raise SystemExit(1)
b = open(p, 'rb').read()
u8  = lambda o: b[o]
u16 = lambda o: struct.unpack_from('<H', b, o)[0]
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
print("FACP len", len(b), "rev", u8(8))
print("DSDT           0x%X" % u32(0x28))
print("PM1a_EVT_BLK   0x%X" % u32(0x38))
print("PM1a_CNT_BLK   0x%X" % u32(0x40))
print("PM_TMR_BLK     0x%X" % u32(0x4C))
print("GPE0_BLK       0x%X  len %d" % (u32(0x50), u8(0x5C)))
print("GPE1_BLK       0x%X  len %d" % (u32(0x54), u8(0x5D)))
print("len: PM1_EVT %d PM1_CNT %d PM_TMR %d" % (u8(0x58), u8(0x59), u8(0x5B)))
if len(b) >= 0x74:
    f = u32(0x70)
    print("FLAGS          0x%X  HW_REDUCED_ACPI=%d  LOW_POWER_S0_IDLE_CAPABLE=%d"
          % (f, (f >> 20) & 1, (f >> 21) & 1))
PY

if [ -f "$ESP/acpi/DSDT" ]; then
  IASL=/Users/shang/Documents/deepseek-harness/default-workspace/acpica/acpica-unix-20260930/generate/unix/bin/iasl
  cp -f "$ESP/acpi/DSDT" /tmp/DSDT_linux.aml
  "$IASL" -d /tmp/DSDT_linux.aml -p /tmp/DSDT_linux >/dev/null 2>&1 || true
  echo "=== _S5 / GPE related names ==="
  grep -n -A 4 -E "Name \(_S5" /tmp/DSDT_linux.dsl 2>/dev/null | head -8
fi
