# Kernel Matrix

本目录负责目标内核的构建和 4.19.x 外部 BTF 实验。它不替代 KVM/libvirt；真正的加载、XDP/TC attach 和网络实验必须在对应内核启动后的 VM 中执行。

## 版本策略

| 目标 | BTF策略 | 当前仓库完整 CO-RE 验收 |
|---|---|---|
| 4.19.325 | `CONFIG_DEBUG_INFO` + `pahole -J` 生成外部 BTF | 仅实验性；不支持依赖内核实际 BTF 的功能 |
| 6.6.163 | `CONFIG_DEBUG_INFO_BTF=y` | 完整目标 |
| 7.x | 发行版/自定义内核原生 BTF | 完整目标 |

Linux 内核构建文档指出 `CONFIG_DEBUG_INFO_BTF` 的构建支持从 5.2 开始，因此 4.19.x 不走原生 BTF 配置，而走外部 BTF 文件路径。libbpf 的 `btf_custom_path` 只替换 CO-RE 用户态重定位使用的目标 BTF；它不能凭空提供 fentry/fexit、struct_ops、kfunc 等需要内核实际 BTF 的能力。

## 构建 6.6.163

```bash
bash build-kernel.sh 6.6.163 /work/linux/linux-6.6.163 /tmp/ebpf-kernels/6.6.163
```

脚本默认生成可直接由 QEMU 启动的 `bzImage-6.6.163`，不要求宿主安装 `debhelper` 或 kernel deb。用 `boot-kernel.sh` 指定该镜像启动 VM，重启后确认：

```bash
uname -r
test -r /sys/kernel/btf/vmlinux && echo BTF_OK
```

## 构建 4.19.x 外部 BTF

```bash
bash build-kernel.sh 4.19.325 /work/linux/linux-4.19.325 /tmp/ebpf-kernels/4.19.325
bash build-external-btf.sh /path/to/guest/vmlinux /tmp/ebpf-kernels/4.19.325/btf
```

4.19 构建同样输出 `bzImage-4.19.325`；`vmlinux-4.19.325` 用于 `pahole -J` 外部 BTF 实验。

4.19.x 的 CO-RE loader 必须显式设置 `btf_custom_path`，并使用对应 4.19 构建产物生成的 `vmlinux.h`；不能让程序误读 6.6/7.x 的 `/sys/kernel/btf/vmlinux`。

## 兼容性判定

- 外部 BTF 文件必须来自同一个 4.19.x 内核构建和配置；不能随意下载另一台机器的 BTF。
- 只把完成“构建→libbpf 重定位→加载→触发”的程序记为 4.19 外部 BTF 通过。
- 依赖实际内核 BTF 的程序必须记为“不适用/待回移植”，不能记为通过。
