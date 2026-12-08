#!/usr/bin/env bash
set -euo pipefail

if command -v virsh >/dev/null; then
  for name in ebpf-419 ebpf-66 ebpf-70; do
    if ! virsh domstate "$name" 2>/dev/null | grep -q running; then
      virsh start "$name"
    fi
    printf '%s: ' "$name"
    virsh domifaddr "$name" --source lease 2>/dev/null | awk 'NR>2 {print $4; exit}' || true
  done
else
  STATE_DIR=${STATE_DIR:-${XDG_CACHE_HOME:-/tmp}/ebpf-book-kernel-matrix}
  test -s "$STATE_DIR/ssh-ports" || { echo "缺少 $STATE_DIR/ssh-ports；先运行 create-vms.sh" >&2; exit 1; }
  cat "$STATE_DIR/ssh-ports"
fi
