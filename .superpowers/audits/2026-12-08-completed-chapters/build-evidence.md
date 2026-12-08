# 编译级验证证据

执行日期：2026-12-08

## 环境

```text
uid=1000
kernel=7.0.0-44-generic
BTF=/sys/kernel/btf/vmlinux readable
kernel.unprivileged_bpf_disabled=2
```

## 章级结果

| 章节 | 命令 | 结果 | 说明 |
|---|---|---|---|
| 02 | `bash book/examples/chapter-02/scripts/verify-build.sh` | `PASS=4 FAIL=0`, exit 0 | 环境、主示例、2 个练习 |
| 03 | `bash book/examples/chapter-03/scripts/verify-build.sh` | `PASS=11 FAIL=0`, exit 0 | 锚点、7 对 bad/fixed、2 个练习 |
| 04 | `bash book/examples/chapter-04/scripts/verify-build.sh` | `PASS=13 FAIL=0`, exit 0 | 2 个锚点、8 个类型画廊、2 个练习 |
| 09 | `bash book/examples/chapter-09/scripts/verify-build.sh` | `PASS=13 WARN=0 FAIL=0`, exit 0 | 8 个 C 示例、Go Netfilter、3 个练习 |
| 17 | `GO=/work/ai/ebpf-book/book/.tools/go-1.27.1/bin/go bash book/examples/chapter-17/scripts/verify-build.sh` | `PASS=9 WARN=0 FAIL=0`, exit 0 | 5 个阶段、4 个练习 |

## Chapter 5–8 静态机检

| 章节 | 命令 | 结果 | 根因 |
|---|---|---|---|
| 05 | `bash book/examples/chapter-05/scripts/verify-citations.sh` | `TOTAL=43 PASS=0 FAIL=43`, exit 1 | 默认 `WALK_TREE=/work/linux/linux-6.6.78` 不存在 |
| 06 | `bash book/examples/chapter-06/scripts/verify-citations.sh` | `TOTAL=32 PASS=0 FAIL=32`, exit 1 | 同上 |
| 07 | `bash book/examples/chapter-07/scripts/verify-citations.sh` | `TOTAL=44 PASS=0 FAIL=44`, exit 1 | 同上 |
| 08 | `bash book/examples/chapter-08/scripts/verify-citations.sh` | `TOTAL=38 PASS=0 FAIL=38`, exit 1 | 同上 |

## 解释

Chapter 2、3、4、9、17 的结果只证明当前 7.x 环境的编译级闭环；没有证明 root 加载、挂载、事件触发或网络清理。Chapter 5–8 的失败属于走读树路径/版本证据失配，不能当成源代码本身全部错误，但在修复树版本或提供 v6.6.78 之前不能声称其引用可重复。

补测：将 `WALK_TREE=/work/linux/linux-6.6.163` 注入后，Chapter 5 `43/43`、Chapter 6 `32/32`、Chapter 8 `38/38` 通过；Chapter 7 `43/44`，剩余 1 条 `verifier.c` helper-proto 符号锚点漂移。
