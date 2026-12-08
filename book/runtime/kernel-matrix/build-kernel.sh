#!/usr/bin/env bash
set -euo pipefail

# 用法：build-kernel.sh <4.19.325|6.6.163> <源码目录> <输出目录>
# 6.6+/7.x 开启原生 BTF；4.19.x 保留 DWARF，外部 BTF 由 build-external-btf.sh 生成。

VERSION=${1:?缺少内核版本}
SRC=${2:?缺少内核源码目录}
OUT=${3:?缺少输出目录}
JOBS=${JOBS:-$(nproc)}

test -d "$SRC" || { echo "源码目录不存在: $SRC" >&2; exit 1; }
command -v make >/dev/null || { echo '缺少 make' >&2; exit 1; }
command -v fakeroot >/dev/null || { echo '缺少 fakeroot，请安装 fakeroot' >&2; exit 1; }

mkdir -p "$OUT"
cd "$SRC"

make defconfig
for cfg in \
  BPF BPF_SYSCALL BPF_JIT BPF_EVENTS CGROUP_BPF \
  NET_CLS_BPF NET_ACT_BPF NET_SCH_INGRESS NET_SCH_CLSACT \
  NETFILTER_XT_TARGET_BPF VETH NET_NS TRACEPOINTS PERF_EVENTS \
  DEBUG_INFO NAMESPACES USER_NS VIRTIO VIRTIO_PCI VIRTIO_BLK VIRTIO_NET \
  EXT4_FS DEVTMPFS DEVTMPFS_MOUNT SERIAL_8250 SERIAL_8250_CONSOLE; do
  scripts/config --enable "CONFIG_${cfg}"
done

if [[ "$VERSION" != 4.* ]]; then
  scripts/config --enable CONFIG_DEBUG_INFO_BTF
  scripts/config --enable CONFIG_DEBUG_INFO_DWARF4
else
  scripts/config --disable CONFIG_DEBUG_INFO_BTF 2>/dev/null || true
fi

make olddefconfig
make -j"$JOBS" bzImage modules
cp -f arch/x86/boot/bzImage "$OUT/bzImage-${VERSION}"
cp -f System.map "$OUT/System.map-${VERSION}"
cp -f vmlinux "$OUT/vmlinux-${VERSION}"
echo "kernel image written under $OUT"
