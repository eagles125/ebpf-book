#!/usr/bin/env python3
# mini_exec_snoop.py——练习 3(综合类):execsnoop 微缩版。
#
# 综合 kprobe+kretprobe 的 enter/exit 关联(infotmp 暂存表)、bpf_probe_read_user_str
# 读 filename(不需要 fs.h)、perf buffer 流式三列输出——只保留 execsnoop 骨架,
# 无 argv 拼装与双事件攒批。
# 用法:sudo python3 mini_exec_snoop.py   (加载运行需 root;Ctrl-C 结束并打印总数)
# 验证状态:编译级=BPF() 构造探针实跑(判别级口径见本目录 README「验证状态」);
#           运行级待验证(编写环境非 root,加载、挂载与输出均未实跑)。

bpf_text = """
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>

/* 入口侧暂存:filename 字符串本体,在 enter/exit 之间经 map 交接 */
struct fname_t {
    char fname[64];     /* 路径单段上限;execsnoop 的 ARGSIZE=128 在这里的微缩档 */
};

/* key 取 bpf_get_current_pid_tgid() 全 64 位:同进程多线程不串档(opensnoop:139 同款) */
BPF_HASH(infotmp, u64, struct fname_t);

/* 事件结构:三列输出的数据来源 */
struct event_t {
    u32 pid;
    char comm[16];
    char fname[64];
};

BPF_PERF_OUTPUT(events);

/* 入口侧:读 filename 暂存进 infotmp。必须在入口读——exec 成功后地址空间整个
   换掉,返回侧再解引用旧指针只会读到新地址空间的垃圾(execsnoop 把 argv 字符串
   放在入口侧同理)。 */
int enter_execve(struct pt_regs *ctx)
{
    struct fname_t val = {};
    u64 id = bpf_get_current_pid_tgid();

    /* filename 是第一个 syscall 参数:PT_REGS_PARM1 取参(opensnoop:218 同款);
       _str 变体按 NUL 截断(kernel/trace/bpf_trace.c:218,v6.6.163) */
    bpf_probe_read_user_str(&val.fname, sizeof(val.fname), (void *)PT_REGS_PARM1(ctx));
    infotmp.update(&id, &val);
    return 0;
}

/* 返回侧:取回暂存的 filename,与 comm/pid 拼成事件上报,取完删槽位 */
int exit_execve(struct pt_regs *ctx)
{
    u64 id = bpf_get_current_pid_tgid();
    struct fname_t *fp = infotmp.lookup(&id);

    if (!fp)
        return 0;   /* miss 即丢(opensnoop:150 同纪律) */

    struct event_t data = {};
    data.pid = id >> 32;
    /* 返回侧读 comm = exec 之后的新进程名(execsnoop RET 事件 :213 同语义) */
    if (bpf_get_current_comm(data.comm, sizeof(data.comm)) != 0) {
        infotmp.delete(&id);
        return 0;
    }
    /* map 值 → 事件的内核侧拷贝:biosnoop:248 同款 probe_read_kernel */
    bpf_probe_read_kernel(&data.fname, sizeof(data.fname), fp->fname);
    events.perf_submit(ctx, &data, sizeof(data));
    infotmp.delete(&id);
    return 0;
}
"""

if __name__ == '__main__':
    from bcc import BPF

    b = BPF(text=bpf_text)
    # 两侧对齐机理 §3.1 规则三:event= 解析本机符号,fn_name 是 C 侧函数名;
    # 同一符号挂 kprobe+kretprobe 成对(enter/exit),execsnoop:244–245 同款
    b.attach_kprobe(event=b.get_syscall_fnname("execve"), fn_name="enter_execve")
    b.attach_kretprobe(event=b.get_syscall_fnname("execve"), fn_name="exit_execve")

    total = 0

    def print_event(cpu, data, size):
        global total
        event = b["events"].event(data)
        total += 1
        print("%-8d %-16s %s" % (event.pid, event.comm.value.decode(),
                                 event.fname.value.decode()))

    b["events"].open_perf_buffer(print_event)

    print("Tracing execve... Hit Ctrl-C to end.")
    while 1:
        try:
            b.perf_buffer_poll()
        except KeyboardInterrupt:
            break

    print("\nTotal: %d execve events." % total)
