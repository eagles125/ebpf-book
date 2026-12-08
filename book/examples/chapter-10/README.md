# 第 10 章独立示例资产

本目录是《第 10 章 BCC 工具集》的配套示例代码。本章走读对象是发行版包安装的系统脚本(六件套 `*-bpfcc`,位于 `/usr/sbin`,正文 §4/§5 逐件走读),本目录不复制其副本;资产为环境自检、章级机检与自写程序(BCC Python 栈,无构建产物)。

## 目录结构

| 目录 | 对应正文 | 演示主题 | 挂载点 | 输出机制 |
|---|---|---|---|---|
| `00-env/` | §2 五层环境、§3.2 三支探针 | 五段环境自检 + 三档结论([1] 编译级/[2] 加载级/[3] 走读级) | -(只探测与编译探针,不加载) | 逐段 OK/FAIL 行 + 三档结论 |
| `01-exec-count/` | §7 自定义程序逐段走读 | execve 按进程名计数(聚合式,Ctrl-C 降序打印) | `kprobe/execve`(`get_syscall_fnname` 解析) | `BPF_HASH` → `get_table` 遍历 |
| `exercises/01-uid-dim/` | 课后扩展任务 1(改写) | 计数 key 扩为 (uid, comm) 二元组,root 与普通用户分开计数 | `kprobe/execve` | `BPF_HASH` → 遍历打印 |
| `exercises/02-perf-stream/` | 课后扩展任务 2(新增) | 计数 map → perf buffer 流式上报,计数语义落用户态 | `kprobe/execve` | `BPF_PERF_OUTPUT` → 回调逐行 |
| `exercises/03-mini-exec-snoop/` | 课后扩展任务 3(综合) | execsnoop 微缩:enter/exit 关联 + 读 filename | `kprobe`+`kretprobe`/execve | `BPF_PERF_OUTPUT` → 三列流式 |
| `scripts/verify-build.sh` | 全章 | 编译级机检(断言①–⑨,FAIL≠0 时 exit 1) | - | PASS/FAIL 汇总 + 退出码 |

## 环境前提

先运行环境自检(无 root 可跑):

```bash
bash book/examples/chapter-10/00-env/check-env.sh
```

统一要求(本机 Ubuntu 24.04 实测,其他发行版按正文 §2.6 口径):

- `bpfcc-tools` / `libbpfcc` / `python3-bpfcc` 三包(本机 0.29.1),`import bcc` 可验绑定;
- 与运行内核一致的 `linux-headers-$(uname -r)`——内核头是 BCC 编译层的命门,头不在场或不自洽则环 2 编译当场失败(正文 §1.3/§3.2 两类缺口);
- 加载与运行需 root(或视内核策略具备 `CAP_BPF`+`CAP_PERFMON`);非 root 且 `kernel.unprivileged_bpf_disabled=2` 时,含 map 的程序 `BPF()` 构造在 map 创建处报 `could not open bpf map: ... Operation not permitted`,属权限面预期现场而非故障(正文 §4.2/§9.2 同判据);
- 三档结论解读:`[1] 编译级 PASS` = 前端 clang 可编译基线探针、两支缺口探针按基线预期失败;`[2] 加载级 预期` = 本机非 root 档,一切加载运行按「预期输出示例/运行级待验证」表述;`[3] 走读级 PASS` = 六件套脚本与 v6.6.163 走读树在场,行号坐标 `sed -n` 可本机复核。

## 统一「构建」模式

BCC 路线没有构建步骤——无 make、无产物落盘(正文 §1.2 交付形态坐标)。本章资产的编译级验证统一为 **`BPF()` 构造探针**:`python3 -I` 下把内嵌 C 送 `BPF(text=…)` 真实编译、不加载,三分类判别规则与 `verify-build.sh` 断言⑥–⑨一致:

```text
exit 0                                               -> COMPILE OK(编译级通过)
exit 1 + could not open bpf map + 无 clang error 行  -> COMPILE OK(判别级:失败点
                                                        map 创建 EPERM = 加载级权限面)
其余(clang error 行等)                              -> FAIL,归因首条 error 行
```

`01-exec-count/` 与三项练习目录内 `make check` 即上述判别的封装。map 源码判别级说明:`BPF_HASH`/`BPF_PERF_OUTPUT` 声明落到内核都要建 map,非 root 下「map 创建 EPERM」与「编译错误」用有无 clang `文件:行:列: error:` 行区分——前者是权限面、编译已过(判别级计编译级通过),后者才是编译面失败。六件套走读不涉及构建,行号坐标一律 `sed -n` 当场复核。

## 验证状态说明

本章示例与三项练习的验证状态在各 `README.md` 末尾逐项标注,遵循 `book/STYLE.md` 的约定:

- **最近一次全量验证**:2026-12-09 在仓库根实跑
  `bash book/examples/chapter-10/scripts/verify-build.sh`:
  **PASS=9(00-env 自检 1 + 六件套路径 1 + 基线探针 1 + fs.h 缺口探针负路径 1 + 目录探测负路径 1 + exec_count 与练习×3 编译级探针 4)、FAIL=0,退出码 0**;
  其中 exec_count 与三项练习四支探针均落在 `could not open bpf map`、无 clang error 行,按「编译级通过(判别级)」计 PASS。这是编译级机检,不包含加载与运行。
- **负路径在场**:断言④(fs.h 缺口探针必 FAIL)与断言⑤(`BCC_TOOL_DIRS` 指向不存在目录复跑 `check-env.sh` 必须 exit 1)把「失败判定生效」本身作为断言,机检不是永远 PASS 的假断言。
- **运行级待验证**:编写环境非 root,加载、挂载与输出均未实跑;各 README 中的「预期输出示例」为教学说明,不是本地运行结果(运行级预期档)。
