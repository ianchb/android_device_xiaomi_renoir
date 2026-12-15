#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Regenerate the instruction ranges consumed by extract-files.py.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

assemble() {
    local name=$1
    arm-linux-gnueabi-as -o "$tmp/$name.o" "$name.s"
    arm-linux-gnueabi-ld -Ttext="$2" --defsym="$3" --entry="$4" \
        -o "$tmp/$name.elf" "$tmp/$name.o"
    arm-linux-gnueabi-objcopy -O binary "$tmp/$name.elf" "$tmp/$name.bin"
}

assemble cis_timing 0x47700 divide=0x271ed 0x47724
assemble iso_handoff 0x39d88 seq=0x39bc9 0x39d8b
# Leave original literal pools and intervening instructions intact.
dd if="$tmp/cis_timing.bin" of=cis_rounding.bin bs=1 skip=$((0x24)) count=$((0x76-0x24)) status=none
dd if="$tmp/cis_timing.bin" of=cis_offset.bin bs=1 skip=$((0xec)) count=$((0x128-0xec)) status=none
dd if="$tmp/iso_handoff.bin" of=iso_handoff.bin bs=1 skip=2 count=$((0x14c-2)) status=none
