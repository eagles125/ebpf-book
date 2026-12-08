#!/usr/bin/env bash
set -euo pipefail

# 安全警告：这是特权容器。只在 disposable 测试主机运行，禁止挂载生产物理网卡。
# 容器共享宿主机内核；要测试不同内核，必须在对应内核的 VM/裸机上重复运行本脚本。

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd "$SCRIPT_DIR/../../.." && pwd -P)
IMAGE=${EBPF_RUNTIME_IMAGE:-ebpf-runtime:ubuntu24.04}
CONTAINER_NAME=${EBPF_RUNTIME_CONTAINER:-ebpf-runtime}

command -v docker >/dev/null 2>&1 || { echo 'FAIL: docker 不在 PATH'; exit 1; }
test -r /sys/kernel/btf/vmlinux || {
    echo 'FAIL: 宿主机缺少 /sys/kernel/btf/vmlinux；当前容器不能提供原生 BTF'
    exit 1
}
test -d /sys/fs/bpf || { echo 'FAIL: 宿主机缺少 /sys/fs/bpf'; exit 1; }

BPFTOOL_HOST=$(find -L /usr/lib/linux-tools -type f -name bpftool -executable -print -quit 2>/dev/null || true)
if [ -z "$BPFTOOL_HOST" ]; then
    BPFTOOL_HOST=$(command -v bpftool 2>/dev/null || true)
fi
test -n "$BPFTOOL_HOST" || {
    echo 'FAIL: 未找到与宿主机内核匹配的 bpftool'
    exit 1
}

if [ "${BUILD_IMAGE:-0}" = 1 ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build --tag "$IMAGE" "$SCRIPT_DIR"
fi

mounts=(
    --mount "type=bind,src=$REPO_ROOT,dst=/work/ai/ebpf-book"
    --mount "type=bind,src=$BPFTOOL_HOST,dst=/usr/local/bin/bpftool,readonly"
    --mount "type=bind,src=/sys/kernel/btf,dst=/sys/kernel/btf,readonly"
    --mount "type=bind,src=/sys/fs/bpf,dst=/sys/fs/bpf"
)

MODULE_CACHE=${GO_MODULE_CACHE:-${HOME:-}/go/pkg/mod}
if [ -d "$MODULE_CACHE" ]; then
    mounts+=(--mount "type=bind,src=$MODULE_CACHE,dst=/root/go/pkg/mod,readonly")
fi

exec docker run --rm -it \
    --name "$CONTAINER_NAME" \
    --privileged \
    --security-opt seccomp=unconfined \
    --security-opt apparmor=unconfined \
    --cgroupns=host \
    "${mounts[@]}" \
    "$IMAGE" bash
