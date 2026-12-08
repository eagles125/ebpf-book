# 第 10 章课后扩展任务总览

本章三项课后扩展任务,按「改写 → 新增 → 综合」由浅入深编号(任务编号即目录编号)。三项均以 `../01-exec-count/`(§7 自定义程序,正文与实物同一坐标)为基线,统一 BCC Python 栈(无 libbpf 构建链,`make check` 即编译级探针),分别落在计数 key 维度、事件通道、挂载点与事件结构三个扩展方向上。

## 任务总览

| 任务 | 扩展维度 | 任务描述 | 基线示例 | 参考实现 |
|---|---|---|---|---|
| 1 | 计数 key 维度 | execve 计数从 comm 单维扩为 (uid, comm) 二元组,root 与普通用户的 exec 来源分开计数 | 01-exec-count | `01-uid-dim/` |
| 2 | 事件通道 | 计数 map 的一次性输出 → perf buffer 逐事件流式上报,回调实时打印,计数语义落到用户态 | 01-exec-count | `02-perf-stream/` |
| 3 | 挂载点与事件结构 | kprobe+kretprobe enter/exit 关联 + `bpf_probe_read_user_str` 读 filename + 三列流式输出 | 01-exec-count(§4.1 execsnoop 走读) | `03-mini-exec-snoop/` |

三项与基线/走读工具的口径区分(各练习 README 内有展开):练习 1 与基线的差别只在 key 结构与一个 helper 调用,挂载、计数纪律与输出形态不变;练习 2 与基线的关系是「同一事件源换通道」——呼应第 9 章练习 3 的 ringbuf→perf 迁移,这里是 BCC 侧写法,聚合(map)与流(perf buffer)两种模型的取舍是主要教学点;练习 3 与 execsnoop 的关系是微缩——保留 enter/exit 关联骨架与三列输出,裁掉 argv 拼装、双事件攒批与模板替换。

## 防剧透阅读法

每项练习的 README 都按「**任务在前、参考实现思路独立成节放在后部**」组织,以一条 `---` 分界线隔开:

1. **先只读分界线之前**:任务(含验收标准)、提示(只给「会用到什么」)、环境前提与构建、预期输出示例——据此自行设计并实现;
2. **做完再对照分界线之后**:参考实现思路逐条解释本目录内参考代码的取舍与理由,用作自查与进阶讨论的起点。

直接阅读参考实现等于放弃练习价值——三项任务的验收标准都写在对应 README 的「任务」一节,可先按标准自测。

## 构建命令

各练习在其目录内 `make check` 即可(纯 Python 程序,无构建产物;check = 编译级探针):

| 练习 | 基线 | 语言栈 | 编译级验证 | 运行 |
|---|---|---|---|---|
| `01-uid-dim/` | 01-exec-count | Python / BCC | `cd 01-uid-dim && make check` | `sudo python3 uid_count.py` |
| `02-perf-stream/` | 01-exec-count | Python / BCC | `cd 02-perf-stream && make check` | `sudo python3 perf_count.py` |
| `03-mini-exec-snoop/` | 01-exec-count | Python / BCC | `cd 03-mini-exec-snoop && make check` | `sudo python3 mini_exec_snoop.py` |

运行任何练习都需要 root(加载与挂载);非 root 且 `unprivileged_bpf_disabled=2` 时 `BPF()` 构造在 map 创建处 EPERM 属预期(§4.2 opensnoop 同判据,不是故障)。安全警告:本节练习均为只读观测(kprobe/kretprobe,不修改内核行为);但加载未经验证的 eBPF 程序会占用内核资源并影响系统状态,只应在实验环境操作,勿在生产主机随意加载。

一键全量编译级验证:`bash ../scripts/verify-build.sh`(断言①–⑨:00-env 自检 + 六件套路径 + 基线/缺口探针两支与目录探测负路径 + 01-exec-count + 三项练习逐项编译级探针)。

## 验证状态汇总

| 练习 | 编译级 | 运行级 |
|---|---|---|
| 01-uid-dim | 探针实跑判别级通过(编写环境 x86_64、内核 7.0.0-44、BCC 0.29.1;失败点落在 map 创建 EPERM,§4.2 同判据) | 待验证 |
| 02-perf-stream | 探针实跑判别级通过(同上;`BPF_PERF_OUTPUT` 落到内核即 perf event array map,判别口径相同) | 待验证 |
| 03-mini-exec-snoop | 探针实跑判别级通过(同上) | 待验证 |

统一口径:编写环境为非 root(`unprivileged_bpf_disabled=2`),三项练习均未执行加载、挂载与运行,各 README 的「预期输出示例」均为教学示例;编译级「判别级」的含义与判别规则见基线 README(`../01-exec-count/README.md`「验证状态」节)——探针逐字原样跑,失败点落在 map 创建 EPERM 而非编译错误即计编译级通过,与 §4.2 opensnoop「通过档」同一判据。
