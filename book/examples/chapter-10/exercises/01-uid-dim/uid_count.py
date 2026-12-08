#!/usr/bin/env python3
# uid_count.py——练习 1(改写类):execve 计数的 key 从 comm 单维扩为 (uid, comm) 二元组。
#
# 基线:../../01-exec-count/exec_count.py(key 只有 comm);本练习在 key 结构里
# 增加 uid 字段,root 与普通用户的 exec 来源分开计数,输出加 UID 列。
# 用法:sudo python3 uid_count.py   (加载运行需 root;Ctrl-C 结束并降序打印)
# 验证状态:编译级=BPF() 构造探针实跑(判别级口径见本目录 README「验证状态」);
#           运行级待验证(编写环境非 root,加载、挂载与输出均未实跑)。

bpf_text = """
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>

/* key 扩为二元组:u32(4 字节)+ char[16]=20 字节,两字段对齐要求天然满足、无填充 */
struct uid_key {
    u32 uid;            /* bpf_get_current_uid_gid() 低 32 位是 uid,高 32 位是 gid */
    char comm[16];      /* TASK_COMM_LEN;截断语义与基线相同 */
};

BPF_HASH(counts, struct uid_key, u64);

int count_execve(struct pt_regs *ctx)
{
    struct uid_key key = {};
    u64 zero = 0, *val;

    /* execsnoop:149 同款取法:与 0xffffffff 相与取低 32 位 uid */
    key.uid = bpf_get_current_uid_gid() & 0xffffffff;
    if (bpf_get_current_comm(key.comm, sizeof(key.comm)) != 0)
        return 0;

    val = counts.lookup_or_try_init(&key, &zero);
    if (val)
        __sync_fetch_and_add(val, 1);
    return 0;
}
"""

if __name__ == '__main__':
    import time
    from bcc import BPF

    b = BPF(text=bpf_text)
    b.attach_kprobe(event=b.get_syscall_fnname("execve"), fn_name="count_execve")
    counts = b.get_table("counts")

    print("Tracing execve... Hit Ctrl-C to end.")
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        pass

    print("\n%-6s %-16s %8s" % ("UID", "COMM", "COUNT"))
    for k, v in sorted(counts.items(),
                       key=lambda kv: kv[1].value, reverse=True):
        # k.uid 是整数类型字段,直接取值;comm 仍按「首个 NUL 截断」取干净进程名
        print("%-6d %-16s %8d" % (k.uid, k.comm.value.decode(), v.value))
