#!/usr/bin/env bash
set -euo pipefail

# 用法：boot-kernel.sh <vm-name> <bzImage> <ssh-port> <disk> <seed-iso>
# 直接用 QEMU 启动目标内核，避免依赖宿主机安装 kernel deb。

NAME=${1:?缺少 VM 名称}
KERNEL=${2:?缺少 bzImage}
PORT=${3:?缺少 SSH 端口}
DISK=${4:?缺少 VM 磁盘}
SEED=${5:?缺少 cloud-init seed ISO}
STATE_DIR=${STATE_DIR:-${XDG_CACHE_HOME:-/tmp}/ebpf-book-kernel-matrix}

test -x "$(command -v qemu-system-x86_64)" || { echo '缺少 qemu-system-x86_64' >&2; exit 1; }
test -r "$KERNEL" || { echo "bzImage 不存在: $KERNEL" >&2; exit 1; }
test -r "$DISK" || { echo "磁盘不存在: $DISK" >&2; exit 1; }
test -r "$SEED" || { echo "seed ISO 不存在: $SEED" >&2; exit 1; }
mkdir -p "$STATE_DIR"

if [ -f "$STATE_DIR/$NAME.pid" ] && kill -0 "$(cat "$STATE_DIR/$NAME.pid")" 2>/dev/null; then
  echo "$NAME 已在运行，PID=$(cat "$STATE_DIR/$NAME.pid")"
  exit 0
fi

qemu-system-x86_64 \
  -enable-kvm -machine q35 -cpu host -m 8192 -smp 4 \
  -kernel "$KERNEL" \
  -append 'root=/dev/vda1 rw console=ttyS0 systemd.unit=multi-user.target' \
  -drive "if=virtio,format=qcow2,file=$DISK" \
  -drive "if=virtio,media=cdrom,readonly=on,file=$SEED" \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$PORT-:22" \
  -device virtio-net-pci,netdev=net0 \
  -serial "file:$STATE_DIR/$NAME.console.log" \
  -daemonize -pidfile "$STATE_DIR/$NAME.pid"

echo "$NAME started; SSH: ssh -p $PORT ebpf@127.0.0.1"
