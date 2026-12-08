# 第 10 章 BCC 工具集

> 本章走 BCC(BPF Compiler Collection,BPF 编译器集合)前端路线:内嵌 C 以字符串形式住在 Python 脚本里,脚本每次运行时由 clang 前端现场编译、经 `bpf()` 系统调用加载。全章环境按五层组织,验证按三档口径([1] 编译级/[2] 加载级/[3] 走读级)标注;加载运行一律「预期输出示例/运行级待验证」,非 root 可复现的编译错误与失败点按「本机非 root 实测输出」如实引用。与第 9 章 libbpf/CO-RE 路线的分工与取舍在第 8 节专述。

## 学习目标

完成本章后,读者应能够:

- 说清 BCC 全链五环——内嵌 C 源与拼装、前端 clang 编译、`bpf()` 加载、kprobe/tracepoint 挂载、map/perf buffer 输出——并指出每环在六件套脚本中的真实行号坐标。
- 区分 BCC 运行时编译与第 8 章 CO-RE 预编译、第 9 章三步构建链的本质差异:编译时机、类型信息来源、交付形态与失败面。
- 按五层(依赖/编译/部署/运行/效果)装齐 BCC 环境,并用 [`00-env/check-env.sh`](../examples/chapter-10/00-env/) 判定本机落在哪一档。
- 读懂并改写 BCC 内嵌 C:include 纪律、`BPF_*` 宏、`syscall__` 前缀约定与模板替换,会跑最小编译探针并对失败归因。
- 认识 Python 绑定核心 API(`BPF()`、`attach_kprobe`、`get_syscall_fnname`、`get_table` 等)在六件套里的真实用法,为第 7 节自定义程序打底。

## 本章导读

第 9 章走的是 libbpf/CO-RE 这条现代主线:开发期一次编译出 `.bpf.o`,加载期靠 BTF 重定位适配内核(机制见第 8 章)。本章换一条更早、也更容易上手的路线——BCC:把 BPF 的 C 代码直接写成 Python 字符串,工具一启动,BCC 内嵌的 clang 就在目标机上编译、加载、挂载。写即用的便利,代价是每次运行都依赖目标机内核头——本章两处真实的编译缺口(`fs.h`、`ns_common.h`)会把代价演给你看。

本章的走读样本是发行版包真实安装的六件套脚本:`/usr/sbin` 下的 `execsnoop-bpfcc`(进程 exec)、`opensnoop-bpfcc`(文件打开)、`biolatency-bpfcc`(块 IO 延迟直方图)、`biosnoop-bpfcc`(块 IO 逐笔)、`tcpconnect-bpfcc`(TCP 连接)、`tcptracer-bpfcc`(TCP 连接生命周期)——同目录 128 件 `*-bpfcc` 工具的六件代表。正文引用一律用「文件路径:行号」坐标(行号按 bpfcc-tools 0.29.1 核对,`sed -n` 可复核),内核侧锚点一律钉 (v6.6.163)。

验证口径先行声明(全章通用):本机非 root(uid=1000)、`kernel.unprivileged_bpf_disabled=2`、tracefs 0700 root-only,一切加载运行按**预期输出示例/运行级待验证**表述;非 root 可复现的部分——前端编译、编译错误原文、EPERM 失败点——按**本机非 root 实测输出**如实摘录,可用 [`00-env/check-env.sh`](../examples/chapter-10/00-env/) 一键复核,三档结论出处见第 2 节层⑤。自检输出里的**`预期-FAIL`** 行前缀标记「按基线预期应当失败、失败即缺口成立」的探针,不是故障——第 3 节有完整用法。

章节顺序:§1 架构与运行时编译 → §2 安装与内核头(五层)→ §3 内嵌 C 与绑定 → §4/§5 六件套逐件走读 → §6 生命周期可视化 → §7 自定义 BCC 程序 → §8 路线取舍 → §9 排错。

## 实验目录(已落地)

本章的走读对象是发行版包安装的系统脚本,`book/examples/` 不复制其副本;示例资产含环境自检、自定义程序、三项练习与章级机检:

```text
book/examples/chapter-10/
  00-env/check-env.sh            五段环境自检 + 三档结论([1] 编译级/[2] 加载级/[3] 走读级)
  01-exec-count/                 自定义程序 exec_count(§7 逐段走读)
  exercises/                     三项练习(uid 维度/perf 流式/mini-exec-snoop)参考实现
  scripts/verify-build.sh        章级编译级机检(断言①–⑨,FAIL≠0 时 exit 1)
  README.md                      章级资产总览与验证状态入口
```

均无 root 可复现:`check-env.sh` 只探测、只编译探针、不加载任何 BPF 程序;`verify-build.sh` 在其上做九条断言并给汇总退出码。本机 2026-12-09 复跑:`check-env.sh` exit 0(摘录见 §2/§3),`verify-build.sh` PASS=9 FAIL=0。

## 1. BCC 架构与运行时编译

本节是纯概念节,不设动手实践清单;自测采用思辨式,答案都能在本节五环与对照表里找到。

### 1.1 全链五环:从字符串到输出

以 execsnoop 为主线,一条 BCC 工具的静态结构可以拆成五环,每环都指得到真实行号。

**环 1 源与拼装:内嵌 C 以字符串住在脚本里。** execsnoop 的 BPF 程序从 `/usr/sbin/execsnoop-bpfcc:102` 的 `bpf_text = """` 开始,三引号字符串里是一段受限 C:`#include <uapi/linux/ptrace.h>`(`:103`)在首,`BPF_PERF_OUTPUT(events);`(`:124`)声明事件通道,`int syscall__execve(struct pt_regs *ctx,`(`:143`)是入口。字符串不是死的:`:222` 的 `replace("MAXARG", ...)` 按 `--max-args` 展开参数上限,UID/PPID 过滤器按需插入(`:225`/`:231`),容器过滤器整段前置(`:236`)。biolatency 更进一步,直方图声明本身是拼出来的——`storage_str += "BPF_HISTOGRAM(dist, disk_key_t);"`(`biolatency-bpfcc:202`,按 `-D`/`-F` 分派),`BPF_ARRAY(extension, ext_val_t, 1);`(`:241`)按 `-e` 追加;opensnoop 用前置 `#define FULLPATH\n`(`opensnoop-bpfcc:298`)打开全路径分支。参数进字符串,是编译只能发生在运行时的根因。

**环 2 前端编译:libbpfcc 内嵌 clang。** 拼装完的字符串交给你看得见的那一行——`b = BPF(text=bpf_text)`(`/usr/sbin/execsnoop-bpfcc:242`;六件套同形:`opensnoop-bpfcc:387`、`biolatency-bpfcc:270`、`biosnoop-bpfcc:335`、`tcpconnect-bpfcc:530`、`tcptracer-bpfcc:637`)。`BPF(text=...)` 由 python3-bpfcc 交到 libbpfcc,C 文本被送进内嵌的 clang 前端,按 BPF 目标编出指令、map 声明与 license 段。系统 PATH 里的独立 clang(Ubuntu clang 18.1.3,本机实测)是第 9 章那条链的工具——BCC 环 2 吃的是库里的 clang。

**环 3 加载:一次 `bpf()` 系统调用。** 编译产物由 libbpfcc 组装成 `BPF_PROG_LOAD` 命令走 `bpf()`:内核侧总入口是 `kernel/bpf/syscall.c:5725` 的 `SYSCALL_DEFINE3(bpf, ...)`(v6.6.163),程序加载分派在 `:2596` 的 `bpf_prog_load()`(v6.6.163)。verifier 在这一环把关,第 3 章的机制全部适用。加载与挂载是纯内核操作,本机非 root 且 `kernel.unprivileged_bpf_disabled=2`,此后的动作只能按预期档表述。

**环 4 挂载:kprobe/kretprobe/tracepoint。** execsnoop 两行:`execve_fnname = b.get_syscall_fnname("execve")`(`:243`)解析当前内核的 execve 入口符号,`b.attach_kprobe(event=execve_fnname, fn_name="syscall__execve")`(`/usr/sbin/execsnoop-bpfcc:244`)把函数挂上去,`attach_kretprobe`(`:245`)挂返回侧。块 IO 两件走符号与 tracepoint 双轨:`biolatency-bpfcc:282` 的 `b.attach_tracepoint(tp="block:block_io_start", ...)`,符号侧 `:273` 的 `__blk_account_io_start` 与 `:275` 的 `blk_account_io_start` 按符号在场性二选一——符号名随内核演进,§9 有判别法。

**环 5 输出:map 与 perf buffer。** execsnoop 在 Python 侧 `b["events"].open_perf_buffer(print_event)`(`:317`)注册回调,`while 1:` 主循环里 `b.perf_buffer_poll()`(`:320`)驱动,回调里 `b["events"].event(data)`(`:279`)把字节流还原成结构体。统计型工具换 map 直读:`dist = b.get_table("dist")`(`biolatency-bpfcc:374`)后周期性 `print_log2_hist`(`:398`);计数型如 tcpconnect 用 `b["ipv4_count"]`(`tcpconnect-bpfcc:551`)读聚合 map。

```text
Python 脚本                        内核(实锚 kernel/bpf/syscall.c,v6.6.163)
bpf_text = """...C...""" + 拼装(环 1)
        |
        v
BPF(text=...)(环 2) ──编译──► libbpfcc 内嵌 clang
        |
        v
bpf() 加载(环 3) ─────────► SYSCALL_DEFINE3(bpf)
        |                    bpf_prog_load → verifier
        v
attach kprobe/tracepoint(环 4) ─► 事件现场
        |
        v
poll / get_table(环 5) ◄─事件── perf buffer / map
```

五环里只有环 1、环 2 无 root 可复现——本节所有行号坐标读者都可当场 `sed -n` 验证;环 3 起是加载级,权限矩阵在第 2 节层①。

### 1.2 运行时编译:与 CO-RE、三步链的本质差异

BCC 的「运行时编译」同时改写了工具链的三个坐标。第一个是**编译时机**:第 9 章「3. eBPF 开发环境搭建」层②的三步构建链(`clang -g -target bpf` → `bpftool gen skeleton` → `gcc` 链接 loader)在 `make` 时走完,产物 `.bpf.o` 定死;BCC 把编译搬进脚本启动的那一刻,参数改一个、字符串变一次,clang 就重跑一次——biolatency 带 `-D` 与不带 `-D` 编出来的就是两个程序。第二个是**内核类型信息来源**:libbpf/CO-RE 路线编译期吃 `vmlinux.h`(由内核 BTF 生成,机制第 8 章已拆),加载期做字段重定位,一次编译到处运行;BCC 编译期直接吃目标机内核头(`/usr/src/linux-headers-$(uname -r)`),要读哪个结构体就 include 哪个头,可移植性让位给「头文件在场且自洽」。第三个是**交付形态**:BCC 交付的是 Python 源码本身,发一个脚本就是发一个工具,无产物落盘;libbpf 路线交付编译产物加 loader。三组合起来,失败面就清楚了:凡内核头不在场、不自洽,环 2 当场失败——预告见 1.3,探针与归因在 §3,排错在 §9。

| 维度 | BCC(本章) | libbpf/CO-RE(第 8、9 章) |
|---|---|---|
| 编译时机 | 运行时:每次启动现场编译 | 开发期:`make` 一次编出 `.bpf.o` |
| 类型来源 | 目标机内核头 `/usr/src/linux-headers-$(uname -r)` | `vmlinux.h`(BTF 生成)+ 加载期重定位 |
| 交付形态 | Python 源码即交付,无产物落盘 | `.bpf.o` + skeleton + loader |
| 可移植性 | 依赖目标机头文件在场且自洽 | 一次编译,到处运行 |
| 典型失败面 | 内核头缺口/头文件不自洽(§3 实证) | BTF 缺失、重定位失败(第 8 章) |

### 1.3 两类编译缺口:先行预告

运行时编译「每台机器都要再编译一次」不是抽象风险,本机就有活例,自检脚本按工具分了三档:execsnoop/biolatency/biosnoop 在环 2 被内核头 `include/linux/fs.h` 的 `static_assert` 挡住;tcpconnect/tcptracer 同样停在环 2,错误落在 `include/linux/ns_common.h`(`no member named 'ns_id'`);opensnoop 环 2 通过,失败点后移到环 3 的 map 创建 EPERM(权限面,非编译面)。同一台机器、同一套包,六件套三种境遇——「BCC 的成败系于目标机内核头」由此成立。§3 用三支最小探针复现并归因;逐工具的错误原文在 §4/§5;修复路径在 §9。

**检查点**(自测后看提示):

1. 同一个 opensnoop,为什么 BCC 版每次运行都要编译,而第 9 章示例 `make` 一次就够?——提示:编译时机;BCC 的 C 在脚本字符串里,参数会改写字符串(`:222`/`:298`),编译只能发生在参数已知之后;libbpf 的 `.bpf.o` 开发期已定死。
2. 全链五环里,哪几环无 root 也能走通?哪几环必然 root?——提示:环 1、2 是字符串加工与前端编译,§3 探针将实跑证明;环 3 起是 `bpf()`/挂载/读取,`kernel.unprivileged_bpf_disabled=2` 下非特权彻底禁用。
3. 「BCC 依赖内核头」与第 8 章「CO-RE 依赖 BTF」各在链路哪一环起作用?——提示:类型信息来源;BCC 在环 2 吃 `/usr/src` 头文件,缺了当场编译失败;CO-RE 编译期只需 `vmlinux.h`,加载期才做重定位,失败面后移。

## 2. 安装与内核头要求(五层)

环境说明按五层组织:**依赖**(要装什么)、**编译**(编译层在哪)、**部署**(装到哪、叫什么)、**运行**(怎么调、什么权限)、**效果**(跑起来看什么)。五层结构与第 9 章「3. eBPF 开发环境搭建」同源,本章适配到 BCC:最大的一处不同在层②——BCC 没有显式编译步骤,运行时编译兼任编译层,内核头因此前移成层①的硬依赖。逐层落到命令、表与 [`check-env.sh`](../examples/chapter-10/00-env/) 的对应段。

### 2.1 层① 依赖:bpfcc 三包、内核头与权限矩阵

Ubuntu 上的一组实测(dpkg 原文):

| 包 | 本机版本(dpkg -l 实测) | 角色 |
|---|---|---|
| bpfcc-tools | 0.29.1+ds-1ubuntu7 | 128 件 `*-bpfcc` 工具(六件套所在) |
| libbpfcc | 0.29.1+ds-1ubuntu7 | C 库:内嵌 clang 前端与加载器(环 2/3 的本体) |
| python3-bpfcc | 0.29.1+ds-1ubuntu7 | Python 绑定(`import bcc`,`BPF()` 所在) |
| liblua-bpfcc | 未安装 | Lua 绑定,缺位(§3.4 按方法论级表述) |
| linux-headers-7.0.0-44-generic | 在场 | 环 2 编译 include 的真实来源 |

自检脚本①段把它做成无 root 可复现的探测(本机 2026-12-08 复跑摘录,输出如实保留):

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 摘录:① 段
== ① BCC 包与绑定(dpkg -l 三包版本 + python3 绑定 import bcc 版本输出) ==
OK    bpfcc-tools 0.29.1+ds-1ubuntu7(dpkg -l)——BCC 资产三件套齐
OK    libbpfcc 0.29.1+ds-1ubuntu7(dpkg -l)——BCC 资产三件套齐
OK    python3-bpfcc 0.29.1+ds-1ubuntu7(dpkg -l)——BCC 资产三件套齐
INFO  liblua-bpfcc(Lua 绑定)未安装——Lua 路线一律按方法论级表述(与基线一致)
OK    python3 绑定 import bcc 成功(bcc.__version__=0.29.1)——⑤ 编译级探针的运行时
```

`INFO` 行说明 Lua 绑定缺位:不影响本章任何可实测内容,§3.4 按方法论级给边界。

内核头包与内核同源命名:`linux-headers-$(uname -r)`。本机 `/usr/src` 下同时有三个版本的头目录(6.11.0-28、7.0.0-42、7.0.0-44,`ls /usr/src` 实测),**生效的是与运行内核一致的那一个**——`/lib/modules/$(uname -r)/build` 符号链接指向谁,clang 前端的 include 就落在谁。

权限矩阵把「谁能走到环 3」说死:

| 主体 | 权限 | 能到哪一环 |
|---|---|---|
| root | 无限制 | 全五环,加载运行可实测 |
| 非 root + `CAP_BPF`+`CAP_PERFMON` | 能力集 | 视内核策略,通常可加载(本机未配置) |
| 非 root(本机档) | `unprivileged_bpf_disabled=2` | 环 1、2 可复现;环 3 起彻底禁用 |

自检④段给出判定依据(摘录):

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 摘录:④ 段
== ④ 权限档(加载级三档结论的判据) ==
OK    当前非 root(uid=1000)——本章设计档:编译级三支探针与全部机检无 root 可复现
OK    kernel.unprivileged_bpf_disabled=2(与基线一致:非特权加载彻底禁用,[2] 加载级全部预期档)
OK    /sys/kernel/tracing 权限位 700(root-only,tracefs 非 root 不可达——与基线一致)
```

三行分别锁死三件事:uid 档位、非特权加载开关、tracefs 可达性。第 9 章层③说过 `kernel.unprivileged_bpf_disabled=2` 意味着不存在「不 root 降级运行」的路径,本章同口径。

### 2.2 层② 编译:没有编译步骤的编译层

BCC 工具没有构建步骤——没有 `make`,没有产物落盘。环 2 运行时编译兼任编译层,前提只有两个:前端与头,自检③段测的就是它们(摘录):

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 摘录:③ 段
== ③ 工具链与内核头(BCC 编译的真实前提) ==
OK    clang 在场(Ubuntu clang version 18.1.3 (1ubuntu1))——BCC 前端编译实际走 libbpfcc 内嵌 clang,系统 clang 供独立编译与教学演示
OK    内核头目录 /usr/src/linux-headers-7.0.0-44-generic 在场——BCC 编译 include 的真实来源
OK    /lib/modules/7.0.0-44-generic/build 在场(→ /usr/src/linux-headers-7.0.0-44-generic)——内核头链接链成立
```

注意第一行的括注:系统 PATH 里的 clang 是第 9 章三步链的 clang;BCC 环 2 走的是 libbpfcc 内嵌 clang——装不装 clang 包不影响 BCC 工具能否编译,装 libbpfcc 才影响。**内核头才是编译层的命门**:头目录不在场,BPF 文本里每个 `#include <linux/...>` 都落空;头在场但不自洽,编译停在断言或成员错误——本机两类缺口属于后者,§3.2 给探针实证。

### 2.3 层③ 部署:/usr/sbin 安装位与 `-bpfcc` 后缀

`dpkg -L bpfcc-tools` 显示 128 件工具全部落在 `/usr/sbin/`,统一带 `-bpfcc` 后缀。后缀是 Ubuntu 打包的避让约定:同目录并存着 bpftrace 语法的同名工具(`execsnoop.bt` 等 39 个 `.bt` 文件,`ls /usr/sbin` 实测;bpftrace 是第 11 章主角,此处一句带过)。`/sbin` 是 usrmerge 符号链接(`/sbin -> usr/sbin`,`ls -la /` 实测),双目录探测命中的是同一组文件。

对使用者的直接影响是**裸名不在 PATH**:`command -v execsnoop` 无输出、`command -v execsnoop-bpfcc` 命中 `/usr/sbin/execsnoop-bpfcc`(本机实测,非 root 的 PATH 本身含 `/usr/sbin`)。原因不在 PATH,而在裸名这个文件根本不存在——包只装 `-bpfcc` 后缀名。本书统一全路径调用,坐标即命令,顺带消除同名歧义。

### 2.4 层④ 运行:全路径命令与常用选项总览

六件套统一「全路径 + 选项」调用。常用选项一表总览(每格都取自本机 `--help` 实测的 usage 行):

| 工具(全路径) | 一句话用途 | 常用选项(usage 摘) |
|---|---|---|
| `/usr/sbin/execsnoop-bpfcc` | 跟踪 exec() | `-x` 含失败、`-T/-t` 时间、`-U` UID 列、`--max-args` |
| `/usr/sbin/opensnoop-bpfcc` | 跟踪 open() | `-x` 仅失败、`-n` 进程名、`-d` 时长、`-e` 扩展列、`-F` 全路径 |
| `/usr/sbin/biolatency-bpfcc` | 块 IO 延迟直方图 | `[interval] [count]` 间隔统计、`-m` 毫秒、`-D` 分盘、`-Q` 含排队 |
| `/usr/sbin/biosnoop-bpfcc` | 块 IO 逐笔 | `-Q` 含排队、`-d` 定盘、`-P` 顺序/随机模式 |
| `/usr/sbin/tcpconnect-bpfcc` | TCP 连接事件/计数 | `-t` 时间、`-p` PID、`-P` 端口、`-c` 聚合计数、`-d` 关联 DNS |
| `/usr/sbin/tcptracer-bpfcc` | TCP 连接生命周期 | `-t`、`-p`、`-N` 网络命名空间、`-v` 含 ns 列 |

两类运行形态:事件流式(execsnoop/opensnoop/biosnoop/tcpconnect/tcptracer,前台持续打印,Ctrl-C 退出即卸载)与间隔统计式(biolatency `1 10` = 每秒一条直方图、共十条)。权限档声明沿用层①矩阵:本机全部运行按**预期输出示例/运行级待验证**表述;编译错误原文与 EPERM 失败点非 root 可复现,按**本机非 root 实测输出**摘录。

### 2.5 层⑤ 效果:预期输出示例与三档标注约定

以 execsnoop 为例,列格式由 `/usr/sbin/execsnoop-bpfcc:254` 的格式串定义:

```text
PCOMM            PID     PPID    RET ARGS
```

满足层①–③的特权机上,`sudo /usr/sbin/execsnoop-bpfcc` 应看到形如下面的输出(**预期输出示例/运行级待验证**,本机非 root 未实跑加载;列宽对齐 `:254` 格式串,数值为示意):

```text
PCOMM            PID     PPID    RET ARGS
ls               31337   3202      0 /usr/bin/ls --color=auto -l
```

`RET` 是 execve 返回值,`-x` 可把失败(`RET < 0`)也显出来。各工具的完整输出判读在 §4/§5 逐件展开,这里立两条全章约定。**其一,三档标注**:加载运行一律「预期输出示例/运行级待验证」;非 root 可复现的失败(编译错误、EPERM)标「本机非 root 实测输出」;未安装/未实行的路线标「方法论级」。**其二,三档结论来自脚本**:`check-env.sh` 末段一次给出(摘录,`[1]` 行行末括注略):

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 摘录:末段结论
[1] 编译级  PASS  前端 clang 可用(基线探针 OK)+ 两支缺口探针按基线预期失败——与基线一致:opensnoop 编译通过(失败点 map 创建 EPERM)而五个工具被内核头缺口挡住……(行末括注略)
[2] 加载级  预期  非 root + kernel.unprivileged_bpf_disabled=2 + /sys/kernel/tracing 0700——全部加载运行按「预期输出示例/运行级待验证」档表述;非 root 可复现的编译错误原文与 EPERM 失败点按「本机非 root 实测输出」如实标注
[3] 走读级  PASS  六件套脚本(-bpfcc 后缀,sbin 双目录)与 v6.6.163 走读树在场——六件套行数与源码行号走读可本机复现
```

### 2.6 跨发行版安装表

| 发行版 | BCC 包(口径见下) | 内核头 | 本机状态 |
|---|---|---|---|
| Ubuntu 24.04(本机) | bpfcc-tools / libbpfcc / python3-bpfcc | linux-headers-$(uname -r) | **实测**:三包 0.29.1+ds-1ubuntu7,头目录与 build 链接在场 |
| Debian | 与 Ubuntu 同源的 deb 包(bpfcc-tools 等),按各发行版官方文档口径 | linux-headers-$(uname -r) | 方法论级 |
| Fedora / RHEL | rpm 系按官方文档口径(bcc-tools 等命名随发行版版本而异) | kernel-headers / kernel-devel | 方法论级 |
| Arch | 按官方仓库口径的 bcc 工具包 | linux-headers | 方法论级 |

非 Ubuntu 行一律**按各发行版官方文档口径,本机仅 Ubuntu 可证**;判读方法跨发行版通用——`import bcc` 报版本、`ls /usr/src` 认头目录、`/usr/sbin` 认 `-bpfcc` 后缀,再跑一次 `check-env.sh`(其 dpkg 探测在非 deb 系会按缺包 FAIL,属预期判读)。

**学生动手**(示例资产 [`00-env/`](../examples/chapter-10/00-env/);无 root 可复现):

```bash
# ①五段自检 + 三档结论:逐段对照层①–⑤的走读
bash book/examples/chapter-10/00-env/check-env.sh
# ②层③坐标自证:裸名不在 PATH、全路径命中
command -v execsnoop; command -v execsnoop-bpfcc
```

预期看到:①五段逐项 OK/预期-FAIL,末段 [1] PASS/[2] 预期/[3] PASS(本机 2026-12-08 复跑口径);②前者无输出、后者命中 `/usr/sbin/execsnoop-bpfcc`。

**检查点**(自测后看提示):

1. 环境里明明装了 clang 18.1.3,BCC 工具编译为什么不吃它?层②真正的命门是什么?——提示:③段括注;BCC 走 libbpfcc 内嵌 clang,命门是内核头——头不在场 include 落空,头不自洽断言报错。
2. `/sbin` 下也探测到了六件套,它们和 `/usr/sbin` 下的是两份拷贝吗?裸名为什么不在 PATH?——提示:层③;usrmerge 符号链接同一组文件;包只装 `-bpfcc` 后缀名,裸名文件不存在,与 PATH 无关。
3. `kernel.unprivileged_bpf_disabled=2` 与层④「预期输出示例」标注是什么关系?编译错误为什么例外?——提示:前者让加载级在本机无路径可走,只能预期档;编译错误发生在环 2,非 root 可复现,按本机实测摘录。

## 3. 内嵌 C 与绑定

§1 把字符串送进了编译器,本节拆字符串本身怎么写、绑定层怎么用。证据先行:六件套的 C 源码不需要 root 也能整段取出——`--ebpf` 旗标把拼装完的内嵌 C 打印后退出(execsnoop `:97`–`:98` 定义该隐藏选项,`:237`–`:239` 打印并退出),自检脚本称它「源抽取级」探针。本机实测(execsnoop 输出 131 行,摘录):

```console
$ /usr/sbin/execsnoop-bpfcc --ebpf          # 本机非 root 实测输出(摘录;完整 131 行)
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>
#include <linux/fs.h>

#define ARGSIZE  128
...
BPF_PERF_OUTPUT(events);
...
int syscall__execve(struct pt_regs *ctx,
    const char __user *filename,
    const char __user *const __user *__argv,
    const char __user *const __user *__envp)
```

三段正好对应本节三件事:include、`BPF_*` 宏、函数命名约定。

### 3.1 内嵌 C 写法规则

**规则一:include 以「够用」为限。** execsnoop 抽出的源码头三行是 `uapi/linux/ptrace.h` + `linux/sched.h` + `linux/fs.h`(`execsnoop-bpfcc:103`–`:105`)。本机实测把 include 边界量了出来:`uapi/linux/ptrace.h` 单独编译通过,加 `linux/sched.h` 仍通过,加 `linux/fs.h` 即失败,`net/sock.h` 单独也失败(include 链拉入 `ns_common.h`)。本章自定义程序(§7)与练习的 include 集合因此以 `ptrace.h`+`sched.h` 为限,`fs.h`/`net/sock.h` 只出现在缺口探针语境。

**规则二:`BPF_*` 宏声明 map 与事件通道。** 这些宏不是内核 C 的一部分,而是 BCC 前端在编译前展开的声明语法:`BPF_PERF_OUTPUT(events);`(`execsnoop-bpfcc:124`)声明 perf buffer 事件通道——对应第 9 章「9. 捕获进程打开文件信息 perf_event 篇」的 `BPF_MAP_TYPE_PERF_EVENT_ARRAY`,只是声明方式从 libbpf 的 `.maps` 段换成了宏;`BPF_HASH(infotmp, u64, struct val_t);`(`opensnoop-bpfcc:139`)、`BPF_HASH(start, struct start_key);`(`biolatency-bpfcc:108`)、`BPF_HISTOGRAM(dist);`(`biolatency-bpfcc:218`)与 `BPF_ARRAY(extension, ext_val_t, 1);`(`:241`)覆盖 hash、直方图与定长数组三类 map。表名就是宏的参数名,后面 get_table/getitem 靠它对上。

**规则三:`syscall__` 前缀约定。** execsnoop 的入口函数名是 `syscall__execve`(`:143`),不是内核符号表里的 `sys_execve`;挂载时 event 用 `b.get_syscall_fnname("execve")`(`:243`)解析、fn_name 用 `"syscall__execve"`(`:244`)。`syscall__` 前缀是 BCC 的命名约定:C 侧函数名交由 BCC 按本机内核的 syscall 前缀规则对齐,event 侧由 `get_syscall_fnname` 解析成同一符号,两侧落点一致才 attach 成功。opensnoop 可见约定的另一面:`b.get_syscall_prefix().decode() + 'open'`(`opensnoop-bpfcc:291`–`:293`)手工拼符号——前缀随内核版本而变,约定的意义就是不让工具作者硬编码它。

**规则四:模板替换与拼接。** 环 1 已见:`replace("MAXARG", ...)`(`:222`)、UID/PPID 过滤器插入(`:225`/`:231`)、容器过滤器前置(`:236`)、`#define FULLPATH` 前置(`opensnoop-bpfcc:298`)。写自定义程序时,凡「参数决定 C 代码」的场景都走这条路,而不是在 C 里写动态逻辑。

### 3.2 三支最小探针:include 边界与两类缺口

自检脚本⑤段把 include 边界做成三支探针,统一走 `python3 -I -c '... BPF(text=open(argv[1]).read())'`(`00-env/check-env.sh:168`)真实编译、不加载:基线探针只写 `ptrace.h` 加一个空函数(`:180`);fs.h 缺口探针追加 `#include <linux/fs.h>`(`:190`);ns_common 缺口探针追加 `#include <net/sock.h>`(`:200`)。本机复跑摘录:

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 摘录:⑤ 段
== ⑤ 编译级探针三支(python3 -I + BPF(text=…),真实编译、无 root、不触发加载) ==
OK    基线探针(ptrace.h + int t(void *ctx){return 0;})COMPILE OK——BCC 前端 clang 真实编译,编译级-通过档成立
预期-FAIL  fs.h 缺口探针(ptrace.h + linux/fs.h)按基线预期编译失败——首条 error: include/linux/fs.h:2434:15: error: static assertion failed due to requirement 'sizeof(struct filename) % 64 == 0': sizeof(struct filename) % 64 == 0
预期-FAIL  ns_common 缺口探针(ptrace.h + net/sock.h)按基线预期编译失败——首条 error: include/linux/ns_common.h:25:23: error: no member named 'ns_id' in 'struct ns_common'
INFO  基线口径:自定义程序与练习的 include 集合以「ptrace.h+sched.h」为限;fs.h / net/sock.h 等更宽集合会被内核头缺口挡住(见上两支缺口探针)
```

再次强调 `预期-FAIL` 的读法:这两行是「缺口成立」的证明,不是故障;哪天它们意外变成 OK,结论 [1] 就不再成立(脚本会记 FAIL 并计入退出码)。两条 error 原文的行号出自**本机内核头**(linux-headers-7.0.0-44-generic),与走读树 (v6.6.163) 对照恰好说明「头不自洽」是版本特定现象:本机 `include/linux/fs.h:2434` 是 `static_assert(sizeof(struct filename) % 64 == 0);` 所在行,(v6.6.163) 树里 `struct filename` 在 `include/linux/fs.h:2481`、唯一断言在 `:2488` 且措辞是 `offsetof(struct filename, iname) % sizeof(long)`。ns_common 一侧更能说明问题:本机头里 `struct ns_common` 定义在 `include/linux/ns/ns_common_types.h`(成员为 `ns_type`/`stashed`/`ops`/`inum`,无 `ns_id`),而 `include/linux/ns_common.h:25`/`:26` 的内联函数却引用 `ns->ns_id`——同一组头文件内部不自洽,凡 include 链拉入 `ns_common.h` 的程序(`net/sock.h` 经 `netdevice.h:38`、`net_namespace.h:42`)都在 `:25` 报错;(v6.6.163) 树的 `ns_common.h` 从 `:9` 的 `struct ns_common {` 到 `:12` 的 `unsigned int inum;` 都没有 `ns_id` 引用。缺口的布局归因与修复路径(升级 bpfcc、适配头)属排错范畴,§9 逐条展开。

### 3.3 Python 绑定核心 API:六件套真实用法

绑定层是脚本与 BCC 库之间的界面,核心 API 每一个都能在六件套里指到真实用法(行号均已抽验),后续走读节将逐件回到这些行:

| API | 作用 | 六件套真实用法(坐标) |
|---|---|---|
| `BPF(text=...)` | 编译+加载入口 | `execsnoop-bpfcc:242`、`opensnoop-bpfcc:387`、`biolatency-bpfcc:270`、`biosnoop-bpfcc:335`、`tcpconnect-bpfcc:530`、`tcptracer-bpfcc:637` |
| `attach_kprobe(event=, fn_name=)` | 挂内核函数入口 | `/usr/sbin/execsnoop-bpfcc:244`、`tcpconnect-bpfcc:531`(tcp_v4_connect) |
| `attach_kretprobe(...)` | 挂返回侧 | `execsnoop-bpfcc:245`、`tcpconnect-bpfcc:533`–`:534` |
| `attach_tracepoint(tp=, fn_name=)` | 挂 tracepoint | `biolatency-bpfcc:282`、`biosnoop-bpfcc:341` |
| `get_syscall_fnname(name)` | 解析 syscall 符号 | `execsnoop-bpfcc:243` |
| `get_syscall_prefix()` | 解析 syscall 前缀 | `opensnoop-bpfcc:291`–`:293` |
| `get_table(name)` / `b[name]` | 取 map 句柄 | `biolatency-bpfcc:374`、`execsnoop-bpfcc:317`、`tcpconnect-bpfcc:551` |
| `open_perf_buffer(cb)` + `perf_buffer_poll()` | 事件流回调 | `execsnoop-bpfcc:317`、`:320` |

三个用法惯性值得指出。其一,`b["events"]` 与 `b.get_table("events")` 是同一件事的两种写法,表名即内嵌 C 里 `BPF_*` 宏的参数名——C 侧声明与 Python 侧取用靠字符串名字对上。其二,挂载符号不硬编码:`get_syscall_fnname`/`get_syscall_prefix` 负责 syscall 类符号,块 IO 类工具按符号在场性分支(`biolatency-bpfcc:273` 与 `:275` 二选一)。其三,加载与挂载分两步走,失败定位天然分环——§9 按此归因。

### 3.4 Lua 绑定:方法论级

BCC 上游还提供 Lua 绑定(liblua-bpfcc),本机未安装(层①自检 `INFO` 行),本章对它的表述按**方法论级**:存在性与适用场景以 BCC 官方文档口径为准,不给本机实测与命令输出。Python 绑定已覆盖本章全部教学目标,§7 自定义程序与练习全部走 Python。

**学生动手**(无 root 可复现;引用文件均为系统安装位与本仓库资产):

```bash
# ①源抽取:取六件套之一的完整内嵌 C(无 root,不加载)
/usr/sbin/execsnoop-bpfcc --ebpf | head -20
# ②行号坐标复核:正文引用处逐点 sed -n
sed -n '242,245p' /usr/sbin/execsnoop-bpfcc
# ③缺口探针复跑:三支编译探针 + 三档结论
bash book/examples/chapter-10/00-env/check-env.sh
```

预期看到:①131 行内嵌 C 的头 20 行;②`b = BPF(text=bpf_text)` 与 attach 两行;③⑤段「OK + 两条预期-FAIL + INFO」形态。

**检查点**(自测后看提示):

1. execsnoop 的入口函数为什么叫 `syscall__execve` 而不是 `sys_execve`?挂载时两侧各靠什么对齐?——提示:`syscall__` 前缀约定;C 侧函数名按约定交 BCC 对齐,event 侧 `get_syscall_fnname("execve")`(`execsnoop-bpfcc:243`)解析本机符号,`fn_name="syscall__execve"`(`:244`)。
2. 为什么本章自定义程序的 include 以 `ptrace.h`+`sched.h` 为限?把 `<linux/fs.h>` 加进去会发生什么?——提示:⑤段探针边界;fs.h 在本机头 `:2434` 的 `static_assert` 不成立而编译失败——(v6.6.163) 树断言在 `fs.h:2488`、措辞不同;execsnoop 自己就 include 了 fs.h(`:105`),缺口落到工具本体。
3. `b["ipv4_count"]` 和 `b.get_table("dist")` 是两套 API 吗?表名从哪来?——提示:同一查找的两种写法;表名即内嵌 C 里 `BPF_HASH(ipv4_count, ...)`/`BPF_HISTOGRAM(dist)` 宏的参数名。

## 4. 工具走读(一):进程、文件与块 IO

§1.1 以 execsnoop 为主线立了五环,§3 拆了字符串写法与绑定 API,本节把两张地图叠到六件套前四件上,逐件走完整条链。四件统一四段:它解决什么问题→代码逐段走读→学生动手(双路径)→检查点。动手双路径:无 root 实测路径摘录本机真实输出(编译错误原文或 EPERM 失败点,2026-12-08 非 root 实跑、exit=1、不加载任何 BPF 程序),root 预期路径标「预期输出示例/运行级待验证」(§2.5 约定)。四件的编译级证据标签先立此存照(方法论来自 §3.2 三支探针):

- **execsnoop=受阻档、biolatency=受阻档、biosnoop=受阻档**:环 2 停在本机内核头 `include/linux/fs.h:2434` 的 static_assert(错误原文见 4.1;4.3/4.4 各自实跑、同文不重贴)。
- **opensnoop=通过档**:环 2 编译通过,失败点后移到 `BPF(text=)` 内部的 map 创建 EPERM(错误原文见 4.2,失败点判别级证据)。

走读坐标一律「工具名:行号」(bpfcc-tools 0.29.1,`sed -n` 可复核),首次出现给全路径;内核侧锚点钉 (v6.6.163)。

### 4.1 execsnoop:跟踪 exec()——短命进程显形

**它解决什么问题。** 寿命几毫秒的进程最难观察:top 只看到存活者,ps 快照靠调度运气采样。execsnoop(`/usr/sbin/execsnoop-bpfcc`,322 行)把挂点放在 execve 的入口与返回,进程一「变身」就上报。两个常见误区:其一,它不跟踪 fork/vfork——只挂 execve;好在 shell 的每条外部命令最终都落到 execve,「敲过的命令」看得见;其二,`RET` 列不是进程退出码,而是 execve 的返回值,负数即 exec 失败,`-x` 把失败行也显出来(§2.4 表:`-x` 含失败)。

**C 侧逐段。** 内嵌 C 从 `execsnoop-bpfcc:102` 的 `bpf_text = """` 开始,include 三行 `:103`–`:105`(fs.h 正是本件受阻的根源,§3.1 规则一);`:107` `#define ARGSIZE 128` 定参数单段上限,`:109`–`:112` `enum event_type` 区分两类事件。`:114`–`:122` `struct data_t` 七字段——`pid`(`:161` 以 `bpf_get_current_pid_tgid() >> 32` 填,用户态 PID 即内核 tgid)、`ppid`(`:167` 取 `task->real_parent->tgid`,个别内核为 0 时 Python 侧回退查 /proc)、`uid`、`comm`、`type`、`argv`、`retval`;`:124` `BPF_PERF_OUTPUT(events);` 声明事件通道(§3.1 规则二)。入口探测 `syscall__execve`(`:143`,命名约定 §3.1 规则三)把 filename 与 argv 逐段搬出——两跳读取:`:133`–`:140` `submit_arg` 先用 `bpf_probe_read_user`(`:136`)把 `__argv[i]` 这个**指针值**读进来,`__submit_arg`(`:126`–`:131`)再按指针把**字符串**读进 data(`:128`)并 `events.perf_submit` 上报(`:129`);helper 一次只解一层引用,argv 是「指向字符串的指针数组」故必须两跳。`:178` 的 `for (i = 1; i < MAXARG; i++)` 按 `--max-args` 展开模板(环 1),超限走 `:185` 省略号分支;返回侧 `do_ret_sys_execve`(`:190`)在 `:215` 填 `data.retval = PT_REGS_RC(ctx)`、`:216` 上报。helper 内核实现钉版本:`bpf_probe_read_user` 在 `kernel/trace/bpf_trace.c:181`(BPF_CALL_3,v6.6.163);`bpf_get_current_comm`(`:171` 取进程名)在 `kernel/bpf/helpers.c:253`(v6.6.163,`strscpy_pad` 拷 `task->comm`)。

**Python 侧逐段。** `:222` `replace("MAXARG", ...)` 按 `--max-args` 展开上限;`:224`–`:234` 按选项插入或清空 UID_FILTER/PPID_FILTER 占位符;`:236` 容器过滤器整段前置;`:237`–`:239` `--ebpf` 打印拼装结果即退(§3 源抽取探针的机理,行号构成见检查点 2)。开工三行连发:`:242` `b = BPF(text=bpf_text)`(环 2 编译与环 3 加载都在这一行的调用链里)、`:243` `execve_fnname = b.get_syscall_fnname("execve")` 解析本机符号、`:244`/`:245` `attach_kprobe`/`attach_kretprobe` 分别挂 `syscall__execve` 与 `do_ret_sys_execve`(两侧对齐机理 §3.1 规则三)。输出侧:`:254` 格式串定列,`:279` `b["events"].event(data)` 还原结构体,`:282`–`:309` Python 把同一 pid 的多条 EVENT_ARG 事件攒着、EVENT_RET 到达才拼成一行打出,`:317` `open_perf_buffer(print_event)` 注册回调、`:320` `perf_buffer_poll()` 主循环驱动。

**学生动手**(无 root 实测路径;挂载点符号在场证据一并给出):

```console
$ /usr/sbin/execsnoop-bpfcc          # 本机非 root 实测输出(摘录;clang warning 行略,exit=1)
include/linux/fs.h:2434:15: error: static assertion failed due to requirement 'sizeof(struct filename) % 64 == 0': sizeof(struct filename) % 64 == 0
 2434 | static_assert(sizeof(struct filename) % 64 == 0);
      |               ^~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
...
Exception: Failed to compile BPF module <text>
$ grep -w __x64_sys_execve /proc/kallsyms    # 本机非 root 实测输出
0000000000000000 T __x64_sys_execve
```

归因一句话:错误在环 2 前端编译——本机内核头(7.0.0-44-generic)`fs.h:2434` 的 static_assert 不成立((v6.6.163) 走读树同断言在 `include/linux/fs.h:2488`、措辞不同,§3.2 已对照),编译失败即退出、加载未发生。第二块是挂载点符号在场证据:`:243` 将解析到的 `__x64_sys_execve` 在 /proc/kallsyms 可见(T 符号;非 root 地址置零、符号名在场)。

root 预期路径(`sudo /usr/sbin/execsnoop-bpfcc -x`;**预期输出示例/运行级待验证**,列宽按 `:254` 格式串):

```text
PCOMM            PID     PPID    RET ARGS
systemd-notify   31331   1         0 /usr/bin/systemd-notify --ready
whatever         31340   3202     -2 /tmp/whatever --flag
```

第二行即 `-x` 的教学价值:命令不存在、exec 返回 -2(ENOENT),这个进程从未真正存在,top/ps 永远看不到它。

**检查点**(自测后看提示):

1. argv 为什么要读两跳(`:136` 与 `:128`)?——提示:argv 是「指向字符串的指针数组」,第一跳读指针值,第二跳按指针读字符串;helper 一次只解一层引用。
2. `--ebpf` 输出的第 1–13 行是什么?它与 `bpf_text` 字面量的头三行(`:103`–`:105`)是什么关系?——提示:`filter_by_containers` 桩函数在 `:236` 整段前置,include 三行在输出第 14–16 行;两者都是拼装后 C 源的一部分,只是位置不同——把「`--ebpf` 输出的头三行」与「`bpf_text` 字符串的头三行」混为一谈是常见错。
3. 只看 `:242`–`:245` 与 `:317`/`:320`,execsnoop 覆盖五环里的哪几环?本机非 root 下实际走到哪一环?——提示:`:242` 覆盖环 2+3,`:244`/`:245` 环 4,`:317`/`:320` 环 5;本机在环 2 就死于 fs.h 断言,`unprivileged_bpf_disabled=2` 使环 3 起只能预期档。

### 4.2 opensnoop:跟踪文件打开——六件套唯一的编译通过档

**它解决什么问题。** 「谁打开了这个文件」是性能与安全排查的第一问:配置加载慢常是探测路径太多,盘忙常是有人高频写小文件。opensnoop(`/usr/sbin/opensnoop-bpfcc`,480 行)挂 open/openat/openat2 三路入口加共享返回探针,每笔一行给出 PID/COMM/FD/ERR/PATH。常见误区:两个工具的 `-x` 语义相反——execsnoop 的 `-x` 是**含**失败,opensnoop 的 `-x` 是**仅**失败(§2.4 表两行对照);另外它只报 open 调用本身,「读到了多少内容」是 filetop 类工具的职责。

**C 侧逐段。** 源码分公共块与两套挂载分支。公共块(`opensnoop-bpfcc:114`–`:135`):`struct val_t`(`:114`,id/comm/fname/flags)是入口侧快照,`struct data_t`(`:121`)是返回侧事件,`:135` `BPF_PERF_OUTPUT(events);`。kprobe 分支 `bpf_text_kprobe`(`:138`–`:169`):`:139` `BPF_HASH(infotmp, u64, struct val_t);`——map 选型是哈希表,键取 `bpf_get_current_pid_tgid()` 全 64 位(线程级,避免同进程多线程串档),入口存参数快照、返回侧取表,「入口存、返回取」的教科书形态;`trace_return`(`:141`):`:149` `lookup`、`:150`–`:153` miss 即丢(`// missed entry`)、`:155` `bpf_probe_read_kernel` 读 comm、`:156` `bpf_probe_read_user_str` 读路径字符串(与 4.1 的 `bpf_probe_read_user` 相比 `_str` 变体按 NUL 截断——内核实现 `kernel/trace/bpf_trace.c:218`,BPF_CALL_3,v6.6.163)、`:165` `infotmp.delete` 释放槽位。三路入口(`syscall__trace_entry_open` 头在 `:172` 等)共用这一个 `trace_return`。

**Python 侧逐段。** 拼装比 execsnoop 多一层「符号探测」:`:289` 先 `b = BPF(text='')` 建空对象,只为拿到绑定层方法;`:291`–`:293` 用 `get_syscall_prefix()` 手工拼出 open/openat/openat2 三符号(§3.1 规则三的另一面——前缀不硬编码);`:294`–`:295` `ksymname()` 探测 openat2 在场性、不在场置 None;`:297`–`:298` `-F` 前置 `#define FULLPATH`;`:300`–`:312` kfunc/kprobe 分支(kfunc 路线本机未实测,按方法论级表述);`:314`–`:322` 三入口各配一份 body、共享返回;`:324`–`:345` PID_TID/UID/FLAGS_FILTER 占位符替换;`:347`–`:379` `-F` 把 SUBMIT_DATA 替换为多事件版本(逐级 dentry 上溯拼全路径);`:381`–`:384` `--ebpf`。`:387` `b = BPF(text=bpf_text)` 真正编译;`:388`–`:397` 三路 attach,每路 kprobe+kretprobe 成对、openat2 条件挂。表头格式串在 `:406`。

**学生动手**(无 root 实测路径——四件里唯一走到环 3 的样本):

```console
$ /usr/sbin/opensnoop-bpfcc          # 本机非 root 实测输出(摘录,exit=1)
...4 warnings generated.
could not open bpf map: infotmp, error: Operation not permitted
Traceback (most recent call last):
  File "/usr/sbin/opensnoop-bpfcc", line 387, in <module>
    b = BPF(text=bpf_text)
Exception: Failed to compile BPF module <text>
$ grep -wE '__x64_sys_open|__x64_sys_openat2|do_sys_openat2' /proc/kallsyms    # 本机非 root 实测输出
0000000000000000 T __x64_sys_open
0000000000000000 T __x64_sys_openat2
0000000000000000 t do_sys_openat2
```

归因一句话:全程没有一条 clang `error:` 行——环 2 编译通过(仅 4 条内核头 warning),失败点在 `:387` 的 `BPF(text=)` 内部继续走到的 map 创建:`infotmp`(恰是 `:139` 声明的那张表)创建时 EPERM,即 `kernel.unprivileged_bpf_disabled=2` 下的权限面失败,非编译面。同一行 `:387`,execsnoop 死于编译、opensnoop 死于 map 创建——§1.3 预告的两类缺口至此逐工具落证。第二块是挂载点符号证据:三路入口符号与 openat2 实现核心 `do_sys_openat2` 均在场,`:294` 的探测在 root 下预期全命中。

root 预期路径(`sudo /usr/sbin/opensnoop-bpfcc`;**预期输出示例/运行级待验证**,列宽按 `:406` 格式串):

```text
PID    COMM               FD ERR PATH
4231   cat                 3   0 /etc/hosts
4232   grep               -1  -2 /tmp/does-not-exist
```

FD 是返回的描述符,ERR 为 0 即成功;`-x` 只显示 ERR<0 的失败行(第二行,ENOENT)。

**检查点**(自测后看提示):

1. execsnoop 与 opensnoop 都死在各自脚本的 `BPF(text=)` 行,如何判别失败在不同环节?——提示:看 stderr 行首——clang `error:` 开头是环 2 编译面;`could not open bpf map: ... Operation not permitted` 是环 3 权限面;opensnoop 输出里没有 `error:` 行、只有 warning。
2. infotmp 为什么是 `BPF_HASH` 而事件通道是 `BPF_PERF_OUTPUT`?——提示:入口存/返回取要按 pid_tgid 键做点查与删除(`:149`/`:165`);事件上报走 perf buffer(`:135`)——两种通道职责分开。

### 4.3 biolatency:块 IO 延迟直方图——从逐笔到分布

**它解决什么问题。** 延迟问题先看分布再看均值:99 分位与 1 分位差两个数量级时,均值毫无意义。biolatency(`/usr/sbin/biolatency-bpfcc`,413 行)把每笔 IO 的起止时差打进 log2 直方图按间隔输出(间隔统计式,§2.4)。常见误区:默认测的不是「盘内服务时间」——默认从 `blk_mq_start_request`(请求派发给驱动)起算,不含调度器排队;`-Q` 改从 `blk_account_io_start` 起算才把排队段算进去。另一误区:以为直方图是「内核统计接口」,其实 `BPF_HISTOGRAM` 就是张普通 map,桶键是 log2(微秒)。

**C 侧逐段。** `biolatency-bpfcc:108` `BPF_HASH(start, struct start_key);`——键不是 pid 而是 `dev_t dev + sector_t sector` 二元组(`:101`–`:106`:同一请求起止两侧都要查到同一条目,盘+扇区是请求的天然标识),值是时戳;`:109` `STORAGE` 槽位留给 Python 按选项分派填直方图声明。打点与结算两支:入口 `__trace_req_start`(`:116`–`:123`):`:120` `bpf_ktime_get_ns()` 取时戳、`:121` `start.update` 存表;结算 `__trace_req_done`(`:148`–`:166`):`:153` `lookup`、`:154`–`:156` miss 即丢(`// missed issue`)、`:157` `delta = bpf_ktime_get_ns() - *tsp`、`:159` `FACTOR` 占位符(`:192`–`:197` 按 `-m` 选微秒/毫秒)、`:162` `STORE`(直方图 `atomic_increment`)、`:164` `delete`。每个挂点各配 kprobe/tracepoint 双版本:`trace_req_start`(`:125`,参数从 `struct request` 取)与 `trace_req_start_tp`(`:137`,参数从 `tp_args` 取)共用 `__trace_req_start`。

**Python 侧逐段。** 两处拼装比 4.1/4.2 更深:`:199`–`:219` `storage_str` 按 `-D`/`-F` 分派——`-D` 时 `:202` 追加 `BPF_HISTOGRAM(dist, disk_key_t);`(每盘一张直方图),`-F` 时 `:211` 换 `flag_key_t`,默认 `:218` `BPF_HISTOGRAM(dist);`;`:251`–`:252` 整体替换 STORAGE/STORE 占位符。`:253`–`:256` 是运行时编译的招牌一幕:`BPF.kernel_struct_has_field(b'request', b'rq_disk')` 当场问内核 BTF「request 有没有 rq_disk 字段」,有则把 `__RQ_DISK__` 替换成 `rq_disk`、无则换成 `q->disk`——没有 CO-RE 重定位,就用一次 BTF 查询替代(§1.2 差异的活例)。挂载分支(`:270` `b = BPF(text=bpf_text)` 之后)是六件套最长的兼容链:`-Q` 时 `:272` 探 `__blk_account_io_start`、`:274` 退 `blk_account_io_start`、`:282` 都不在场则挂 tracepoint `block:block_io_start`;默认 `:284`–`:286`:`blk_start_request` 在场才挂(老内核)、`blk_mq_start_request` 必挂;done 侧 `:288`–`:296` 同构。输出侧 `:374` `dist = b.get_table("dist")`、`:398` `print_log2_hist` 画分布。

**学生动手**(无 root 实测路径;挂载点符号在场证据——本机 kallsyms 恰构成「分支怎么走」的判据):

```console
$ /usr/sbin/biolatency-bpfcc          # 本机非 root 实测输出(摘录,exit=1)
include/linux/fs.h:2434:15: error: static assertion failed due to requirement 'sizeof(struct filename) % 64 == 0': sizeof(struct filename) % 64 == 0
$ grep -cw blk_account_io_start /proc/kallsyms; grep -cw blk_mq_start_request /proc/kallsyms    # 本机非 root 实测输出
1
1
$ grep -cw blk_start_request /proc/kallsyms; grep -cw blk_account_io_done /proc/kallsyms    # 本机非 root 实测输出
0
1
```

归因一句话:受阻档,环 2 停在 fs.h:2434 断言(与 4.1 同文,本件独立实跑)。符号判据:`blk_account_io_start`(t)与 `blk_mq_start_request`(T)在场,`blk_start_request` 缺席;`blk_account_io_done` 计到 1 命中的是 `blk_account_io_done.part.0`——`get_kprobe_functions` 按 `re.fullmatch` 匹配符号(实现 `/usr/lib/python3/dist-packages/bcc/__init__.py:760`),`.part.0` 不算精确命中。据此 root 实跑的挂载走向为**预期**(运行级待验证):`-Q` 走 `:274`,默认走 `:286`,done 侧落到 `:296` 的 tracepoint 分支;tracepoint 在场证据:`__traceiter_block_io_start`/`__traceiter_block_io_done` 在 kallsyms 可见。

root 预期路径(`sudo /usr/sbin/biolatency-bpfcc 1 5`;**预期输出示例/运行级待验证**,格式按上游 BCC 文档口径,桶自 0 起列满,此处截中段):

```text
Tracing block device I/O... Hit Ctrl-C to end.
^C
     usecs               : count    distribution
       512 -> 1023       : 43       |*******************************       |
      1024 -> 2047       : 52       |**************************************|
      2048 -> 4095       : 47       |**********************************    |
```

横轴单位默认微秒(`-m` 换毫秒,`:192`–`:197`);`-D` 每盘一张直方图、`-e` 尾部加平均与总笔数(`:240`–`:249` 的 extension 数组)。

**检查点**(自测后看提示):

1. start 表的键为什么是 dev+sector 而不是 pid?——提示:块层完成点的上下文已不是发起进程,盘+扇区(`:101`–`:106`)是同一请求在起止两侧都能重建的标识。
2. `:154`–`:156` 的 `// missed issue` 丢弃策略丢了什么、为什么不猜?——提示:start 未采到(attach 前、间隙)就没有起点时间,猜会把误差混进直方图——教学工具宁缺毋滥;`-Q` 改挂载分支(`:271`–`:282` 对 `:284`–`:286`)而 `-D`/`-F` 改 STORAGE 声明(`:201`–`:219`),选项进 C 的两条不同路径。

### 4.4 biosnoop:块 IO 逐笔延迟——分布之后看个体

**它解决什么问题。** 直方图说「有一撮 IO 很慢」,排查要回答「哪一笔、谁发的、哪个盘、哪个扇区」。biosnoop(`/usr/sbin/biosnoop-bpfcc`,429 行)每笔一行:TIME(s)/COMM/PID/DISK/T/SECTOR/BYTES/LAT(ms)(`:353`–`:359` 表头),`-Q` 加 QUE(ms) 列拆排队段与服务段(语义同 4.3)。两个细节:DISK 列不是 BPF 直接给的盘名——BPF 上报 major:minor,Python 侧读 `/proc/diskstats`(`:363`–`:368`)翻译;逐笔输出量级随负载线性增长,长跑观察分布仍应回 4.3。

**C 侧逐段。** 三张表一个都不能省——`biosnoop-bpfcc:118` `BPF_HASH(start, struct hash_key, struct start_req_t);`(入队打点)、`:119` `BPF_HASH(infobyreq, struct hash_key, struct val_t);`(发起者缓存:完成侧拿不到进程名,必须入口存)、`:120` `BPF_PERF_OUTPUT(events);`;键 `struct hash_key` 为 dev+rwflag+sector(定义在 `:79`–`:83`)。三段逻辑:缓存发起者 `__trace_pid_start`(`:156`–`:171`):`:163` `bpf_get_current_comm` 存进程名(内核实现 4.1 已落锚 `kernel/bpf/helpers.c:253`)、`:165` `##QUEUE##` 占位符(`-Q` 才打发起时戳)、`:168` `infobyreq.update`;入队打点 `trace_req_start`(`:197`–`:213`):`:211` `start.update` 存入队时戳与长度;完成结算 `__trace_req_completion`(`:216` 起):`:225` `start.lookup`、`:226`–`:228` miss 即丢、`:232` `data.delta = ts - startp->ts`(服务段)、`:237` `infobyreq.lookup` 找发起者、`:243` `data.qdelta = startp->ts - valp->ts`(排队段,`-Q`)。kprobe/tracepoint 双版本配对(`:174`/`:185`、`:279`/`:290`)与 4.3 同构。

**Python 侧逐段。** `:335` `b = BPF(text=bpf_text)`;start 侧三分支 `:336`–`:341`(`__blk_account_io_start`→`blk_account_io_start`→tracepoint `block:block_io_start`),结构同 4.3;`:342`–`:344` `blk_start_request` 在场才挂+`blk_mq_start_request` 必挂(入队侧);done 侧 `:345`–`:350`;表头 `:353`–`:359`;`##QUEUE##` 替换在 `:301`–`:304`(关闭时替换成 0,qdelta 恒 0);`:392`–`:421` `print_event` 组装一行;`:424` `open_perf_buffer(print_event, page_cnt=64)`——逐笔高频工具把 perf buffer 页数调大(execsnoop `:317` 用默认),环形缓冲页数不足会丢事件。

**学生动手**(无 root 实测路径;受阻档证据与 4.3 同文):

```console
$ /usr/sbin/biosnoop-bpfcc            # 本机非 root 实测输出(摘录,exit=1)
include/linux/fs.h:2434:15: error: static assertion failed due to requirement 'sizeof(struct filename) % 64 == 0': sizeof(struct filename) % 64 == 0
$ grep -cw blk_account_io_start /proc/kallsyms; grep -cw blk_mq_start_request /proc/kallsyms    # 本机非 root 实测输出
1
1
```

归因一句话:受阻档同 4.3(fs.h:2434 断言,本件独立实跑);挂载点符号证据同 4.3——root 实跑时 start 侧 `:336`–`:341` 预期走 `:338`(`blk_account_io_start` 在场),done 侧预期走 `:350` 的 tracepoint 分支(运行级待验证)。

root 预期路径(`sudo /usr/sbin/biosnoop-bpfcc`;**预期输出示例/运行级待验证**,列宽按 `:353` 格式串):

```text
TIME(s)     COMM           PID    DISK    T  SECTOR     BYTES   LAT(ms)
0.000004    supervisor     1950   xvda1   W 13092560   4096       0.74
0.000178    supervisor     1950   xvda1   W 13092432   4096       0.61
```

`LAT(ms)` 即 `delta/1000000`(`:421`),`-Q` 时行中多一列 QUE(ms)(`:419`–`:420`)。

**检查点**(自测后看提示):

1. QUE(ms) 与 LAT(ms) 各由哪两次打点相减?——提示:发起侧 `:165`(`-Q` 时打 val.ts)到入队 `:211` 相减得 qdelta(`:243`);入队到完成 `:232` 得 delta;`-Q` 关闭时 `##QUEUE##` 替换为 0(`:301`–`:304`)。
2. 完成侧为什么还要查 infobyreq?——提示:完成点在块层回调上下文,`bpf_get_current_comm` 取到的是别的进程;发起者身份必须在入口 `:163`/`:168` 存下。

## 5. 工具走读(二):TCP 连接追踪

四段式续用 §4 口径,对象换成 TCP 两件:tcpconnect(`/usr/sbin/tcpconnect-bpfcc`,582 行)与 tcptracer(`/usr/sbin/tcptracer-bpfcc`,679 行,六件套之最)。两件都挂 connect 的内核函数:前者每笔一行(或 `-c` 聚合),后者串成 connect/accept/close 生命周期。编译级证据标签先立此存照(方法同 §3.2):

- **tcpconnect=受阻档、tcptracer=受阻档**:环 2 停在本机内核头 `include/linux/ns_common.h:25`(`no member named 'ns_id'`;原文见 5.1,5.2 同文不重贴)——与 §3.2 探针同文;缺口经 `net/sock.h` include 链拉入(5.1 `:88`/5.2 `:52`)。

坐标约定同 §4,内核侧锚点钉 (v6.6.163)。

### 5.1 tcpconnect:跟踪主动 TCP 连接——entry/exit 关联与 -P/-p 拼装

**它解决什么问题。** 「谁在往外发起连接、连到哪里」是出站审计第一问:挂 `tcp_v4_connect`/`tcp_v6_connect` 入口与返回,`-c` 换成聚合计数。常见误区有三:被动连接(accept)不在视野(5.2 补);计入的是返回 0 的**尝试**——SYN 已发出但握手未必完成,上游文档明说追踪的是「尝试」、可能失败,返回非 0(SYN 没发出去)的在 `:168`–`:173` 直接丢弃,「失败的连接」要按失败时机分两种;`-P`/`-p` 不是运行期判断而是环 1 的占位符替换(见 Python 侧)。

**C 侧逐段。** 内嵌 C 从 `tcpconnect-bpfcc:86` 起,include 三行 `:87`–`:89`;`:91` `BPF_HASH(currsock, u32, struct sock *);` 键取 tid(「入口存、返回取」,同 4.2)。v4/v6 双栈各一套 `:94`–`:118`(ipv6 地址换 `unsigned __int128`),计数另两张表 `:121`–`:133`。入口 `:135` `trace_connect_entry` 把 sock 指针按 tid 存表(`:150`);返回侧一个函数吃两族:`:155` `static int trace_connect_return(struct pt_regs *ctx, short ipver)`——`:163` miss 即丢、`:168`–`:173` `ret != 0` 丢弃(注释:`failed to send SYNC packet`,SYN 未发出、`skc_rcv_saddr` 未填)、`:177`–`:178` 取端口、`:185`/`:187` `IPV4_CODE`/`IPV6_CODE` 二选一、`:190` delete。四版 body 在 Python 字典 `struct_init`(`:206`–`:252`)里等替换。

**Python 侧逐段。** `:357`–`:364` count/trace 分派替换;`:365`–`:368` `-p`→FILTER_PID、`:368`–`:371` `-P`→FILTER_PORT(逗号分隔逐个 `ntohs` 后串成 `&&` 链插入)——占位符在 C 里位于 `:180`(返回侧取到 dport 之后);`:372`–`:386` 其余占位符同构替换或清空;`:395`–`:398` `--ebpf`(§3)。`:530` `b = BPF(text=bpf_text)`;`:531`–`:534` 四行 attach——kprobe 两族共用入口 `trace_connect_entry`,kretprobe 各指 `:195`/`:200` 包装。输出侧:`-c` 聚合路径 `:541`–`:552`(表头/`depict_cnt` `:549`–`:552`),事件路径 `:574`–`:580` 双 perf buffer+poll。

**学生动手**(无 root 实测路径;挂载点符号在场证据一并给出):

```console
$ /usr/sbin/tcpconnect-bpfcc          # 本机非 root 实测输出(摘录,exit=1)
In file included from /virtual/main.c:15:
...
include/linux/ns_common.h:25:23: error: no member named 'ns_id' in 'struct ns_common'
Exception: Failed to compile BPF module <text>
$ grep -wE 'tcp_v4_connect|tcp_v6_connect' /proc/kallsyms    # 本机非 root 实测输出
0000000000000000 t tcp_v6_connect.cold
0000000000000000 T tcp_v4_connect
0000000000000000 t tcp_v6_connect
```

归因一句话:受阻档,环 2 编译——首条 error 与 §3.2 探针同文;链头 `/virtual/main.c:15` 即拼装后源里 `#include <net/sock.h>` 行。符号判据:`tcp_v4_connect`(T)、`tcp_v6_connect`(t,`.cold` 变体使 `grep -cw` 计 2)在场;口径同 §4。

root 预期路径(`sudo /usr/sbin/tcpconnect-bpfcc`;**预期输出示例/运行级待验证**,按上游 BCC 文档示例逐字节照抄,IP 列的 4/6 即 `.ip = ipver`(`:216`)的值):

```text
PID    COMM         IP SADDR            DADDR            DPORT
1479   telnet       4  127.0.0.1        127.0.0.1        23
1469   curl         4  10.201.219.236   54.245.105.25    80
1469   curl         4  10.201.219.236   54.67.101.145    80
```

**检查点**(自测后看提示):

1. connect「发起即失败」与「握手后失败」哪类计入?`:168`–`:173` 为什么 delete 后直接 return?——提示:ret!=0 即 SYN 未发出、socket 字段未填充;SYN 已发出、对端无响应仍属「尝试」,计入。
2. `-P 80,81` 最终变成哪段 C、在哪个函数里生效?——提示:环 1 拼装(`:368`–`:371`)落在返回侧 FILTER_PORT(`:180`);入口侧没有 dport 可比。

### 5.2 tcptracer:跟踪 TCP 连接生命周期——tcp_set_state 状态机与连接表

**它解决什么问题。** tcpconnect 只看见「发起」:对端 accept 的被动连接、连接关闭都在它的探针之外。tcptracer 补齐整条生命周期,事件流三个字母:C/A/X(connect/accept/close)。为什么 679 行——**事件流里养了一张连接表**:上游注释(`:90`–`:92`)明说 `tcp_set_state` 不在发起进程上下文运行、拿不到发起者 PID,要存一张 TUPLE→PID/COMM 的 hash。读法——**先事件后状态**:先按 `:637`–`:651` 挂载点把文件切成五段探针,再看各段对两张表的读写,最后看 Python 渲染。

**C 侧逐段。** `tcptracer-bpfcc:48` `bpf_text = """`,include 五行、pragma 三行(`:50`–`:53`),区间 `:49`–`:56`(`net/sock.h` `:52` 缺口链;`net/net_namespace.h` `:55` 为 netns);`:58`–`:60` 事件类型宏;`:62`–`:117` 两族事件结构+perf 通道(多 `type`/`netns`)与三张 hash(`tuplepid_ipv4`/`ipv6` `:114`/`:115`、`connectsock` `:117`)。五段探针:**connect 段** `:184`/`:204`(v4)、`:239`/`:256`(v6)——形态同 5.1,但 `ret == 0` 后**不提交事件**:`tuplepid_ipv4.update(&t, &p)`(`:234`,v6 `:286`)即收工;**set_state 段** `:291` `trace_tcp_set_state_entry(ctx, skp, state)`——`:293` 只关心 `TCP_ESTABLISHED`/`TCP_CLOSE` 两态(1 与 7,(v6.6.163) `include/net/tcp_states.h:13`/`:19`);v4 分支 `:301`–`:336`:TCP_CLOSE 时 `tuplepid_ipv4.delete(&t)`(`:308`–`:310`,清表、不发事件),ESTABLISHED 时 `:313`–`:314` lookup 取回发起者、`:319`–`:335` 填 CONNECT 事件并 submit、`:336` delete;**close 段** `:379` `trace_close_entry`——`:395`–`:397` 老状态为 SYN_SENT/SYN_RECV/NEW_SYN_RECV 直接 return(从未建立的连接不发 close),`:408`–`:420` 填 TCP_EVENT_TYPE_CLOSE 并 submit;**accept 段** `:447` `trace_accept_return`——kretprobe 于 `inet_csk_accept`,`:453` `PT_REGS_RC` 取 newsk 填 ACCEPT 事件。五个事件源符号的 (v6.6.163) 落锚见 §6 总表事件源列。

**Python 侧逐段。** `:617`–`:627` `-p`/`-N`/`-4`/`-6` 过滤字符串落位;`:637` `b = BPF(text=bpf_text)`;`:638`–`:648` connect 挂载按 `-4`/`-6` 分派,`:649`–`:651` set_state/close/accept 三挂——connect×2+set_state+close 加 accept 返回探针;`:656`–`:669` 两种表头;`:535` `verbose_types` 字典,`:539`/`:577` 两个 print 函数把 `event.type` 1/2/3 映射成 C/A/X;`:674`–`:679` 双 perf buffer+poll。**连接表维护的归属要说死**:两张 tuplepid 表住在内核,由 C 侧挂载点读写;Python 侧没有任何连接状态——`print_ipv4_event` 只做事件→行渲染,正是「先事件后状态」的验证。

**学生动手**(无 root 实测路径;受阻档证据与 5.1 同文、本件独立实跑):

```console
$ /usr/sbin/tcptracer-bpfcc           # 本机非 root 实测输出(摘录,exit=1)
In file included from /virtual/main.c:17:
...
include/linux/ns_common.h:25:23: error: no member named 'ns_id' in 'struct ns_common'
Exception: Failed to compile BPF module <text>
$ grep -wE 'tcp_set_state|tcp_close|inet_csk_accept' /proc/kallsyms    # 本机非 root 实测输出
0000000000000000 t inet_csk_accept.cold
0000000000000000 T inet_csk_accept
0000000000000000 T tcp_set_state
0000000000000000 T tcp_close
```

归因一句话:受阻档同 5.1(本件独立实跑);链头 `/virtual/main.c:17` 而非 5.1 的 `:15`,差的两行正是 pragma 对(`:50`–`:53`)。符号判据:`tcp_set_state`/`tcp_close`/`inet_csk_accept` 均 T 在场(`.cold` 变体);root 实跑五个 attach 目标预期全命中(运行级待验证)。

root 预期路径(`sudo /usr/sbin/tcptracer-bpfcc`;**预期输出示例/运行级待验证**,按上游 BCC 文档示例逐字节照抄):

```text
Tracing TCP established connections. Ctrl-C to end.
T  PID    COMM             IP SADDR            DADDR            SPORT  DPORT
C  28943  telnet           4  192.168.1.2      192.168.1.1      59306  23
C  28818  curl             6  [::1]            [::1]            55758  80
X  28943  telnet           4  192.168.1.2      192.168.1.1      59306  23
A  28817  nc               6  [::1]            [::1]            80     55758
```

四行连读:telnet 主动连(C)、curl 连本地 nc(C)、telnet 挂断(X)、nc 接到 curl(A——被动侧)。C 行 PID/COMM 来自连接表(tuplepid),X 行取自 close 现场(`:418`)——同一连接两行进程身份可以不同。

**检查点**(自测后看提示):

1. connect 返回侧为什么不直接提交 CONNECT 事件、要绕一张 tuplepid 表?——提示:`:90`–`:92`;ESTABLISHED 切态在别的上下文,`p->pid` 只能按五元组从表取(`:313`–`:314`);`:234` 存、`:336` 删。
2. set_state 到 TCP_CLOSE 时 `:308`–`:310` 清表却不发事件,close 事件由谁提交?——提示:`:379` 挂 `tcp_close`、负责「曾经建立的连接」(`:395`–`:397`);`tcp_set_state` 只清表。

## 6. 可视化:一条 BCC 工具的生命周期

§1.1 的五环图是**静态结构**(每一环是什么、住在哪一行);本节串成**时间线**:从敲下命令到 Ctrl-C 依次发生什么、失败从哪条岔路退出。两图互补不重复:

```text
t0  敲下 /usr/sbin/xxx-bpfcc(§2.3)
t1  环1 拼装:选项改写字符串(§1.1;4.1 :222/5.1 :357)
      |  --ebpf? ──► 打印拼装结果即退(§3;5.1 :395-398)[不加载]
t2  环2 编译:BPF(text=) → libbpfcc 内嵌 clang(§1.1)
      |  失败:内核头缺口 ──► clang error: 行,exit=1(§3.2;4.1/5.1)
t3  环3 加载:bpf() → verifier → map 创建(§1.1)
      |  失败:EPERM(unprivileged_bpf_disabled=2,4.2)[编译已过,权限面]
t4  环4 挂载:attach_kprobe/kretprobe/tracepoint(§1.1;总表挂载点列)
t5  环5 输出:open_perf_buffer / print_log2_hist(§1.1)
      |  事件流逐行(4.1/4.2/4.4/5.1/5.2)或间隔直方图(4.3)(§2.4)
t6  Ctrl-C:退出即卸载(§2.4);连接表随 map 释放(§5.2)
```

六件套「挂载点-事件源-输出机制-本机编译级证据」四列映射总表(挂载点钉 /usr/sbin 行号、事件源钉 (v6.6.163),每格与正文同坐标):

| 工具 | 挂载点(脚本行号) | 事件源(v6.6.163) | 输出机制 | 本机编译级证据 |
|---|---|---|---|---|
| execsnoop | kprobe+kretprobe execve(`:244`–`:245`) | `SYSCALL_DEFINE3(execve)` fs/exec.c:2165 | perf buffer→逐行(`:317`/`:320`) | 受阻档 fs.h:2434(§4.1) |
| opensnoop | kprobe+kretprobe ×3 条件挂(`:388`–`:397`) | `SYSCALL_DEFINE4(openat)` fs/open.c:1448(openat2 核心 do_sys_openat2 :1406) | perf buffer→逐行(`:406`) | 通过档→map 创建 EPERM(§4.2) |
| biolatency | 符号在场性二选一+tracepoint(`:271`–`:296`) | blk_mq_start_request blk-mq.c:1259(`-Q` blk_account_io_start :1013) | BPF_HISTOGRAM→print_log2_hist(`:374`/`:398`) | 受阻档 fs.h:2434(§4.3) |
| biosnoop | 同 4.3 双轨三分支(`:336`–`:350`) | 上行两符号+blk_account_io_done blk-mq.c:990 | perf buffer→逐行(`:353`/`:424`) | 受阻档 fs.h:2434(§4.4) |
| tcpconnect | kprobe×2+kretprobe×2(`:531`–`:534`) | tcp_v4_connect net/ipv4/tcp_ipv4.c:211、tcp_v6_connect net/ipv6/tcp_ipv6.c:136 | perf buffer 或计数 map(`:551`/`:574`) | 受阻档 ns_common.h:25(§5.1) |
| tcptracer | kprobe×4+kretprobe×3(`:639`–`:651`) | 上行两函数+tcp_set_state、tcp_close(net/ipv4/tcp.c:2625/:2963)、inet_csk_accept(net/ipv4/inet_connection_sock.c:653) | perf buffer→逐行(`:674`–`:675`) | 受阻档 ns_common.h:25(§5.2) |

总表的读法:挂载点列 `sed -n` 看脚本怎么挂,事件源列在 (v6.6.163) 树看内核在哪响应;输出机制列定事件流/分布,证据列定本机预期——六件套在本机停在 t2(受阻)或 t3(EPERM),满足层①–③才走完 t4–t6。

端到端示例(execsnoop,逐环节对应前文小节):特权机上 `sudo /usr/sbin/execsnoop-bpfcc -x`——t0 全路径调用(§2.3);t1 环 1 改写 `bpf_text`(`:222`/`:225`/`:231`);t2 环 2 编译(`BPF(text=)`,`:242`),本机到此为止(fs.h:2434,§4.1);头文件自洽的机器继续——t3 `bpf()` 加载与 map 创建;t4 `get_syscall_fnname("execve")`(`:243`)+attach(`:244`/`:245`,§3.1 规则三);t5 `open_perf_buffer`(`:317`)+poll(`:320`),每次 execve 触发 `:143` 探针(`:129` 上报,§4.1);t6 Ctrl-C 卸载——§1→§5 串成一次生命周期。

## 7. 自定义 BCC Python 程序:exec_count 逐段走读

前六节把六件套拆到了行号级,本节把同一套方法论用于一段自写程序:示例资产 [`01-exec-count/`](../examples/chapter-10/01-exec-count/),约 70 行——内核态把 execve 按进程名计数进一张哈希表,用户态 Ctrl-C 后按次数降序打印。它是六件套「`bpf_text` + 绑定」结构的最小自写版,「正文与实物同一坐标」:下文行号即 `exec_count.py` 文件行,`sed -n` 可复核。

**C 侧逐段。** 内嵌 C 从 `:12` 的 `bpf_text = """` 开始,include 只有 `:13`–`:14` 两行 `ptrace.h`+`sched.h`——正是 §3.2 三支探针量出的本机 include 红线:execsnoop 的第三行 fs.h(`:105`)在本机头 `fs.h:2434` 的 static_assert 处必死,自写程序没有理由把缺口引进门;需要文件名一类字符串时用 `bpf_probe_read_user_str` 直读即可(练习 3 不含 fs.h 便是实例)。`:24`–`:26` key 结构 `struct comm_key` 一个字段 `char comm[16]`(`TASK_COMM_LEN`),`:25` 括注截断语义——超 15 字节的进程名截断到 15 字节,截断名合并计数。`:28` `BPF_HASH(counts, struct comm_key, u64);` 的选型理由写在 `:16`–`:23` 的注释里:key 空间是「本机出现过的进程名」,稀疏、事先不可枚举,ARRAY 的定长下标放不下;不用 pid 作 key——`bpf_get_current_pid_tgid()` 高 32 位是 tgid(用户态 PID)、低 32 位是线程 id,条目数随 pid 增长不收敛,且同名进程无法聚合。表名 counts 即 `:56` Python 侧取用名(§3.3 惯性一)。探针函数 `count_execve`(`:30`)不带 `syscall__` 前缀:本探针只取 comm,不需要展开 syscall 参数,raw pt_regs 即可——规则三的另一面,前缀只在 C 侧要 syscall 参数时才需要。`:32` key 零初始化,与 `bpf_get_current_comm` 的补零约定(strscpy_pad,helpers.c:253,v6.6.163)成对;`:36`–`:37` 是 helper 失败模式的纪律:返回负数(current task 不可用等场景)即丢弃本事件,不给统计掺噪声;`:40` `lookup_or_try_init` 的 try 语义不覆盖并发写入的初值,`:41`–`:42` `__sync_fetch_and_add` 同步加法——SMP 下裸 `+=1` 会被并发丢更新。

**Python 侧逐段。** 主守卫 `:47` `if __name__ == '__main__':`——「模块级 `bpf_text` + 主守卫」是编译探针与 verify-build.sh 依赖的名字契约:探针按「import 本文件、取 `m.bpf_text` 送 `BPF(text=…)`」取码,Makefile 的 check 目标与其同款。`:52` `b = BPF(text=bpf_text)`——环 2 编译与环 3 加载(map 创建)都在这一行调用链里(§4.1 同坐标),含 map 的程序在本机死在环 3 的 map 创建(下文判别级);`:55` `attach_kprobe(event=b.get_syscall_fnname("execve"), fn_name="count_execve")` 两侧对齐(§3.1 规则三);`:56` `counts = b.get_table("counts")`;`:58` 打印提示头。`:59`–`:63` Ctrl-C 等待:每秒睡眠的循环里 KeyboardInterrupt 落空即过;`:66`–`:70` 聚合输出:`:67`–`:68` `sorted(counts.items(), key=lambda kv: kv[1].value, reverse=True)` 按次数降序(tcpconnect:444 同款),`:70` 逐行打印——`k.comm.value` 是 ctypes c_char 数组在首个 NUL 截断的取值,decode 后即干净进程名。

**运行方式与预期输出。** `sudo python3 exec_count.py`(加载级需 root;**预期输出示例/运行级待验证**,列宽按 `:66`/`:70` 格式串,数值示意):先见 `Tracing execve... Hit Ctrl-C to end.`,Ctrl-C 后按次数降序——

| COMM | COUNT |
|---|---|
| bash | 42 |
| systemd-timesyn | 3 |

第二行是 `:25` 截断语义的现场:systemd-timesyncd 共 17 字符、超出 15 个可见字符,以截断名 systemd-timesyn 参与计数;寿命几毫秒的进程不再靠采样运气,按名聚合显形(§4.1 execsnoop 的自写版呼应)。

**编译级证据:判别级口径的活例。** 本程序含 map,`:52` 的调用链在本机停在环 3:map 创建 EPERM——探针到不了「COMPILE OK」直书档,这恰是三级证据口径第 3 级(失败点判别级)的落地,与 §3.2 三支探针、§4.2 opensnoop「通过档 → map 创建 EPERM」闭环:探针逐字原样跑,三分类——exit 0 → 编译级通过;exit 1 且输出含 `could not open bpf map` 且无 clang error 行(`文件:行:列: error:` 模式)→ **编译级通过(判别级)**:宏展开、类型检查、C 编译全过,失败点落在 `bpf(BPF_MAP_CREATE)` 的权限面,本机非 root + `unprivileged_bpf_disabled=2` 下属预期;输出含 clang error 行 → FAIL,归因首条 error(§3.2「预期-FAIL」读法的对偶:EPERM 不是编译错误)。Makefile 的 check 目标与 verify-build.sh 断言⑥–⑨按同一判别;本机实测:exec_count 与三项练习(uid 维度/perf 流式/mini-exec-snoop,见 `exercises/`)四支探针全部落在 `could not open bpf map: counts/events, error: Operation not permitted`,无一 clang error 行,全部判别级通过。

**学生动手**(无 root 可复现部分):

```bash
# ①编译级探针:make check(make 封装,与 verify-build.sh 断言⑥同判别)
(cd book/examples/chapter-10/01-exec-count && make check)
# ②同一判别的裸探针——逐字探针模式原样跑,输出按三分类判读
python3 -I -c "from bcc import BPF; import importlib.util as u; s=u.spec_from_file_location('x','book/examples/chapter-10/01-exec-count/exec_count.py'); m=u.module_from_spec(s); s.loader.exec_module(m); BPF(text=m.bpf_text); print('COMPILE OK')"
# ③行号坐标复核:正文引用处逐点 sed -n
sed -n '25,28p;52p;67,70p' book/examples/chapter-10/01-exec-count/exec_count.py
```

预期看到:①「COMPILE OK 编译级通过(判别级…)」一行——make 把探针 exit 1 与 EPERM 特征归一成这行结论;②探针 exit 1,stderr 尾部 `could not open bpf map: counts, error: Operation not permitted` 在场、无 `: error:` 行——判别级通过的原始证据;③`:25`–`:28` 的 key 结构与 BPF_HASH 声明、`:52` 的 BPF(text=)、`:67`–`:70` 的降序输出。

**检查点**(自测后看提示):

1. 为什么 key 选 comm 而不是 pid?想再按「线程」区分计数,key 与取值处各改什么?——提示:`:16`–`:23` 选型注释;pid_tgid 低 32 位才是线程 id;key 结构加字段、`:36` 处多取一次值,聚合粒度随之变细(练习 1 就是 comm→(uid, comm) 扩维的先例)。
2. `count_execve` 为什么不带 `syscall__` 前缀,execsnoop 的入口却带?——提示:`:30` 本探针不取 syscall 参数,raw pt_regs 即可;§3.1 规则三——前缀只在 C 侧要展开 syscall 参数时才需要。
3. 探针输出 `could not open bpf map: counts, error: Operation not permitted` 且无 clang error 行:失败落在五环的哪一环?为什么判「编译级通过」而不是失败?——提示:环 3 map 创建 EPERM=加载级权限面(环 2 无 error 行);按判别级口径计编译级通过,§4.2 opensnoop 通过档同判据——非 root 下这不是故障,是权限档的预期现场。

## 8. BCC 与 libbpf:两条路线的分工与取舍

机制本章已拆完:五环结构在 §1.1,运行时编译与 CO-RE 的三坐标差异(编译时机、类型来源、交付形态)在 §1.2。本节只做取舍,不重讲机制——每条论据都回指本章已落成的实证;与 §1.2 表分工:那张表按机制维度,本节按场景维度。

**BCC 路线的两笔收益。** 其一,**开发即写即用**:交付物就是 Python 源码(§1.2 第三坐标),无 make、无骨架头、无产物落盘——§7 的 exec_count 约 70 行即成一件完整工具,改一行字符串下次运行即生效。其二,**参数进 C 的拼装能力**:选项改写占位符(4.1 `:222`)、按选项追加直方图声明(4.3 `:202`)、乃至 `BPF.kernel_struct_has_field` 当场问本机 BTF 再定字段名(4.3 `:253`–`:256`)——「程序随机器微调」在 BCC 是编译前的字符串加工,libbpf 的静态产物没有对应物。

**BCC 路线的一笔代价,本机已付。** 代价是每次运行都依赖目标机内核头在场**且自洽**(§1.2 表「可移植性」行)。§1.3 预告的两类缺口就是代价的现场:fs.h `static_assert` 挡住 execsnoop/biolatency/biosnoop(§4.1/§4.3/§4.4),ns_common `ns_id` 挡住 tcpconnect/tcptracer(§5.1/§5.2)——同一台机器、同一套 0.29.1 包,六件套五件编译不过、只有 opensnoop 走到环 3(§4.2)。同一时期,第 9 章同机的 libbpf 示例编译级机检 PASS=13 FAIL=0(其「3. eBPF 开发环境搭建」层⑤)——三步链编译期只吃 `vmlinux.h`(层②),根本不 include 这两个头。两条路线的差距不是文档里「可移植性」四个字,而是本机当天可复现的通过/受阻分野。

**libbpf/CO-RE 路线的镜像代价。** 收益=一次编译到处运行,失败面前移到开发机;代价=开发链长(`clang -target bpf`→`gen skeleton`→`gcc` 三步加 Makefile,第 9 章层②)且每次改代码都要重跑构建链;失败面换成 BTF 缺失与重定位失败(§1.2 表「典型失败面」行,机制第 8 章已拆)。一句话:BCC 把适配复杂度挪到目标机内核头,libbpf 把它挪进构建链与加载期。

**工程上的常见节奏是两路线接力:**验证期用 BCC(改一行即见效果,§7 动手块三步即复跑),定型后把内嵌 C 迁到 libbpf/CO-RE 的 `.bpf.c` 固化——迁移工作量集中在 §3.1 规则二(`BPF_*` 宏→`.maps` 段声明,与第 9 章「9. 捕获进程打开文件信息 perf_event 篇」对照)与规则三(前缀→`get_syscall_fnname`),内核态逻辑几乎直搬。

**选型建议表**(理由列逐行落到本章可证事实,泛泛优劣不列):

| 场景 | 建议路线 | 理由(本章实证) |
|---|---|---|
| 教学上手、验证一个探针想法 | BCC | 写即用:exec_count 70 行成完整工具(§7);但 include 以 ptrace.h+sched.h 为限(§3.2 探针红线),顺手多 include fs.h 在本机必死(§4.1) |
| 程序要按运行时选项改写 | BCC | 占位符替换、条件声明、BTF 现场询问是环 1 天然能力(4.1 `:222`、4.3 `:202`/`:253`);libbpf 产物静态,只能预编多份或靠加载期重定位 |
| 工具分发到内核版本不可控的机器群 | libbpf/CO-RE | BCC 在每台目标机重演头依赖:本机五件受阻即反例(§1.3);CO-RE 一次编译到处运行(第 9 章层②) |
| 目标机内核头不自洽(本机即此档) | libbpf/CO-RE 优先 | BCC 侧只剩窄 include 工具可用(§1.3 三档境遇);或先按 §9.1 处置路径升级头/适配,再回 BCC |
| 生产环境长期驻留的观测 agent | libbpf/CO-RE | 编译只发生一次,目标机不装内核头与 clang;BCC 每次启动重编译,依赖与延迟都进运行时(§1.2) |
| 应急排查、用现成发行版工具包 | BCC 包 | 128 件 `*-bpfcc` 即装即用(§2.3);内核大版本升级时 §9 两类问题(头缺口、符号漂移)会重演,升级包需同步对齐内核头 |

两条之外还有第三条路线:**bpftrace** 一行式。本机 `/usr/sbin` 下已有 39 个同名 `.bt` 工具(§2.3)可作对照样本——它把「写一个探针」压缩成一行 DSL,介于「BCC 写 Python+C」与「libbpf 写三步链」之间;第 11 章专述,本章只立此预告。

**检查点**(自测后看提示):

1. 本机五件受阻,能否据此断言「BCC 劣于 libbpf」?——提示:不能;分野的条件是内核头在场且自洽(§1.2),换一台头匹配的机器,五件都可能是通过档——选型看交付场景(上表),不看单机样本。
2. `kernel_struct_has_field`(4.3 `:253`)为什么在 libbpf 路线没有直接对应物?——提示:BCC 编译发生在目标机运行时,当场可问本机 BTF;libbpf 的对应能力是加载期重定位(第 8 章),但产物在开发期已定,「当场改程序」不存在。

## 9. 常见问题与排错

排错第一步是**按环归因**:失败输出落在五环哪一环,决定查下面哪一类。判别口诀即 §4.2 检查点 1 的展开——stderr 首条 clang `error:` 行=环 2 编译面(9.1);`could not open bpf map: ...`=环 3 权限面(9.2);attach 类报错=环 4 挂载面(9.3)。三类各给一条「现象→归因→处置」闭环,证据一律回指本章已摘录的本机真实输出。

### 9.1 编译类:内核头不自洽(fs.h static_assert 与 ns_common ns_id)

**现象。** 工具启动即退(exit=1),stderr 首条 `error:` 行分两型——fs.h `static_assert` 型与 ns_common `ns_id` 型;伴随的 clang warning 行不是失败原因,归因以首条 error 为准。fs.h 型摘录如下(§4.1 同文;两型全文分别见 §4.1/§5.1 动手块):

```console
$ /usr/sbin/execsnoop-bpfcc          # 本机非 root 实测输出(§4.1 同文摘录,exit=1;warning 行略)
include/linux/fs.h:2434:15: error: static assertion failed due to requirement 'sizeof(struct filename) % 64 == 0': sizeof(struct filename) % 64 == 0
```

**归因。** 缺口不在六件套的 C 代码,在本机内核头(linux-headers-7.0.0-44-generic)自身不自洽。§3.2 两支缺口探针把归因从「工具」收窄到「头」:只加 `linux/fs.h` 即复现 fs.h 型,只加 `net/sock.h` 即复现 ns_common 型;与 (v6.6.163) 走读树对照(§3.2:同断言在 6.6 树行号与措辞都不同、该树 `ns_common.h` 无 `ns_id` 引用)说明这是**版本特定的头不自洽**,不是 BCC 用法错误。

**处置(方法论级——本机未执行升级,以下为路径,不是已完成动作)。** 三条:①升级对齐——把 bpfcc-tools 与内核头升到相互匹配的版本(§2.6 各发行版官方文档口径),上游对新头的适配随后续发布跟进;②适配头——按 §3.1 规则一「够用为限」缩窄自己程序的 include,§7 exec_count 以 ptrace.h+sched.h 为限即是本机可复现的绕行实例;③换路线——头修不了时按 §8 表切 libbpf/CO-RE。处置是否生效用 §3.2 探针判定:缺口探针由预期-FAIL 翻转为 OK 即缺口消失(§2.5 结论 [1] 的翻转判据)。

### 9.2 权限类:环 3 起 EPERM——map 创建失败与 tracefs 不可达

**现象。** 编译已过的程序(opensnoop §4.2;exec_count 与三项练习 §7)在 `BPF(text=)` 行内报 `could not open bpf map: infotmp/counts/events, error: Operation not permitted`——输出里**没有任何 clang `error:` 行**,这一点是与 9.1 区分的判别特征。

**归因。** `bpf(BPF_MAP_CREATE)` 被内核拒绝,判据即 check-env.sh ④段实测输出(§2.1 同文,三行分别锁 uid 档位、非特权加载开关、tracefs 可达性,任一不满足,环 3 加载与依赖 tracefs 的环 4 挂载都无从发生):

```console
$ bash book/examples/chapter-10/00-env/check-env.sh        # 本机非 root 实测输出(§2.1 同文,摘 ④ 段一行)
OK    kernel.unprivileged_bpf_disabled=2(与基线一致:非特权加载彻底禁用,[2] 加载级全部预期档)
```

**处置。** 本机口径是**预期档声明**而非修复:第 9 章「3. eBPF 开发环境搭建」层③已说死 `unprivileged_bpf_disabled=2` 下不存在「不 root 降级运行」路径,本章同口径(§2.1 权限矩阵)。学习路径照走:编译级探针(§3.2)与 EPERM 判别级证据(§7 三分类——`could not open bpf map` 且无 clang error 行即计编译级通过)全部无 root 可复现;运行级验证留待满足 §2.1 权限矩阵的特权机,输出按「预期输出示例/运行级待验证」标注。特权机上若仍 EPERM,复核 `unprivileged_bpf_disabled` 值与 `CAP_BPF`/`CAP_PERFMON` 能力集(§2.1 矩阵中档)。

### 9.3 挂载点类:符号名随内核演进(blk_account_io_start 一族)

**现象(方法论级——本机受阻档未走到环 4,现场按 §4.3 证据推演)。** 特权机上 attach 报找不到 kprobe 符号,或挂到了不期望的变体上:同一逻辑挂点在不同内核叫不同名字,或被拆出 `.part.0` 类后缀。

**归因。** 内核函数随版本 inline、改名、拆分,硬编码符号名的工具升级后挂空。biolatency/biosnoop 的应对是「符号在场性分支+tracepoint 兜底」兼容链(§4.3 `:271`–`:296`、§4.4 `:336`–`:350`):先探 `__blk_account_io_start`,再退 `blk_account_io_start`,都不在场挂 tracepoint `block:block_io_start`。

**处置判别法(方法论级)。** 用 kallsyms 做符号名探测,两条纪律:①`grep -cw <符号> /proc/kallsyms` 数命中,`.part.0` 后缀变体**不算**精确命中——BCC 按 `re.fullmatch` 匹配挂载符号(实现 `/usr/lib/python3/dist-packages/bcc/__init__.py:760`,§4.3 已落过),本机 `blk_account_io_done` 计 1 命中的恰是 `.part.0` 变体;②tracepoint 兜底看 `__traceiter_*` 在场性(本机 `__traceiter_block_io_start`/`__traceiter_block_io_done` 可见,§4.3)。`.part.0` 计入陷阱的实测(§4.3 同文):

```console
$ grep -cw blk_start_request /proc/kallsyms; grep -cw blk_account_io_done /proc/kallsyms    # 本机非 root 实测输出(§4.3 同文)
0
1
```

六件套挂载点符号的完整探测摘录在 §4.1/§4.2/§4.3/§4.4/§5.1/§5.2 各动手块,方法一致;非 root 下 kallsyms 地址置零但符号名在场,判别不受影响。

**三类之上的共同纪律。** 排错先跑 `check-env.sh` 看三档结论(§2.5):[1] 编译级 FAIL → 先查 9.1;[2] 加载级档位未变而程序报 EPERM → 9.2 属预期现场,不是故障;[3] 走读级 FAIL(六件套或走读树缺件)→ 先补环境再谈排错。三档结论把「环境问题」与「程序问题」分开,避免在错误层面改代码。

## 完整章节验收清单

示例资产(00-env 自检、verify-build 机检、01-exec-count 与三项练习)已落地,编译级/判别级验证在本机无 root 复现(§7);以下清单用于完整章节定稿前的最终验收:

- [x] 五层环境阐述落到命令、表与自检脚本对应段(§2.1–§2.6)。
- [x] 全链五环逐环给出六件套真实行号坐标,`sed -n` 可复核(§1.1)。
- [x] 运行时编译与 CO-RE/三步链的三坐标差异与对照表(§1.2)。
- [x] 两类编译缺口先行预告并逐工具落证:fs.h 型(§4.1/§4.3/§4.4)、ns_common 型(§5.1/§5.2)(§1.3)。
- [x] 三支最小探针复现两类缺口,并给出 (v6.6.163) 树对照(§3.2)。
- [x] 六件套逐件四段走读,C 侧/Python 侧到行号级,挂载点符号证据在场(§4/§5)。
- [x] 生命周期时间线与挂载点/事件源/输出机制/证据四列总表(§6)。
- [x] 自定义程序 exec_count 逐段走读,判别级三分类闭环(§7)。
- [x] 路线取舍对照与选型建议表逐行给理由(§8)。
- [x] 排错三类「现象→归因→处置」闭环,真实输出可回指(§9)。
- [ ] 在特权 Linux 环境完成六件套与 exec_count 的运行级验证(或保持显式标注)。
- [ ] 两类缺口在头文件匹配的机器上复核消失:§3.2 缺口探针由预期-FAIL 翻转为 OK(§9.1 处置判据)。

## 10. 总结

本章沿 BCC 前端路线把读者从一条命令带到行号级走读:五环结构(§1.1)给出每一环在六件套里的真实坐标;三坐标差异(§1.2)立起两条路线的骨架;五层环境(§2)与三支最小探针(§3.2)把「BCC 的成败系于目标机内核头」从立论落到本机两类缺口的实证;六件套逐件走读(§4/§5)与生命周期总表(§6)把静态结构串成时间线;exec_count(§7)证明同一方法论可自写复用;§8 给出路线选型,§9 收口排错,学习目标五条各自兑现于对应小节。主线一句话:**BCC 用「运行时编译+内核头在场且自洽」换「写即用」——这笔交换是否划算取决于目标机内核头,本章从立论(§1.3)、实证(§3.2/§4/§5)到排错(§9)全程只论证了这一件事。** 运行级验证在特权机完成后再复走五环;第三条路线 bpftrace 一行式由第 11 章接棒。

## 11. 本章参考来源

- BCC 官方文档(iovisor/bcc 仓库 `docs/`):`tutorial.md`(工具教学索引,六件套上游原文所在)、`reference_guide.md`(`BPF_*` 宏与绑定 API 语义)。
- bpfcc-tools 包文档(本机安装位):`/usr/share/doc/bpfcc-tools/`(README.Debian、examples/;`dpkg -L bpfcc-tools` 可复核 128 件清单)。
- Linux 内核源码树 v6.6.163(走读树):`kernel/bpf/syscall.c`(bpf 系统调用与 `bpf_prog_load`)、`kernel/trace/bpf_trace.c`(probe read helper)、`kernel/bpf/helpers.c`、`fs/exec.c`、`fs/open.c`、`block/blk-mq.c`、`net/ipv4/tcp_ipv4.c`、`net/ipv4/tcp.c`、`net/ipv4/inet_connection_sock.c`——正文 (v6.6.163) 行号坐标出处。
- Linux kernel documentation:`Documentation/bpf/`(BPF 系统调用、map、helper 语义)、`Documentation/trace/`(kprobes/tracepoint 挂载机制,§9.3 兜底分支依据)。
- Python 绑定实现:`/usr/lib/python3/dist-packages/bcc/__init__.py`(bpfcc-tools 0.29.1,`get_kprobe_functions` 的符号匹配,§9.3 判别法依据)。
- 章节回指:第 8 章(CO-RE 机制与加载期重定位)、第 9 章「3. eBPF 开发环境搭建」层②/层③(三步构建链与权限档口径)、第 9 章「9. 捕获进程打开文件信息 perf_event 篇」(perf buffer 的 libbpf 侧对照)。
