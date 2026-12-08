# 练习 2:把 execve 观测从计数 map 迁移到 perf buffer 流式上报

第 10 章课后扩展任务 2(新增类):以 01-exec-count(`../../01-exec-count/`)为基线,去掉内核计数 map,每次 execve 经 perf buffer 上报一条 `{pid, comm}` 事件,回调实时逐行打印,计数语义落到用户态累计。通道迁移呼应第 9 章练习 3(`../../../chapter-09/exercises/03-ringbuf-to-perf/`,libbpf 侧 ringbuf→perf),本练习是同一主题的 **BCC 侧写法**。

> 防剧透结构:任务与提示在前;`---` 分界线之后才是参考实现思路。建议先只读前半部分、自行实现,再对照后半部分。

## 任务

在 01-exec-count 的基础上完成通道迁移:

1. 内核态:`BPF_HASH(counts, …)` 换成 `BPF_PERF_OUTPUT(events)`;探针函数不再聚合,每次 execve 填好事件结构后 `perf_submit` 上报;include 红线不变(ptrace.h+sched.h)。
2. 用户态:`get_table` 遍历换成本章 §3.3 表里的 `open_perf_buffer(cb)` + `perf_buffer_poll()` 组合,回调按「PID COMM」实时打印一行;Ctrl-C 后打印事件总数。
3. 保持基线其余纪律:helper 失败丢弃本事件、`bpf_get_current_pid_tgid() >> 32` 取用户态 PID。

验收标准:

- [ ] `make check` 编译级通过(判别级口径,计入 `../../scripts/verify-build.sh` 断言⑧;注意 `BPF_PERF_OUTPUT` 落到内核同样是 map——perf event array,判别级说明见「验证状态」)。
- [ ] `sudo python3 perf_count.py` 后每敲一条命令立即出现一行 PID/COMM,Ctrl-C 打印总数。
- [ ] 能说清「聚合(map,Ctrl-C 一次输出)」与「流(perf buffer,逐事件回调)」两种模型的取舍,以及本练习的计数为什么只能落在用户态。

## 提示

只给「会用到什么」,不给写法:

- `BPF_PERF_OUTPUT` 是 §3.1 规则二的宏之一,六件套里每件都在用(`sed -n '124p' /usr/sbin/execsnoop-bpfcc` 可复核声明位);提交是通道对象的 `perf_submit` 方法(`sed -n '216p' /usr/sbin/execsnoop-bpfcc` 可复核)。
- 回调签名是 `(cpu, data, size)`(首参是收到该事件的 CPU 编号),`data` 是原始字节,§3.3 表里「`b["events"].event(data)` 还原结构体」(`execsnoop-bpfcc:279`)负责转回事件类型。
- 主循环直接照抄六件套的标准形态:`open_perf_buffer` 之后 `while 1: perf_buffer_poll()`,KeyboardInterrupt 里收尾(`execsnoop-bpfcc:317`/`:320` 可复核)。
- 通道 API 对照(与第 9 章练习 3 的 libbpf 侧):`bpf_perf_event_output(ctx, &events, BPF_F_CURRENT_CPU, …)` ↔ BCC 侧 `events.perf_submit(ctx, &data, sizeof(data))`;`perf_buffer__new`/`perf_buffer__poll` ↔ `open_perf_buffer`/`perf_buffer_poll`。声明侧 libbpf 走 `.maps` 段 `BPF_MAP_TYPE_PERF_EVENT_ARRAY`,BCC 侧一个宏。
- 高频事件注意:execve 在编译/构建负载下可能每秒上百条,回调里做重活会拖慢 perf buffer 消费——本练习回调只做一行打印。

## 环境前提与构建

`python3-bpfcc`(本机 BCC 0.29.1);加载运行需 root,非 root 且 `unprivileged_bpf_disabled=2` 时 `BPF()` 构造在 map 创建处 EPERM 属预期(§4.2 同判据)。编译级验证与基线同款:`make check`(无 root 可跑,判别规则见基线 README「验证状态」)。

```bash
cd book/examples/chapter-10/exercises/02-perf-stream
make check

# 加载运行(需 root;每条命令实时出一行,Ctrl-C 结束并打印总数)
sudo python3 perf_count.py
```

## 预期输出示例

(预期输出示例 / 运行级待验证)

```text
Tracing execve... Hit Ctrl-C to end.
31340    bash
31341    systemctl
31342    less
^C
Total: 17 execve events.
```

与基线的差别不止「输出时机」:基线打印的是聚合后的次数,本练习打印的是**每一次** execve 的现场(PID/COMM 逐行),同一进程名会随发生次数出现多行。

---

## 参考实现思路

以下思路对应本目录内的参考实现(`perf_count.py`),建议自行实现后再对照:

1. **事件结构与上报(`struct event_t`/`BPF_PERF_OUTPUT`/`perf_submit`)**:事件只留 pid 与 comm 两个字段——流式模型下事件粒度是「一次」,不需要 key;`BPF_PERF_OUTPUT(events)` 声明与 `events.perf_submit(ctx, &data, sizeof(data))` 提交都是 execsnoop 同款坐标(声明 `:124`、提交 `:216`)。宏与第 9 章 `.maps` 段声明的是同一类 map(BPF_MAP_TYPE_PERF_EVENT_ARRAY),只是声明方式从 BTF 宏换成了 BCC 前端展开(§3.1 规则二)。
2. **pid 取法**:`bpf_get_current_pid_tgid() >> 32`——高 32 位 tgid 即用户态 PID(`execsnoop-bpfcc:161` 同款,§4.1 已走读);低 32 位是线程 id,本练习不需要。
3. **用户态回调与主循环**:`open_perf_buffer(print_event)` 注册回调、`while 1: perf_buffer_poll()` 驱动,KeyboardInterrupt 里 break 后打印总数(`execsnoop-bpfcc:317`/`:320` 同款骨架);回调内 `b["events"].event(data)` 把原始字节还原成 `struct event_t` 的 ctypes 形态(`:279` 同款),comm 仍走「首个 NUL 截断」取法。计数用模块级 `total` 加 `global` 声明累计。
4. **计数语义的迁移与取舍**:内核 map 聚合的代价是「无实时性」、收益是「无逐事件唤醒、一次遍历打印」;流式的收益是「逐事件实时」、代价是「每次 execve 一次唤醒 + 回调开销」。「总数」这个语义在聚合模型里是 map value,在流式模型里只能是用户态累计——两种模型各有归属,不是谁替代谁。
5. **与第 9 章练习 3 的对照**:那边是 libbpf 侧同一迁移(`bpf_ringbuf_output`→`bpf_perf_event_output(BPF_F_CURRENT_CPU)`、`ring_buffer__new`/`ring_buffer__poll`→`perf_buffer__new`/`perf_buffer__poll`,见 `chapter-09/exercises/03-ringbuf-to-perf/`);这边 BCC 把同样的三件事(声明通道、提交事件、注册回调+轮询)收敛进宏与方法名。对照两边能看清「绑定层差异」与「通道语义」是两个正交的轴。

## 验证状态

- 编译级:探针实跑判别级通过(编写环境 x86_64、内核 7.0.0-44、BCC 0.29.1;失败点落在 map 创建 EPERM=加载级权限面,非编译错误,§4.2 opensnoop 同判据;`BPF_PERF_OUTPUT` 落到内核即 perf event array map,判别口径与 hash map 相同),计入 `../../scripts/verify-build.sh` 断言⑧。
- 运行级待验证:编写环境非 root,加载、挂载与回调输出均未实跑;上方「预期输出示例」为教学示例。

## 参考来源

- 基线示例 `book/examples/chapter-10/01-exec-count/`:本练习的改造对象;§3.3 绑定 API 表(`open_perf_buffer`/`perf_buffer_poll` 行)。
- 六件套坐标:`execsnoop-bpfcc:124`/`:161`/`:216`/`:279`/`:317`/`:320`(声明、pid、提交、还原、回调骨架)。
- 第 9 章练习 3 `book/examples/chapter-09/exercises/03-ringbuf-to-perf/`:libbpf 侧同主题迁移,API 对照的另一半。
