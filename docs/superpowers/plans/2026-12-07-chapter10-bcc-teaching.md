---
change: generate-ebpf-book
design-doc: none(第 10 章教学标准由 change design.md 五条需求与 ch05–09 成稿先例确立,矩阵 261–268 为既定标准的执行——与 ch09 计划同理由)
base-ref: 755b55220f9cc196dc09e24ff67ef2ac85b55566
---

# 第 10 章《BCC 工具集》教学标准实施计划(从零写全章)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**目标:** 从零写出第 10 章《BCC 工具集》完整教学章节,落成 `book/chapters/10-bcc-toolkit.md` 与独立示例资产 `book/examples/chapter-10/`,篇幅 wc -m ∈ [40000, 55000],兑现 tasks.md 矩阵 259–268 行 8 项:①BCC 架构/Python-Lua 绑定/内嵌 C/运行时编译正文(261)②跨发行版安装与内核头要求(262)③execsnoop/opensnoop/biolatency/biosnoop/tcpconnect/tcptracer 六件套逐段走读(263)④自定义 BCC Python 程序+解释+预期输出(264)⑤`book/examples/chapter-10/` 独立示例目录(265)⑥脚本→编译 BPF→内核事件→输出 可视化(266)⑦排错/总结/参考(267)⑧主审 BCC/libbpf 定位与命令可复制性(268)。另按 STYLE.md「课后扩展任务与参考实现是含示例章节的标配」(design.md 决策 7)落 exercises≥3 项,矩阵未列但属既定教学标准。

**现状基线(2026-12-07 计划前实测,各任务 evidence 口径引用此段):**
- 章位:`book/chapters/10-*.md` 不存在、`book/examples/chapter-10/` 不存在——本章从零写全章,非改造。
- 运行内核 `7.0.0-44-generic`(uname -r);uid=1000 无 root;`kernel.unprivileged_bpf_disabled=2`;`/sys/kernel/tracing` 0700 root-only(tracefs 不可达);`/proc/kallsyms` 地址 kptr 掩蔽为零但符号名可见——六件套挂载点符号全部在场:tcp_v4_connect、tcp_set_state、tcp_close、blk_account_io_start、blk_mq_start_request、__x64_sys_execve、do_sys_openat2。
- BCC 资产:bpfcc-tools 0.29.1+ds-1ubuntu7、libbpfcc 0.29.1、python3-bpfcc 0.29.1(`python3 -c "import bcc"` 实测输出 0.29.1;工具脚本文件日期 2024-04-16);Lua 绑定(liblua-bpfcc)未安装→Lua 绑定一律方法论级。
- 六件套路径:全部落 `/usr/sbin` 与 `/sbin` 双目录、带 `-bpfcc` 后缀(execsnoop-bpfcc 等),**裸名不在 PATH**——正文命令必须写全路径或明确 Debian/Ubuntu 命名约定与其他发行版裸名差异(矩阵 268「命令可复制性」的真实考点);行数实测:execsnoop 322 / opensnoop 480 / biolatency 413 / biosnoop 429 / tcpconnect 582 / tcptracer 679。
- 工具链与头文件:clang 18.1.3(/usr/bin/clang);`/usr/src/linux-headers-7.0.0-44-generic` 在场、`/lib/modules/$(uname -r)/build` 符号链接在场——BCC 运行时编译的头文件前提成立。
- **编译级实测(六件套无 root 各实跑一次)**:opensnoop 编译通过、失败点在 map 创建(`could not open bpf map: infotmp, error: Operation not permitted`)→编译级-通过档;execsnoop/biolatency/biosnoop 编译失败于 `include/linux/fs.h:2434` static_assert(`sizeof(struct filename) % 64 == 0`);tcpconnect/tcptracer 编译失败于 `include/linux/ns_common.h:25/26`(`no member named 'ns_id'`)→编译级-受阻档;最小探针归因:`#include <uapi/linux/ptrace.h>` 单独 OK、加 `<linux/sched.h>` 仍 OK、加 `<linux/fs.h>` 即 FAIL、`<net/sock.h>` 单独 FAIL(其 include 链拉入 ns_common.h)——**自定义程序与练习的 include 集合以「ptrace.h+sched.h」为限**。
- 走读树:`/work/linux/linux-6.6.163` 与 `/work/linux/linux-4.19.325` 在场,**linux-6.6.78 已缺位**(ch08/ch09 曾锚 6.6.78)——本章凡引内核源码行号一律以 6.6.163 落锚并在行文钉版本(v6.6.163);已验证 6.6.163 含 `include/trace/events/{sched.h,block.h,net.h}`、`kernel/trace/bpf_trace.c`、`net/core/filter.c`、`tools/lib/bpf/`。
- BCC 机制锚点(写正文时引用):`execsnoop-bpfcc:242` `BPF(text=bpf_text)`、`:244` `attach_kprobe`;opensnoop `:387-396` 三路 kprobe(open/openat/openat2);biolatency `:270-291`、biosnoop `:335-348`(blk_account_io_start/done 兼容分支);tcpconnect `:530-538`;tcptracer `:637-650`(connect×2+set_state+close);execsnoop `--ebpf` 旗标实测输出内嵌 C 源(EXIT=0)——**「源抽取级」证据**。
- 先例:ch09 全章 42163∈[30k,45k]、ch08 54987∈[40k,55k];ch09 章级 README 落地状态表、验收清单、exercises 防剧透结构、verify-build.sh 逐示例断言+负路径 exit 1 形态直接复用。

**工作方式(用户已确认,不得重新询问):** isolation=current(master)、build_mode=subagent-driven-development(dispatch confirmed)、tdd_mode=direct、review_mode=thorough(每任务 reviewer,审查-修复最多 2 轮)。

**硬口径(全任务遵守):**
- 运行档:本机无 root、unprivileged_bpf_disabled=2、tracefs 0700——**一切加载运行一律「预期输出示例 / 运行级待验证」**,绝不写「已验证通过/验证通过」于运行级;非 root 下可复现的真实输出(编译错误原文、EPERM 失败点)按「本机非 root 实测输出」如实标注,是合法证据,不是运行级验证。
- 编译级证据口径(BCC 无 make 构建体系,本章特设三级,逐任务写明用哪级):
  1. **源抽取级**:工具 `--ebpf` 旗标输出内嵌 C(实证前端可从 Python 脚本抽取 BPF 文本,不编译);
  2. **编译级**:探针 `python3 -I -c "from bcc import BPF; BPF(text=…)"`——BCC 前端 clang 真实编译、无 root 可跑、不触发加载;成功=编译级通过,失败归因到首条 error 行;**不含 verifier**(verifier 属加载级);
  3. **失败点判别级**:无 root 实跑工具脚本,失败点落在 bpf() 权限(map 创建 EPERM)而非编译错误→证明编译通过、加载被权限挡(opensnoop 实测口径)。
- 正文与实物同一坐标:工具源码引用格式「`/usr/sbin/execsnoop-bpfcc:244`(bpfcc-tools 0.29.1)」;内核源码引用一律 `(v6.6.163)` 落锚(树缺位 6.6.78 的既定处置);探针/命令输出必须为真实实跑摘录,console 标注语言。
- 禁语:新增内容零「已验证通过/验证通过」(运行级)、零「计划代码/计划脚本/待补/TODO」类占位措辞;「预期输出示例/运行级待验证/方法论级」三标注按实况在场。
- 篇幅:全章 wc -m ∈ [40000, 55000];每任务落笔前后 wc -m 留痕于任务登记。
- 自定义程序与 exercises 的内核态 include 集合限定 `uapi/linux/ptrace.h` + `linux/sched.h`(实测编译 OK);引入 `<linux/fs.h>`、`<net/sock.h>` 仅允许出现在「编译缺口演示探针」语境。
- 编排保护:`.comet/**`、`.comet.yaml`、plan 勾选、tasks.md 勾选均为协调者专管,subagent 不触碰(tasks.md 勾选只在 Task 8 收口时由主审执行)。
- BCC/libbpf 定位口径:本章讲 BCC 前端路线(运行时编译),ch09 已讲 libbpf/CO-RE 路线(一次编译);定位专节必须交叉引用 ch09 实节(§3 层②三步构建链、§6 perf buffer、§8 kprobe 走读)并避免机制重复讲解;ch11 bpftrace 只预告不展开(本机 `/usr/sbin/*.bt` 同名工具在场可作桥接)。

---

### Task 1: 环境资产前置——00-env 自检探针 + 章级 verify-build.sh

**Files:**
- Create: `book/examples/chapter-10/00-env/check-env.sh`(可执行)
- Create: `book/examples/chapter-10/scripts/verify-build.sh`(可执行)

**Interfaces:**
- Consumes: 现状基线全部实测值(探针预期结果以此为准)。
- Produces: `check-env.sh` 末段「三档结论」输出格式([1] 编译级/[2] 加载级/[3] 走读级,行首 `== 结论` 标记)——Task 2 正文 §安装五层、Task 6 排错节逐档引用;`verify-build.sh` 断言骨架(PASS/FAIL 汇总、FAIL≠0 exit 1)——Task 5 扩展覆盖示例与练习。

- [x] **Step 1(实施):** `check-env.sh` 五段结构(输出 OK/FAIL 行,同 ch08/ch09 形态):①BCC 包与绑定(dpkg -l 三包版本 + `python3 -c "import bcc"` 版本输出)②六件套在场探测(/usr/sbin/*-bpfcc 路径与 `--ebpf` 旗标可用性,execsnoop 抽查即可)③工具链与内核头(clang 版本、`/usr/src/linux-headers-$(uname -r)`、`/lib/modules/$(uname -r)/build` 链接)④权限档(id -u、unprivileged_bpf_disabled、`/sys/kernel/tracing` 权限位)⑤编译级探针三支:基线探针(`int t(void *ctx){return 0;}` 预期 COMPILE OK)、fs.h 缺口探针(预期 FAIL,记录首条 error 行)、ns_common 缺口探针(预期 FAIL);末段 `== 结论` 三档:[1] 编译级——前端 clang 可用(基线探针 OK)+opensnoop 编译通过而五个工具被内核头缺口挡住(逐工具判别级证据在 Task 3/4 正文引用)[2] 加载级——unprivileged_bpf_disabled=2 全部预期档 [3] 走读级——六件套脚本与 v6.6.163 树在场。
- [x] **Step 2(验证):** 无 root 实跑 `bash book/examples/chapter-10/00-env/check-env.sh`,输出全文留痕于任务登记;负路径验证:将 PATH 探测段临时指向不存在目录复跑(或以不存在文件探测分支)确认 FAIL 判定生效;`verify-build.sh` 骨架实跑:断言 ①check-env.sh exit 0 且 `== 结论` 在场 ②六件套路径存在 ③基线探针 PASS ④fs.h 探针必 FAIL(负路径内建,断言其失败)、⑤不存在目录探测 exit 1——输出 `PASS=n FAIL=0` 退出码 0 留痕。
- [x] **Step 3(提交):** `git add book/examples/chapter-10/ && git commit -m "feat(ch10): 00-env 自检探针与 verify-build 机检脚本"`

### Task 2: 正文地基——架构/绑定/内嵌 C/运行时编译 + 安装与内核头(矩阵 261+262)

**Files:**
- Create: `book/chapters/10-bcc-toolkit.md`

**Interfaces:**
- Consumes: Task 1 的 check-env.sh 三档结论与探针输出(正文引用真实输出摘录)。
- Produces: 章节文件与节序骨架(学习目标/本章导读/§1 BCC 架构与运行时编译/§2 安装与内核头(五层)/§3 内嵌 C 与绑定)——Task 3/4 工具走读、Task 6 定位专节在此文件续写;节内「检查点」格式同 ch08 :671 先例(自测后看提示)。

- [x] **Step 1(实施):** 写学习目标、本章导读、§1–§3。§1 BCC 架构与运行时编译:BCC 全链(内嵌 C 字符串→前端 clang 编译→bpf() 加载→kprobe/tracepoint 挂载→map/perf buffer 输出),重点讲「运行时编译」与 ch08 CO-RE 预编译、ch09 §3 层② 三步构建链的本质差异(交叉引用,不重复机制细节);本机两类编译缺口作为运行时编译依赖内核头的实证先行预告(详证在 §3 与 Task 6 排错)。§2 安装与内核头要求(五层环境阐述按 BCC 模型适配,逐层落到命令/表/脚本):层①依赖(bpfcc 三包、内核头、权限矩阵——引用 check-env.sh ①④段实测输出)层②编译(BCC 无显式编译步骤→运行时编译即编译层:clang 前端+内核头前提,引用 check-env.sh ③段)层③部署(/usr/sbin 安装位与 `-bpfcc` 后缀约定、PATH 差异)层④运行(命令全路径+常用选项总览表、权限档声明)层⑤效果(预期输出示例与三档标注约定)。跨发行版安装表:Ubuntu 行=本机 dpkg 实测;Debian/Fedora/RHEL/Arch 行=方法论级(标注「按各发行版官方文档口径,本机仅 Ubuntu 可证」)。
- [x] **Step 2(验证):** §3 内嵌 C 与绑定:内嵌 C 写法规则(字符串拼接、BPF_* 宏、`syscall__` 前缀约定——引 execsnoop `--ebpf` 实测输出为证);Python 绑定核心 API 逐个落到六件套真实用法预告(BPF()/attach_kprobe/get_syscall_fnname/get_table);Lua 绑定方法论级(未装,标注);每节末「动手实践清单+检查点」(格式同 ch09 :94);grep 本章零「计划/待补」;wc -m 留痕。
- [x] **Step 3(提交):** `git commit -m "docs(ch10): 架构绑定与安装内核头章节(五层环境落地)"`

### Task 3: 工具走读 上——execsnoop/opensnoop/biolatency/biosnoop(矩阵 263 前四件)

**Files:**
- Modify: `book/chapters/10-bcc-toolkit.md`(续写 §4)

**Interfaces:**
- Consumes: `/usr/sbin/{execsnoop,opensnoop,biolatency,biosnoop}-bpfcc` 真实源码(行号锚点);Task 1 探针的编译级证据;v6.6.163 树(helper 落锚:`kernel/trace/bpf_trace.c` 的 bpf_probe_read_user_str/bpf_get_current_comm 实现)。
- Produces: §4「工具走读(一):进程、文件与块 IO」四小节——每件统一四段式(教师视角引入→内嵌 C+Python 侧逐段走读→学生动手(无 root 实测路径+root 预期路径)→检查点);编译级证据标签:**execsnoop=受阻档(fs.h:2434 原文)、opensnoop=通过档(失败点=map 创建 EPERM 原文)、biolatency/biosnoop=受阻档(同 fs.h 原文)**。

- [x] **Step 1(实施):** 四件逐段走读,每件结构:①教师引入(解决什么问题、常见误区,如 execsnoop 的短命进程逃逸观察)②核心代码走读:内嵌 C 逐段(事件结构字段语义/map 选型原因/探测函数 helper 调用与失败模式)+ Python 侧逐段(BPF(text=) 构造点、attach_kprobe 参数与 get_syscall_fnname 机理——execsnoop :242/:244、opensnoop :387-396 三路 kprobe、biolatency :270-291 与 biosnoop :335-348 的符号兼容分支、选项解析),引 6.6.163 helper 实现行号处钉版本 ③学生动手:命令写全路径(`/usr/sbin/execsnoop-bpfcc -x` 等);无 root 实测路径=实跑真实输出摘录(编译错误原文或 EPERM,「本机非 root 实测输出」标注)+归因一句话;root 预期路径=预期输出示例(标注「预期输出示例/运行级待验证」,格式参照上游 BCC 文档口径)④检查点 2–4 问+提示。
- [x] **Step 2(验证):** 行号抽验:正文引用的 /usr/sbin 脚本行号与 sed -n 实测一致(≥8 处登记);grep 该节零禁语、三标注在场;挂载点符号在场证据(/proc/kallsyms 符号名列表)写入动手段;wc -m 留痕(预计 §4 合计 13–16k,超预算时压缩走读引用密度不砍检查点)。
- [x] **Step 3(提交):** `git commit -m "docs(ch10): 工具走读上——execsnoop/opensnoop/biolatency/biosnoop"`

### Task 4: 工具走读 下——tcpconnect/tcptracer + 全链可视化(矩阵 263 后两件+266)

**Files:**
- Modify: `book/chapters/10-bcc-toolkit.md`(续写 §5、§6)

**Interfaces:**
- Consumes: `/usr/sbin/{tcpconnect,tcptracer}-bpfcc` 真实源码(582/679 行);Task 3 的四段式模板与编译级证据标签体例。
- Produces: §5「工具走读(二):TCP 连接追踪」两小节(同四段式;编译级证据标签:**tcpconnect/tcptracer=受阻档(ns_common.h:25/26 原文)**;tcptracer 状态机走读:connect×2+set_state+close 四挂载点(:637-650)与 Python 侧连接表维护);§6「可视化:一条 BCC 工具的生命周期」——脚本→内嵌 C→前端 clang 编译→bpf() 加载→内核事件(kprobe/tracepoint)→map/perf buffer→格式化输出 全链文本图+六件套「挂载点-事件源-输出机制-本机编译级证据」四列映射总表(表列「挂载点」钉 /usr/sbin 脚本行号、「事件源」钉 v6.6.163)。

- [x] **Step 1(实施):** §5 两件按四段式走读(tcpconnect 侧重 connect entry/exit 关联与 -P/-p 选项;tcptracer 侧重 tcp_set_state 状态机与 Python 侧连接表、679 行最复杂工具的读法:先事件后状态);§6 可视化:全链文本图(STYLE.md 可视化规范,text 块)+ 映射总表 + 一条端到端走读示例(以 execsnoop 为例逐环节对应到前文小节号)。
- [x] **Step 2(验证):** 行号抽验 ≥6 处;六件套映射总表逐格核对(挂载点行号/事件源/输出机制/证据标签与 Task 3/4 正文一致,无自相矛盾);可视化图与 §1 架构图不重复(§1 讲静态结构、§6 讲生命周期时序);三标注/禁语/wc -m 留痕(预计 §5 7–8k、§6 2.5k)。
- [x] **Step 3(提交):** `git commit -m "docs(ch10): 工具走读下——tcpconnect/tcptracer 与全链可视化"`

### Task 5: 自定义 BCC Python 程序 + 示例资产 + exercises(矩阵 264+265+STYLE 标配)

**Files:**
- Create: `book/examples/chapter-10/01-exec-count/exec_count.py`、`.../01-exec-count/README.md`、`.../01-exec-count/Makefile`(`check:` 目标=编译探针)
- Create: `book/examples/chapter-10/exercises/01-uid-dim/{uid_count.py,README.md,Makefile}`、`exercises/02-perf-stream/{perf_count.py,README.md,Makefile}`、`exercises/03-mini-exec-snoop/{mini_exec_snoop.py,README.md,Makefile}`、`exercises/README.md`(总览,防剧透体例同 ch09)
- Modify: `book/examples/chapter-10/scripts/verify-build.sh`(扩展覆盖 01-exec-count + 练习×3)
- Modify: `book/chapters/10-bcc-toolkit.md`(续写 §7 自定义程序走读)

**Interfaces:**
- Consumes: 现状基线 include 集合结论(ptrace.h+sched.h 实测 OK);Task 1 verify-build.sh 骨架(扩展其断言清单)。
- Produces: `exec_count.py` 模块级字符串名 **`bpf_text`** + `if __name__ == '__main__':` 主守卫——编译探针与 verify-build.sh 依赖该名字;探针模式(逐示例复用):`python3 -I -c "from bcc import BPF; import importlib.util as u; s=u.spec_from_file_location('x','<路径>'); m=u.module_from_spec(s); s.loader.exec_module(m); BPF(text=m.bpf_text); print('COMPILE OK')"`;§7 正文以该程序为「正文与实物同一坐标」对象。

- [x] **Step 1(实施):** ①主程序 `exec_count.py`:kprobe 挂 `get_syscall_fnname("execve")`,内核态 `BPF_HASH(counts, struct { char comm[16]; }, u64)` 按 comm 计数(`bpf_get_current_comm`/`bpf_get_current_pid_tgid`,中文注释覆盖:map 选型原因、key 结构语义、helper 失败模式),用户态 Ctrl-C 后按次数降序打印;源码中文注释+README(用法/预期输出示例「运行级待验证」/编译级口径=BPF() 构造探针实跑 COMPILE OK)。②exercises 三项:练习① UID 维度计数(改写类:key 扩为 {u32 uid; char comm[16]},仿 execsnoop uid 字段思路);练习② 计数→perf buffer 流式(新增类:BPF_PERF_OUTPUT+open_perf_buffer 回调,通道迁移呼应 ch09 练习③,API 对照 BCC 侧写法);练习③ mini-exec-snoop(综合类:kretprobe 关联 enter/exit、bpf_probe_read_user_str 读 filename(不需 fs.h)、用户态解析三列输出——execsnoop 微缩版);每项完整可跑口径:模块级 `bpf_text`+主守卫+Makefile(check 目标)+防剧透 README(任务与提示在前、实现思路独立成节在后)+验证状态标注(编译级=BPF() 构造实跑通过;运行级一律待验证)。③verify-build.sh 扩展:①–⑤骨架断言+01-exec-count 探针+练习×3 探针。④§7 正文:程序逐段走读(内核态/用户态/运行方式/预期输出示例表格)。
- [x] **Step 2(验证):** 每项源码编译探针实跑 COMPILE OK 留痕(5 项);`bash book/examples/chapter-10/scripts/verify-build.sh` 全绿(PASS=5+骨架项、FAIL=0、exit 0)+负路径 exit 1 留痕;grep exercises 零禁语;§7 行号与 exec_count.py 实际行一致。
- [x] **Step 3(提交):** `git commit -m "feat(ch10): 自定义 BCC 程序、示例资产与三项练习"`

### Task 6: BCC/libbpf 定位专节 + 排错/总结/参考(矩阵 267+268 定位点)

**Files:**
- Modify: `book/chapters/10-bcc-toolkit.md`(续写 §8、§9、验收清单、§10 总结、§11 参考)

**Interfaces:**
- Consumes: Task 2 的运行时编译机制叙述与 §1 架构图(定位节不重复讲机制,只做取舍对照);Task 3/4 的编译级证据原文(定位节的实证论据);ch09 §3 层②/§6/§8 实节锚点(交叉引用)。
- Produces: §8「BCC 与 libbpf:两条路线的分工与取舍」(定位专节):BCC 前端路线(运行时编译、开发即写即用、代价=依赖目标机内核头——以本机两类编译缺口为实证:fs.h static_assert 与 ns_common ns_id 全文原文+最小探针结论)vs libbpf/CO-RE 路线(ch09 已讲:一次编译到处运行,交叉引用 ch09 §3 层②);选型建议表(场景×路线×理由);与 ch11 bpftrace 的衔接预告。§9「常见问题与排错」:三类真实素材逐条(编译类:两类内核头缺口——错误原文/归因探针/修复路径方法论级(升级 bpfcc、适配头);权限类:EPERM/tracefs 0700/unprivileged_bpf_disabled,引用 check-env.sh ④段;挂载点类:blk_account_io_start 等符号随内核演进的方法论级判别法(kallsyms 符号名探测));章末「完整章节验收清单」(形态同 ch09 :940);§10 总结;§11 本章参考来源(BCC 官方 tutorial/reference、bpfcc-tools 包文档、Linux kernel documentation BPF subsystem、内核源码树 v6.6.163、ch09 交叉文献)。

- [x] **Step 1(实施):** 按 Interfaces 所列写 §8/§9/验收清单/§10/§11;定位节对照表逐行给理由,两路线差异落到本机可证事实,不写泛泛优劣。
- [x] **Step 2(验证):** 交叉引用逐条解析(ch09 实节锚点、章内小节号)无悬空;排错三类素材每条含「现象→归因→处置」闭环且引用真实输出;验收清单逐项对应前文小节号;禁语/三标注终扫;wc -m 留痕。
- [x] **Step 3(提交):** `git commit -m "docs(ch10): BCC/libbpf 定位专节与排错总结参考"`

### Task 7: 教学标准自查 + 篇幅 + README 回填 + 断链清零

**Files:**
- Modify: `book/chapters/10-bcc-toolkit.md`(自查回修)
- Create: `book/examples/chapter-10/README.md`(章级资产总览)

**Interfaces:**
- Consumes: Task 1–6 全部产物;ch09 README 形态(目录表/环境前提/验证状态说明三段)。
- Produces: chapter-10 README 含「最近一次全量验证」行(verify-build.sh 实跑 PASS/FAIL 数字+日期,同 ch09 README :52 口径);全章可交付状态。

- [x] **Step 1(实施):** ①五条教学需求逐条自查表写进任务登记:实质中文叙述+集成示例(矩阵 261/263/264)、可视化(266)、排错(267)、总结参考(267)、五层环境+原理注解+双视角+exercises 参考实现(STYLE 四条教学规范)——逐条给出对应小节号;②`book/examples/chapter-10/README.md`:目录结构表(00-env/01-exec-count/exercises/scripts+各自主题/挂载点/输出机制)、环境前提(check-env.sh 用法)、统一「构建」模式说明(BCC 无构建→编译级=BPF() 构造探针,口径与 verify-build.sh 一致)、验证状态说明;③全章交叉链接逐条解析(wc -m、相对路径 ../examples/..)0 断链。
- [x] **Step 2(验证):** 篇幅终查 wc -m ∈ [40000,55000](超上限按 Task 6 登记的压缩预案执行并复跑断链;低于下限先查六件套走读深度不足再补);禁语全章 grep 零命中(「已验证通过/验证通过/计划代码/计划脚本/待补」);三标注在场抽查 ≥6 处;verify-build.sh 复跑全绿并将结果回填 README。
- [x] **Step 3(提交):** `git commit -m "docs(ch10): 教学标准自查与 README 回填断链清零"`

### Task 8: main-agent 主审(定位与可复制性)+ tasks.md 勾选收口(矩阵 268)

**Files:**
- Modify: `book/chapters/10-bcc-toolkit.md`、`book/examples/chapter-10/README.md`(主审回修)
- Modify: `openspec/changes/generate-ebpf-book/tasks.md`(勾选 261–268 行 8 项)

**Interfaces:**
- Consumes: Task 1–7 全部产物与登记。
- Produces: 主审记录(任务登记);tasks.md 8 项勾选+提交(协调者专管动作在本任务收口执行)。

- [ ] **Step 1(主审专项):** ①矩阵 268 两点:BCC/libbpf 定位专节是否立场清晰且与 ch09 不矛盾不重复;命令可复制性逐条核查——每条命令含全路径或已说明 `-bpfcc` 后缀发行版差异、环境假设、预期输出(选项旗标与 `/usr/sbin` 实际脚本 --help 口径一致);②五条教学需求复核;③行号/锚点抽检 ≥10 处(/usr/sbin 脚本行号、v6.6.163 行号、exec_count.py 行号、交叉引用);④与 ch05–09 成稿先例格式一致性(检查点/三标注/验收清单/参考来源);问题回修(回修净增守 55000 上限)。
- [ ] **Step 2(提交回修):** 如有回修:`git commit -m "feat(ch10): 主审专项回修(定位与可复制性)"`;
- [ ] **Step 3(勾选收口):** `openspec/changes/generate-ebpf-book/tasks.md` 261–268 行 8 项勾选,确认 `.comet/**` 未入库,`git commit -m "docs(ch10): 勾选第 10 章矩阵任务"`

---

**篇幅口径(供用户过目可调):** 全章目标 wc -m ∈ [40000, 55000],实落预期 48–52k。理由:六件套逐段走读每件 3.5–4.5k(内嵌 C+Python 侧+双路径动手+检查点+编译级证据)合计 22–26k;架构/绑定/运行时编译/安装五层约 15–18k;自定义程序与示例走读约 5k;可视化 2.5k;定位专节 3k;排错 4k;验收/总结/参考 2.5k。下限 40k 兜底教学组件完整兑现,上限 55k 与 ch08 先例对齐(ch10 无 ch08 式内核机制深潜,但工具件数×双视角组件多)。ch09 42163、ch08 54987 为两侧先例。
