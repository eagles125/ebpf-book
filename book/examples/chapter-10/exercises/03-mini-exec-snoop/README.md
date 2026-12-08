# 练习 3:mini-exec-snoop——execsnoop 的微缩版

第 10 章课后扩展任务 3(综合类):以 01-exec-count(`../../01-exec-count/`)的用户态骨架与 §4.1 execsnoop 走读为参照,综合出挂 kprobe+kretprobe 双探针的 execve 观测——enter/exit 用暂存表关联、`bpf_probe_read_user_str` 读 filename、perf buffer 流式输出 `PID COMM FILENAME` 三列。execsnoop 的双事件攒批、argv 拼装、模板替换全部裁掉,只留骨架。

> 防剧透结构:任务与提示在前;`---` 分界线之后才是参考实现思路。建议先只读前半部分、自行实现,再对照后半部分。

## 任务

综合前两项练习的部件,完成三件套组装:

1. 挂载:同一 syscall 符号挂 kprobe(入口)与 kretprobe(返回)两个探针函数;两探针之间用一张以 `bpf_get_current_pid_tgid()` 全 64 位为 key 的哈希表交接数据。
2. 入口侧:从 `PT_REGS_PARM1(ctx)` 取 filename 指针,用 `bpf_probe_read_user_str` 把字符串本体读进暂存表(注意:必须读字符串、不能只存指针;include 红线不变,不需要 fs.h)。
3. 返回侧:查暂存表取回 filename,与返回现场读到的 pid/comm 拼成事件经 perf buffer 上报,取完删槽位;查不到就丢弃。
4. 用户态:流式回调逐行打印三列,Ctrl-C 打印事件总数。

验收标准:

- [ ] `make check` 编译级通过(判别级口径,计入 `../../scripts/verify-build.sh` 断言⑨)。
- [ ] `sudo python3 mini_exec_snoop.py` 后每条命令一行三列,CTRL-C 打印总数。
- [ ] 能回答:filename 为什么必须在入口侧读?暂存表 key 为什么用 pid_tgid 全 64 位?返回侧读到的 comm 是 exec 之前的旧名还是之后的新名?

## 提示

只给「会用到什么」,不给写法:

- 「入口存、返回取、用完删」的三步骨架六件套里有完整先例:opensnoop 的 infotmp(`sed -n '139p' /usr/sbin/opensnoop-bpfcc` 看声明;lookup/miss 即丢/delete 在 `:149`–`:153`/`:165`)。key 用 pid_tgid 全 64 位的理由在 §4.2 走读里。
- filename 是 execve 的第一个 syscall 参数:`PT_REGS_PARM1` 取参(`opensnoop-bpfcc:218` 同款);`bpf_probe_read_user_str` 的 `_str` 变体按 NUL 截断,helper 实现在走读树 (v6.6.163) `kernel/trace/bpf_trace.c:218`。想一想:指针值在入口侧拿到后,返回侧的地址空间还是不是同一个?
- map 值里那份字符串要搬进事件结构:内核侧拷贝 `bpf_probe_read_kernel`(`biosnoop-bpfcc:248` 把暂存的进程名搬进事件,同款)。
- 返回现场读 pid/comm:`id >> 32` 与 `bpf_get_current_comm`(`execsnoop-bpfcc:213` 是返回侧读 comm 的先例);再想想 comm 读到的是 exec 之前还是之后的名字。
- 用户态与练习 2 同构:`open_perf_buffer` + `perf_buffer_poll` + `.event(data)` 还原(`execsnoop-bpfcc:279`)。

## 环境前提与构建

`python3-bpfcc`(本机 BCC 0.29.1);加载运行需 root,非 root 且 `unprivileged_bpf_disabled=2` 时 `BPF()` 构造在 map 创建处 EPERM 属预期(§4.2 同判据)。编译级验证与基线同款:`make check`(无 root 可跑,判别规则见基线 README「验证状态」)。

```bash
cd book/examples/chapter-10/exercises/03-mini-exec-snoop
make check

# 加载运行(需 root;每条命令一行三列,Ctrl-C 结束并打印总数)
sudo python3 mini_exec_snoop.py
```

## 预期输出示例

(预期输出示例 / 运行级待验证)

```text
Tracing execve... Hit Ctrl-C to end.
PID      COMM               FILENAME
31341    systemctl          /usr/bin/systemctl
31342    less               /usr/bin/less
^C
Total: 9 execve events.
```

COMM 列是 exec 之后的新进程名——execsnoop 的 PCOMM 同语义;若把 comm 挪到入口侧读,这一列会变成发起 exec 的旧进程名(如 bash),对照着试一次,enter/exit 两边的「现场」差异就看得见了。

---

## 参考实现思路

以下思路对应本目录内的参考实现(`mini_exec_snoop.py`),建议自行实现后再对照:

1. **enter/exit 关联骨架(暂存表三步)**:`BPF_HASH(infotmp, u64, struct fname_t)`,key 取 `bpf_get_current_pid_tgid()` 全 64 位(线程级隔离,opensnoop `:139` 同款);入口 `update`(`:139` 后的存表同款)、返回 `lookup`、`if (!fp) return 0;` miss 即丢(`:150`–`:153` 同纪律)、用完 `delete`(`:165`)。同一符号挂 kprobe+kretprobe 成对,`get_syscall_fnname("execve")` 两次解析,execsnoop `:244`–`:245` 同款。
2. **filename 必须在入口侧读成字符串**:入口 `bpf_probe_read_user_str(&val.fname, sizeof(val.fname), (void *)PT_REGS_PARM1(ctx))` 把字符串本体读进暂存表;只存指针在 exec 场景不成立——exec 成功后进程整个换掉地址空间,返回侧解引用旧指针读到的是新地址空间的同地址内容(垃圾或 EFAULT),这正是 execsnoop 把 argv 字符串全放在入口侧读的原因。不需要 fs.h:读的是用户字符串,`_str` helper 不牵涉文件结构体(§7 include 红线说明)。
3. **返回侧拼装事件**:pid 用 `id >> 32`(不用再调 helper,key 里带着);comm 在返回现场读——exec 路径在返回前已 `__set_task_comm`,读到的是新进程名(execsnoop RET 事件 `:213` 同语义);暂存字符串搬进事件用 `bpf_probe_read_kernel(&data.fname, sizeof(data.fname), fp->fname)`(biosnoop `:248` 把暂存进程名搬进事件,同款);`events.perf_submit` 上报后立刻 `infotmp.delete(&id)` 释放槽位——失败分支同样先删再退,槽位不泄漏。
4. **用户态三列输出**:与练习 2 同构——`open_perf_buffer(print_event)` + `while 1: perf_buffer_poll()`,回调里 `.event(data)` 还原后按 `%-8d %-16s %s` 打三列,comm/fname 都走「首个 NUL 截断」取法;`total` 累计,Ctrl-C 后打印。
5. **微缩与 execsnoop 的差距**:execsnoop 用 EVENT_ARG/EVENT_RET 两类事件在 Python 侧攒批拼行(`:282`–`:309`),argv 按 MAXARG 模板展开(`:222`),带 PPID/UID 过滤;本练习单事件、无 argv、固定三列——但「入口存/返回取」「入口读字符串/返回读 comm」两个骨架决策与它同源,读懂本练习再看 §4.1 的 execsnoop 攒批,层次是现成的。

## 验证状态

- 编译级:探针实跑判别级通过(编写环境 x86_64、内核 7.0.0-44、BCC 0.29.1;失败点落在 map 创建 EPERM=加载级权限面,非编译错误,§4.2 opensnoop 同判据),计入 `../../scripts/verify-build.sh` 断言⑨。
- 运行级待验证:编写环境非 root,加载、挂载与回调输出均未实跑;上方「预期输出示例」为教学示例。

## 参考来源

- 基线示例 `book/examples/chapter-10/01-exec-count/` 与练习 2 `../02-perf-stream/`:用户态骨架与通道写法的来源。
- 六件套坐标:`opensnoop-bpfcc:139`/`:150`–`:153`/`:165`/`:218`(暂存表三步、PT_REGS_PARM1)、`execsnoop-bpfcc:213`/`:216`/`:244`–`:245`/`:279`(返回侧 comm、提交、双探针挂载、事件还原)、`biosnoop-bpfcc:248`(map 值 → 事件的内核侧拷贝)。
- 内核源码走读树 v6.6.163:`kernel/trace/bpf_trace.c:218`(`bpf_probe_read_user_str`,BPF_CALL_3)、`kernel/bpf/helpers.c:253`(`bpf_get_current_comm`)。
