#!/usr/bin/env bash
set -euo pipefail

# 创建三台 Ubuntu cloud-image VM；内核安装由 README 的下一步完成。
# 需要宿主机具备 libvirt/virt-install、xorriso、qemu-img 和默认 NAT 网络。

STATE_DIR=${STATE_DIR:-${XDG_CACHE_HOME:-/tmp}/ebpf-book-kernel-matrix}
BASE="$STATE_DIR/ubuntu-24.04-base.img"
IMAGE_URL=${IMAGE_URL:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img}
SSH_KEY=${SSH_KEY:-${HOME}/.ssh/id_ed25519}
SSH_PUB=${SSH_KEY}.pub

for cmd in qemu-system-x86_64 qemu-img xorriso curl ssh-keygen; do
  command -v "$cmd" >/dev/null || { echo "缺少 $cmd；请安装 qemu-system-x86 qemu-utils xorriso" >&2; exit 1; }
done
USE_LIBVIRT=0
if command -v virt-install >/dev/null && command -v virsh >/dev/null; then
  USE_LIBVIRT=1
fi
test -f "$SSH_PUB" || { echo "缺少 SSH 公钥: $SSH_PUB" >&2; exit 1; }

mkdir -p "$STATE_DIR"
if [ ! -f "$BASE" ]; then
  curl --fail --location --retry 3 --output "$BASE" "$IMAGE_URL"
fi

for name in ebpf-419 ebpf-66 ebpf-70; do
  disk="$STATE_DIR/$name.qcow2"
  seed_dir="$STATE_DIR/$name-seed"
  seed="$STATE_DIR/$name-seed.iso"
  if [ "$USE_LIBVIRT" -eq 1 ] && virsh dominfo "$name" >/dev/null 2>&1; then
    echo "已存在 VM: $name，跳过"
    continue
  fi
  if [ "$USE_LIBVIRT" -eq 0 ] && [ -f "$STATE_DIR/$name.pid" ] && kill -0 "$(cat "$STATE_DIR/$name.pid")" 2>/dev/null; then
    echo "已存在 QEMU VM: $name，跳过"
    continue
  fi

  qemu-img create -f qcow2 -F qcow2 -b "$BASE" "$disk" 40G
  mkdir -p "$seed_dir"
  cat > "$seed_dir/meta-data" <<EOF
instance-id: $name
local-hostname: $name
EOF
  cat > "$seed_dir/user-data" <<EOF
#cloud-config
users:
  - name: ebpf
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: [sudo, adm, kvm, libvirt]
    shell: /bin/bash
    ssh_authorized_keys:
      - $(cat "$SSH_PUB")
package_update: true
packages:
  - openssh-server
  - git
  - curl
EOF
  xorriso -as mkisofs -quiet -volid cidata -joliet -rock \
    -o "$seed" "$seed_dir/user-data" "$seed_dir/meta-data"

  if [ "$USE_LIBVIRT" -eq 1 ]; then
    virt-install \
      --name "$name" --memory 8192 --vcpus 4 --osinfo generic --import \
      --disk "path=$disk,bus=virtio" --disk "path=$seed,device=cdrom" \
      --network network=default,model=virtio --graphics none \
      --console pty,target_type=serial --noautoconsole
  else
    case "$name" in
      ebpf-419) port=22019 ;;
      ebpf-66) port=22066 ;;
      ebpf-70) port=22070 ;;
    esac
    qemu-system-x86_64 \
      -enable-kvm -machine q35 -cpu host -m 8192 -smp 4 \
      -drive "if=virtio,format=qcow2,file=$disk" \
      -drive "if=virtio,media=cdrom,readonly=on,file=$seed" \
      -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$port-:22" \
      -device virtio-net-pci,netdev=net0 \
      -serial "file:$STATE_DIR/$name.console.log" \
      -daemonize -pidfile "$STATE_DIR/$name.pid"
    printf '%s %s\n' "$name" "$port" >> "$STATE_DIR/ssh-ports"
  fi
done

if [ "$USE_LIBVIRT" -eq 1 ]; then
  echo "三台 VM 已创建。用 virsh domifaddr ebpf-419|ebpf-66|ebpf-70 获取地址。"
else
  echo "三台 QEMU VM 已创建。SSH 端口记录在 $STATE_DIR/ssh-ports。"
fi
