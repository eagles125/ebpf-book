# 练习 1:把 execve 计数的 key 扩为 (uid, comm) 二元组

第 10 章课后扩展任务 1(改写类):以 01-exec-count(`../../01-exec-count/`)为基线,把计数 key 从 comm 单维扩为 `struct { u32 uid; char comm[16]; }`,root 与普通用户的 exec 来源分开计数;挂载点、用户态骨架与输出形态与基线同形。

> 防剧透结构:任务与提示在前;`---` 分界线之后才是参考实现思路。建议先只读前半部分、自行实现,再对照后半部分。

## 任务

在 01-exec-count 的基础上完成计数维度扩展:

1. 内核态:key 扩为二元组结构体,uid 用 `bpf_get_current_uid_gid()` 取——注意它返回的是 (uid, gid) 拼成的 64 位,不是 uid 本身;每次 execve 以 (uid, comm) 聚合计数,计数与累加纪律不变。
2. 用户态:输出加 UID 列,仍按次数降序打印;Ctrl-C 后一次输出。
3. 保持基线其余纪律:helper 失败丢弃本事件、try 语义建条目、同步加法累加。

验收标准:

- [ ] `make check` 编译级通过(判别级口径,计入 `../../scripts/verify-build.sh` 断言⑦)。
- [ ] `sudo python3 uid_count.py` 后,root(uid=0)与普通用户的 execve 分别成行——同一进程名在两个 uid 下是两条计数。
- [ ] 能说明 `struct uid_key` 的内存布局(20 字节、无填充)以及字段顺序对布局和 ctypes 取值的影响。

## 提示

只给「会用到什么」,不给写法:

- `bpf_get_current_uid_gid()` 的返回值布局:低 32 位 uid、高 32 位 gid。怎么取出低 32 位?六件套里现成有同款写法(`sed -n '149p' /usr/sbin/execsnoop-bpfcc` 可复核)。helper 语义锚点:走读树 (v6.6.163) `kernel/bpf/helpers.c:233`(`BPF_CALL_0`)。
- key 变成 20 字节后,`BPF_HASH` 的 key_size 由宏按 key 类型解析,不需要手工指定——类型有名字,大小与对齐才有处落笔。
- ctypes 侧整数类型字段直接取值即可;comm 字段仍用「首个 NUL 截断」的取法(基线 README 有说明)。
- 布局推演:`u32` 对齐 4、`char[16]` 对齐 1,先 uid 后 comm 落出的结构多大?字段顺序对调会变吗?

## 环境前提与构建

`python3-bpfcc`(本机 BCC 0.29.1);加载运行需 root,非 root 且 `unprivileged_bpf_disabled=2` 时 `BPF()` 构造在 map 创建处 EPERM 属预期(§4.2 同判据)。编译级验证与基线同款:`make check`(无 root 可跑,判别规则见基线 README「验证状态」)。

```bash
cd book/examples/chapter-10/exercises/01-uid-dim
make check

# 加载运行(需 root;Ctrl-C 结束并打印)
sudo python3 uid_count.py
```

## 预期输出示例

(预期输出示例 / 运行级待验证)

```text
Tracing execve... Hit Ctrl-C to end.
^C
UID    COMM                COUNT
1000   bash                   12
0      systemd-timesyn         3
```

同一进程名(如 root 与用户各跑过一次 bash)会拆成两条——key 不同即条目不同;这正是本练习与基线的唯一语义差别。

---

## 参考实现思路

以下思路对应本目录内的参考实现(`uid_count.py`),建议自行实现后再对照:

1. **key 扩形(`struct uid_key`)**:`{ u32 uid; char comm[16]; }` 命名结构体——基线 key 教学点的延续:类型有名字,宏才能按类型解析 key_size(20),补零约定与截断语义才有处落笔。u32 对齐 4、char[16] 对齐 1,uid 在 0–3、comm 在 4–19,共 20 字节、无尾部填充;字段顺序对调 size 不变,但「整数在前」让 ctypes 侧 `k.uid` 直接可读,comm 仍走 `.value` 截断。
2. **uid 取法**:`execsnoop-bpfcc:149` 同款 `bpf_get_current_uid_gid() & 0xffffffff`——与上 32 位 gid 相与清零取低 32 位。用位与而非强转,与六件套坐标同形、意图更显性。
3. **其余与基线逐字一致**:include 红线(ptrace.h+sched.h)、helper 失败丢弃、`lookup_or_try_init` 建条目、`__sync_fetch_and_add` 累加、Ctrl-C 降序打印——全部不变;变的只有 key 结构、一次 helper 调用与输出列。正因控制面/数据面靠 map 解耦,扩 key 维度不需要动挂载与主循环。
4. **map 条目形态的变化**:基线一张「进程名 → 次数」表,本练习一张「(uid, 进程名) → 次数」表——条目数上界从「进程名数」变为「uid × 进程名」组合数,聚合粒度变细是 key 扩维的固有代价,README 任务第 2 条的验收就是看这个拆分。

## 验证状态

- 编译级:探针实跑判别级通过(编写环境 x86_64、内核 7.0.0-44、BCC 0.29.1;失败点落在 map 创建 EPERM=加载级权限面,非编译错误,§4.2 opensnoop 同判据),计入 `../../scripts/verify-build.sh` 断言⑦。
- 运行级待验证:编写环境非 root,加载、挂载与输出均未实跑;上方「预期输出示例」为教学示例。

## 参考来源

- 基线示例 `book/examples/chapter-10/01-exec-count/`:本练习的改造对象,§7 逐段走读的同款结构。
- 内核源码走读树 v6.6.163:`kernel/bpf/helpers.c:233`(`bpf_get_current_uid_gid`,uid/gid 拼接语义)。
- 六件套坐标:`execsnoop-bpfcc:149`(uid 低 32 位取法同款;`:199` 为返回侧同款)。
