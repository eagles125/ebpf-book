#!/usr/bin/env python3
# exec_count.py——第 10 章自定义 BCC 程序示例:按进程名统计 execve 次数。
#
# 用法:sudo python3 exec_count.py   (加载运行需 root;Ctrl-C 结束并降序打印)
# 内核态:kprobe 挂 execve 入口,每次触发把当前进程名作 key 在哈希表里 +1;
# 用户态:Ctrl-C 后遍历 map,按次数降序打印。
# 验证状态:编译级=BPF() 构造探针实跑(判别级口径见本目录 README「验证状态」);
#           运行级待验证(编写环境非 root,加载、挂载与输出均未实跑)。

# 内嵌 C 是模块级字符串,名字必须是 bpf_text:编译探针与 verify-build.sh 都按
# 「import 本文件、取 m.bpf_text 送 BPF(text=…)」的约定取这段代码(见 README)。
bpf_text = """
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>

/*
 * map 选型:为什么是 BPF_HASH?
 * - key 空间是「本机出现过的进程名」:稀疏、事先不可枚举,ARRAY 的定长下标
 *   模型放不下也无意义;HASH 按需建条目,同名进程天然聚合;
 * - 为什么不用 pid 作 key:bpf_get_current_pid_tgid() 高 32 位是 tgid(用户态
 *   PID)、低 32 位是线程 id,条目数随 pid 增长不收敛,且同名进程无法聚合——
 *   本题要的是「谁在 exec」,comm 作 key 正合语义。
 */
struct comm_key {
    char comm[16];      /* TASK_COMM_LEN;超过 15 字节的进程名被截断,截断名合并计数 */
};

BPF_HASH(counts, struct comm_key, u64);   /* 表名 counts 即 Python 侧 b["counts"] 的取用名 */

int count_execve(struct pt_regs *ctx)
{
    struct comm_key key = {};   /* 零初始化:与 bpf_get_current_comm 的补零约定成对 */
    u64 zero = 0, *val;

    /* helper 失败模式:current task 不可用等场景返回负数——丢弃本事件,不给统计掺噪声 */
    if (bpf_get_current_comm(key.comm, sizeof(key.comm)) != 0)
        return 0;

    /* lookup_or_try_init:不存在则写入 zero 初值,存在则返回原条目(try 语义不覆盖并发初值) */
    val = counts.lookup_or_try_init(&key, &zero);
    if (val)
        __sync_fetch_and_add(val, 1);   /* 裸 +=1 在 SMP 下会被并发丢更新,同步加法才安全 */
    return 0;
}
"""

if __name__ == '__main__':
    import time
    from bcc import BPF

    # 环 2 编译 + 环 3 加载(map 创建)都在这一行调用链里(§1.1 五环同坐标)
    b = BPF(text=bpf_text)
    # get_syscall_fnname 解析本机 syscall 符号(§3.1 规则三);函数名不带 syscall__
    # 前缀——本探针只取 comm,不需要展开 syscall 参数,raw pt_regs 即可(§7)。
    b.attach_kprobe(event=b.get_syscall_fnname("execve"), fn_name="count_execve")
    counts = b.get_table("counts")

    print("Tracing execve... Hit Ctrl-C to end.")
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        pass

    # Ctrl-C 后一次聚合输出:次数降序(同 tcpconnect:444 的 sorted+reverse 习惯)
    print("\n%-16s %8s" % ("COMM", "COUNT"))
    for k, v in sorted(counts.items(),
                       key=lambda kv: kv[1].value, reverse=True):
        # ctypes c_char 数组的 .value 在首个 NUL 处截断,得到干净的进程名
        print("%-16s %8d" % (k.comm.value.decode(), v.value))
