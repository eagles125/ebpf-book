#!/usr/bin/env bash
set -euo pipefail

# 4.19.x 实验路径：从带 DWARF 的 vmlinux 生成外部 BTF 与 vmlinux.h。
# 这不会把 BTF 注册为 /sys/kernel/btf/vmlinux，也不能启用依赖内核实际 BTF 的功能。

VMLINUX=${1:?用法: build-external-btf.sh <vmlinux> <output-dir>}
OUT=${2:?用法: build-external-btf.sh <vmlinux> <output-dir>}
BPFTool=${BPFTool:-$(command -v bpftool || true)}

test -f "$VMLINUX" || { echo "vmlinux 不存在: $VMLINUX" >&2; exit 1; }
command -v pahole >/dev/null || { echo '缺少 pahole/dwarves' >&2; exit 1; }
test -n "$BPFTool" || { echo '缺少 bpftool' >&2; exit 1; }

mkdir -p "$OUT"
cp -f "$VMLINUX" "$OUT/vmlinux-with-btf"
pahole -J "$OUT/vmlinux-with-btf"
"$BPFTool" btf dump file "$OUT/vmlinux-with-btf" format raw > "$OUT/vmlinux.btf.raw"
"$BPFTool" btf dump file "$OUT/vmlinux-with-btf" format c > "$OUT/vmlinux.h"
echo "external BTF: $OUT/vmlinux.btf.raw"
echo "CO-RE header: $OUT/vmlinux.h"
