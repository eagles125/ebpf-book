# 多内核兼容性与运行验收初稿

## 当前可证环境

当前主会话：UID 1000、内核 `7.0.0-44-generic`、BTF 可读、`unprivileged_bpf_disabled=2`。因此本轮真实运行尚未覆盖；已有章级脚本仅证明编译级或源码切片级行为。

## 4.19.x–7.x 矩阵

| 内核档 | 编译级 | 加载/挂载/触发 | 当前结论 |
|---|---|---|---|
| 4.19.x | 待对应内核实测；需确认 BTF、helper、程序类型和 libbpf 兼容 | 必须 root/CAP_BPF/CAP_NET_ADMIN，不能由 7.x 容器替代 | 未证实兼容 |
| 5.10/5.15 | Chapter 17 README 声明的最低支持范围，仍需逐示例实测 | 需隔离 veth/netns；XDP/TC/NAT 逐阶段验收 | 未证实运行 |
| 6.6 | 计划中的主要兼容目标；需确认 BTF、bpf_link、TC clsact、CO-RE | 应运行 Chapter 2–4、7–9、17 的关键路径 | 未证实运行 |
| 7.x | 当前编译机检：Chapter 2 `4/4`、3 `11/11`、4 `13/13`、9 `13/13`、17 `9/9` | 当前主会话无 root；加载/触发/清理未完成 | 编译级已证，运行级未证 |

## 走读树迁移复测

使用在场的 `/work/linux/linux-6.6.163` 覆盖 `WALK_TREE` 后：

- Chapter 5：`TOTAL=43 PASS=43 FAIL=0`，exit 0。
- Chapter 6：`TOTAL=32 PASS=32 FAIL=0`，exit 0。
- Chapter 7：`TOTAL=44 PASS=43 FAIL=1`，唯一失败为 `kernel/bpf/verifier.c|fn = env->ops->get_func_proto(func_id, env->prog)` 符号未命中。
- Chapter 8：`TOTAL=38 PASS=38 FAIL=0`，exit 0。

这证明主要阻塞是默认树路径失效和版本锚点漂移；Chapter 7 仍有一条真实符号漂移需要按 v6.6.163 重新落锚。

## 已发现的阻塞

Chapter 5–8 的 `verify-citations.sh` 全部失败，不是源码命令失败，而是脚本默认使用不存在的源码树：

```text
WALK_TREE=/work/linux/linux-6.6.78
```

实际在场的是：

```text
/work/linux/linux-4.19.325
/work/linux/linux-6.6.163
```

因此默认命令下 Chapter 5–8 的静态走读证据不可复现。使用 v6.6.163 覆盖参数后，Chapter 5/6/8 已可机检，Chapter 7 仍有一条符号锚点未迁移。正文和 README 仍大量引用 `v6.6.78`，需要统一完成版本迁移并更新行号/版本标签，再谈章节最终验收。

## 运行级验收门槛

每个重要示例必须记录六步：

1. 在目标内核完成构建；
2. loader 被 verifier 接受并返回成功；
3. attach 到预定 tracepoint/XDP/TC/cgroup 等挂载点；
4. 用明确的触发命令产生事件或报文；
5. 观察 map、ring/perf buffer、tcpdump 或控制面输出；
6. detach/teardown 后无残留 link、qdisc、netns 或 pin。

仅有 `make`、clang、源码切片或预期输出，不满足“实际环境能够实证执行和可重复实验”。
