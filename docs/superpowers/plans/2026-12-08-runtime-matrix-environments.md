# Runtime Matrix Environments Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在仓库中提供可重复的用户态容器与 4.19.x/6.6/7.x 内核实验环境搭建脚本，并把真实执行步骤和 4.19 外部 BTF/CO-RE 边界写入环境章节。

**Architecture:** Docker 镜像固定 Ubuntu 24.04 用户态依赖；每个目标内核运行在独立 KVM/QEMU 虚拟机中，容器共享该虚拟机内核而不共享宿主网络。6.6/7.x 使用原生 `CONFIG_DEBUG_INFO_BTF`，4.19.x 使用外部 BTF 文件进行 libbpf 用户态 CO-RE 重定位，所有不支持外部 BTF 的内核特性单独标记为不适用。

**Tech Stack:** Docker、QEMU/KVM、Ubuntu cloud image、Linux kernel source、clang/LLVM、pahole、libbpf、Bash、Markdown。

## Global Constraints

- 不修改 GLM 当前未跟踪的 `book/chapters/10-bcc-toolkit.md`。
- 所有运行实验只操作实验虚拟机内的 veth/netns；禁止物理网卡和宿主 SSH 接口挂载 XDP/TC。
- 4.19.x 不宣称原生 BTF；外部 BTF 仅用于 libbpf CO-RE 用户态重定位，fentry/fexit、struct_ops、kfunc 等需要内核实际 BTF 的功能标记为不支持或待补丁。
- 6.6/7.x 只有在 `/sys/kernel/btf/vmlinux`、必要内核配置和 root/CAP_BPF/CAP_NET_ADMIN 均满足时才进入完整运行验收。
- 生成的镜像、kernel packages、BTF 文件、Go module cache 和运行日志不提交到 Git。

---

### Task 1: 固定用户态实验容器

**Files:**
- Create: `book/runtime/ebpf-runtime/Dockerfile`
- Create: `book/runtime/ebpf-runtime/run-rootful.sh`
- Create: `book/runtime/ebpf-runtime/README.md`

**Checks:**

- Dockerfile 固定 Ubuntu 24.04、clang/LLVM、gcc、make、libbpf、iproute2、iperf3、tcpdump、Go 等用户态依赖。
- 启动脚本检查宿主 `uname -r`、`/sys/kernel/btf`、`/sys/fs/bpf`、实际 bpftool，并以只读方式挂载仓库和 Go module cache。
- 启动参数使用 `--privileged`、`seccomp=unconfined`，但不使用 `--network=host` 或 `--pid=host`。

### Task 2: 目标内核和外部 BTF 自动化

**Files:**
- Create: `book/runtime/kernel-matrix/build-kernel.sh`
- Create: `book/runtime/kernel-matrix/build-external-btf.sh`
- Create: `book/runtime/kernel-matrix/kernel-config.fragment`
- Create: `book/runtime/kernel-matrix/README.md`

**Checks:**

- 支持 `4.19.325`、`6.6.163` 和当前 7.x 源码/发行版内核三个目标。
- 6.6/7.x 打开 BPF、BPF_SYSCALL、BPF_JIT、BPF_EVENTS、BTF、NET_CLS_BPF、NET_ACT_BPF、CLS_ACT、CGROUP_BPF、VETH、NET_NS、TRACEPOINTS、PERF_EVENTS、NETFILTER。
- 4.19.x 保留 DWARF，使用 `pahole` 生成外部 BTF；脚本输出 `vmlinux.btf`、`vmlinux.h` 和兼容性限制。
- 外部 BTF 流程明确使用 `LIBBPF_OPTS(..., .btf_custom_path=...)` 或对应 loader 配置；不把外部 BTF误写成 `/sys/kernel/btf/vmlinux` 原生 BTF。

### Task 3: KVM/QEMU 三套环境创建与启动

**Files:**
- Create: `book/runtime/kernel-matrix/create-vms.sh`
- Create: `book/runtime/kernel-matrix/boot-matrix.sh`
- Modify: `book/runtime/kernel-matrix/README.md`

**Checks:**

- 使用 Ubuntu 24.04 cloud image 创建 `ebpf-419`、`ebpf-66`、`ebpf-70` 三个独立磁盘和 NAT 网络。
- 每个 VM 启动后记录 `uname -r`、BTF、配置、bpftool feature probe，并可启动同一 `ebpf-runtime` 容器。
- 失败时保留日志，不删除 VM 或 kernel artifacts，便于复核。

### Task 4: 环境章节逐步记录

**Files:**
- Modify: `book/chapters/17-high-performance-ebpf-firewall.md`（环境准备节）
- Modify: `book/chapters/08-btf-and-co-re-principles.md`（外部 BTF 回退节）
- Modify: `book/appendix/c-distro-btf-build-guide.md`

**Checks:**

- 写入从宿主机安装 KVM、构建/启动 VM、构建镜像、启动特权容器、运行验收和清理的逐步命令。
- 写清 4.19.x 外部 BTF 的可用范围与不可用范围。
- 所有实际输出区分“本机实测”“预期输出”“运行级待验证”。

### Task 5: 本机自动搭建和验证记录

**Files:**
- Create: `.superpowers/audits/2026-12-08-runtime-matrix/runtime-build.log`
- Create: `.superpowers/audits/2026-12-08-runtime-matrix/runtime-compatibility.md`

**Checks:**

- 在当前主机自动构建镜像和可用目标内核；若受 root、网络、磁盘或旧内核编译限制阻塞，保留完整命令和错误。
- 对已启动环境运行 Chapter 2/3/4/9/17 的对应验证命令。
- 形成 4.19.x、6.6、7.x 的逐内核结论，不把未执行项目标为通过。
