# 附录 C 各发行版与旧内核的 BTF/CO-RE 配置指南

## C.1 先判定目标机是否有原生 BTF

```bash
uname -r
test -r /sys/kernel/btf/vmlinux && echo BTF_OK || echo BTF_MISSING
bpftool btf dump file /sys/kernel/btf/vmlinux format c >/dev/null
```

`BTF_OK` 只说明目标机提供了可读的 vmlinux BTF；还要确认 BPF、BPF_SYSCALL、BPF_JIT、BPF_EVENTS、TRACEPOINTS、PERF_EVENTS、网络/CGROUP 相关配置以及 root/CAP_BPF/CAP_NET_ADMIN 权限。

## C.2 6.6/7.x 原生 BTF

内核构建时至少确认：

```text
CONFIG_BPF=y
CONFIG_BPF_SYSCALL=y
CONFIG_BPF_JIT=y
CONFIG_BPF_EVENTS=y
CONFIG_DEBUG_INFO=y
CONFIG_DEBUG_INFO_BTF=y
CONFIG_NET_CLS_BPF=y
CONFIG_NET_ACT_BPF=y
CONFIG_NET_SCH_INGRESS=y
CONFIG_NET_SCH_CLSACT=y
CONFIG_VETH=y
CONFIG_NET_NS=y
CONFIG_TRACEPOINTS=y
CONFIG_PERF_EVENTS=y
```

构建 BTF 还需要 `pahole`/`dwarves`；生成后目标机应出现 `/sys/kernel/btf/vmlinux`。容器只读挂载该目录即可，不能用容器内另一个版本的 BTF 替代它。

## C.3 4.19.x 外部 BTF/CO-RE

Linux 4.19.x 不走 `CONFIG_DEBUG_INFO_BTF` 原生生成路径。使用同一内核构建产物：

```bash
cp vmlinux /tmp/vmlinux-with-btf
pahole -J /tmp/vmlinux-with-btf
bpftool btf dump file /tmp/vmlinux-with-btf format raw > /tmp/vmlinux.btf.raw
bpftool btf dump file /tmp/vmlinux-with-btf format c > /tmp/vmlinux.h
```

libbpf loader 使用：

```c
LIBBPF_OPTS(bpf_object_open_opts, open_opts,
    .btf_custom_path = "/tmp/vmlinux-with-btf");
obj = bpf_object__open_file("prog.bpf.o", &open_opts);
```

这只为用户态 CO-RE 重定位提供目标类型信息。它不提供内核的 `/sys/kernel/btf/vmlinux`，也不能启用依赖内核实际 BTF 的 fentry/fexit、struct_ops、kfunc 等功能。当前仓库的 `make` 模板默认从 `/sys/kernel/btf/vmlinux` 生成 `vmlinux.h`，因此 4.19.x 必须使用兼容分支或显式传入外部 `vmlinux.h`，不能把默认模板的 PASS 解释为 4.19 全量支持。

仓库脚本：

```bash
bash book/runtime/kernel-matrix/build-external-btf.sh \
  /path/to/4.19/vmlinux /tmp/ebpf-kernels/4.19/btf
```

## C.4 兼容性记录规则

| 状态 | 记录方式 |
|---|---|
| 原生 BTF、CO-RE 加载并触发成功 | 目标内核原生支持 |
| 外部 BTF 重定位、程序加载并触发成功 | 4.19 外部 BTF 实验性兼容子集 |
| 无 BTF、只能用固定偏移或非 CO-RE 程序 | 兼容性有限，不计入 CO-RE 全量支持 |
| 只完成 clang/make | 仅编译级通过 |

## 参考来源

- Linux kernel BTF documentation。
- Linux kernel build requirements（`CONFIG_DEBUG_INFO_BTF` 构建支持从 5.2 起）。
- libbpf `bpf_object_open_opts.btf_custom_path` 文档。
