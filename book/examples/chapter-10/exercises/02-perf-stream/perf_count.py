#!/usr/bin/env python3
# perf_count.py——练习 2(新增类):execve 观测从「map 聚合 + Ctrl-C 打印」迁移到
# 「perf buffer 逐事件流式上报 + 回调实时打印」。
#
# 基线:../../01-exec-count/exec_count.py(内核 BPF_HASH 聚合、用户态一次性输出);
# 本练习去掉内核计数 map,每次 execve 经 perf buffer 上报一条事件,计数语义落在
# 用户态累计——通道迁移呼应第 9 章练习 3(ringbuf→perf),这里是 BCC 侧写法。
# 用法:sudo python3 perf_count.py   (加载运行需 root;Ctrl-C 结束并打印总数)
# 验证状态:编译级=BPF() 构造探针实跑(判别级口径见本目录 README「验证状态」);
#           运行级待验证(编写环境非 root,加载、挂载与输出均未实跑)。

bpf_text = """
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>

/* 事件结构:一条 execve 发生即上报一次(流式),内核不再聚合 */
struct event_t {
    u32 pid;            /* bpf_get_current_pid_tgid() 高 32 位 = 用户态 PID(execsnoop:161 同款) */
    char comm[16];      /* TASK_COMM_LEN */
};

/* 事件通道声明(execsnoop:124 同款;对应第 9 章 BPF_MAP_TYPE_PERF_EVENT_ARRAY map) */
BPF_PERF_OUTPUT(events);

int report_execve(struct pt_regs *ctx)
{
    struct event_t data = {};

    data.pid = bpf_get_current_pid_tgid() >> 32;
    if (bpf_get_current_comm(data.comm, sizeof(data.comm)) != 0)
        return 0;
    events.perf_submit(ctx, &data, sizeof(data));   /* execsnoop:216 同款提交 */
    return 0;
}
"""

if __name__ == '__main__':
    from bcc import BPF

    b = BPF(text=bpf_text)
    b.attach_kprobe(event=b.get_syscall_fnname("execve"), fn_name="report_execve")

    total = 0

    def print_event(cpu, data, size):
        # 回调签名 (cpu, data, size):data 是原始字节,用 .event() 还原成结构体(execsnoop:279 同款)
        global total
        event = b["events"].event(data)
        total += 1
        print("%-8d %-16s" % (event.pid, event.comm.value.decode()))

    # 通道迁移:基线在内核 map 里聚合、Ctrl-C 后一次打印;本练习逐事件流式上报、
    # 回调实时打印,「计数」从内核 map 落到用户态累计(total)
    b["events"].open_perf_buffer(print_event)

    print("Tracing execve... Hit Ctrl-C to end.")
    while 1:
        try:
            b.perf_buffer_poll()
        except KeyboardInterrupt:
            break

    print("\nTotal: %d execve events." % total)
