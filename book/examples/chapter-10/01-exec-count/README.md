# 01-exec-count:按进程名统计 execve 次数(自定义 BCC 程序)

第 10 章 §7 的「正文与实物同一坐标」示例:约 70 行 Python 脚本,内核态以进程名(comm)为 key 在哈希表里累计 execve 次数,用户态 Ctrl-C 后按次数降序打印。它是六件套「拼装好的 `bpf_text` + Python 绑定」结构的最小自写版本,正文 §7 逐段走读本目录 `exec_count.py`(引用行号与文件一致,`sed -n` 可复核)。

## 文件

| 文件 | 说明 |
|---|---|
| `exec_count.py` | 唯一源码:模块级 `bpf_text`(内嵌 C)+ `if __name__ == '__main__':` 主守卫内的用户态 |
| `Makefile` | `make check` = 编译级探针(无 root 可跑) |
| `README.md` | 本文件 |

## 用法

```console
$ cd book/examples/chapter-10/01-exec-count
$ make check                     # 编译级探针(判别口径见下「验证状态」)
$ sudo python3 exec_count.py     # 加载运行(需 root);Ctrl-C 结束并打印
```

## 程序结构(两段式,与六件套同构)

- **内嵌 C(模块级 `bpf_text`)**:include 只取 `uapi/linux/ptrace.h` + `linux/sched.h`(include 红线,§3.1 规则一/§3.2 探针边界);`BPF_HASH(counts, struct comm_key, u64)` 按 comm 计数;探针函数 `count_execve` 每次 execve 把当前进程名的计数 +1(`bpf_get_current_comm` 取名、`lookup_or_try_init` 建条目、`__sync_fetch_and_add` 同步累加)。
- **Python(主守卫内)**:`BPF(text=bpf_text)` 编译+加载 → `get_syscall_fnname("execve")` 解析本机符号 → `attach_kprobe` 挂接 → Ctrl-C 后 `get_table("counts")` 遍历、降序打印。

## 预期输出示例

(预期输出示例 / 运行级待验证)

```text
Tracing execve... Hit Ctrl-C to end.
^C
COMM                COUNT
bash                   42
systemd-timesyn         3
```

超过 15 个可见字符的进程名被 `bpf_get_current_comm` 截断(如 systemd-timesyncd 共 17 字符,以 `systemd-timesyn` 一类截断名参与计数),这是 key 里 `char[16]`(`TASK_COMM_LEN`)的固有语义。

## 验证状态

- **编译级 = BPF() 构造探针实跑(判别级)**:`make check` 与 `bash ../scripts/verify-build.sh` 断言⑥按同一判别规则判定——探针逐字原样跑,三分类:exit 0 → 通过;exit 1 且输出含 `could not open bpf map` 且无 clang `文件:行:列: error:` 行 → **编译级通过(判别级)**:失败点落在 map 创建 EPERM(加载级权限面,本机非 root + `unprivileged_bpf_disabled=2`),而非编译错误——与 §4.2 opensnoop「通过档 → map 创建 EPERM」同一判据;输出含 clang error 行 → FAIL,归因首条 error 行。
- **运行级待验证**:编写环境非 root,加载、挂载与输出均未实跑;上方「预期输出示例」为教学示例。

## 参考来源

- ebpf.top:BPF 入门系列实践教程三(biolatency 等 map 计数用法;本章六件套走读基线)。
- 内核源码走读树 v6.6.163:`kernel/bpf/helpers.c:253`(`bpf_get_current_comm`,`strscpy_pad` 拷 `task->comm`)、`kernel/bpf/helpers.c:233`(`bpf_get_current_uid_gid`,练习 1 用)。
- 六件套坐标:`tcpconnect-bpfcc:444`(sorted+reverse 降序打印 count 表的习惯用法)、`execsnoop-bpfcc:243`–`:245`(`get_syscall_fnname` 解析与 attach 两步)。
- 基线示例:本章 §7 正文逐段走读的对象;include 红线的方法论出处为 §3.2 三支最小探针。
