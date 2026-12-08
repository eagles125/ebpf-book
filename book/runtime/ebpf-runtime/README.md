# eBPF Runtime 特权容器

本目录提供固定用户态依赖的 Docker 镜像和启动脚本。容器用于 Chapter 2–9、17 的运行实验，但**不模拟内核版本**：容器始终共享宿主机内核。

## 安全边界

- 只在 disposable VM 或测试裸机运行；`--privileged` 等价于授予容器广泛内核能力。
- 不使用 `--network=host` 或 `--pid=host`，实验网络由容器内的 netns/veth 脚本创建。
- XDP/TC 只能挂到实验脚本创建的 veth；禁止挂到宿主机物理网卡或 SSH 接口。
- 容器退出时会删除容器，但宿主机内核、bpffs 和网络残留仍需按章节 teardown 检查。

## 构建与启动

在目标内核宿主机上，从仓库根目录执行：

```bash
BUILD_IMAGE=1 bash book/runtime/ebpf-runtime/run-rootful.sh
```

脚本会：

1. 检查宿主机 BTF 和 bpftool；
2. 构建 `ebpf-runtime:ubuntu24.04`；
3. 只读挂载仓库、宿主机 BTF 和按 `uname -r` 解析出的 bpftool；
4. 挂载本地 Go module cache（若存在）；
5. 使用 root、`--privileged`、独立容器网络启动 shell。

容器内第一步：

```bash
id -u
uname -a
bpftool version
bpftool btf dump file /sys/kernel/btf/vmlinux format c >/dev/null
```

## 编译级验证

```bash
cd /work/ai/ebpf-book
bash book/examples/chapter-02/scripts/verify-build.sh
bash book/examples/chapter-03/scripts/verify-build.sh
bash book/examples/chapter-04/scripts/verify-build.sh
bash book/examples/chapter-09/scripts/verify-build.sh
GO=go bash book/examples/chapter-17/scripts/verify-build.sh
```

## 运行级验证

按仓库审核清单执行“构建 → 加载 → 挂载 → 触发 → 观测 → 清理”六步：

```text
book/.superpowers/audits/2026-12-08-completed-chapters/runtime-runbook.md
```

在 4.19.x、6.6、7.x 上分别启动宿主机/VM，再运行同一镜像。`uname -r`、BTF 路径、bpftool 版本和每个 loader 的输出必须按内核分别留档。
