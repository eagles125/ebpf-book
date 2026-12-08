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

本章的走读对象是发行版包安装的系统脚本,`book/examples/` 不复制其副本;示例资产目前是环境自检与章级机检两件:

```text
book/examples/chapter-10/
  00-env/check-env.sh            五段环境自检 + 三档结论([1] 编译级/[2] 加载级/[3] 走读级)
  scripts/verify-build.sh        章级编译级机检(断言①–⑤,FAIL≠0 时 exit 1)
```

两件均无 root 可复现:`check-env.sh` 只探测、只编译探针、不加载任何 BPF 程序;`verify-build.sh` 在其上做五条断言并给汇总退出码。本机 2026-12-08 复跑:`check-env.sh` exit 0(摘录见 §2/§3),`verify-build.sh` PASS=5 FAIL=0。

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
