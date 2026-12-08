# 知识点—示例覆盖初审

状态：第一轮静态审计；运行级证据尚未补齐。

| 章节 | 重要知识点覆盖 | 独立示例/实物 | 当前证据 | 初审结论 |
|---|---|---|---|---|
| 02 | 八要素、指令集、map 全景、`bpf()` 生命周期、tracepoint 统计 | `01-trace-stat`、2 个练习 | 章级 `verify-build.sh` 运行 `PASS=4/4`；运行级未在本会话完成 | 覆盖充分，待特权实测 |
| 03 | verifier 安全模型、状态探索、边界/栈/循环/helper/指针失败 | `01-pkt-parse`、7 对失败画廊、2 个练习 | 章级 `verify-build.sh` 运行 `PASS=11/11`；bad/fixed 仍需加载级对照 | 覆盖充分，加载级待实测 |
| 04 | 程序类型、attach 类型、ctx、helper 白名单、XDP/TC/tracepoint 等 | `01-multi-observe`、`02-xdp-tc`、类型画廊、练习 | 章级 `verify-build.sh` 运行 `PASS=13/13`；不同 hook 的运行级未覆盖 | 覆盖充分，需按 hook 分组实测 |
| 05 | 源码地图、`BPF_PROG_LOAD`、map 生命周期、pin/refcount | `trace-load-path.sh`、`trace-map-ops.sh` | 有脚本和引用校验，但无章级运行/构建汇总 | 知识点有实物，重复性证据不足 |
| 06 | interpreter/JIT、x86/arm64 后端、反汇编、JIT 开关 | `xdp_count`、反汇编脚本、x86/arm64 走读脚本 | 有 Makefile/引用校验；arm64 是走读/交叉目标，未证明本机运行 | 覆盖充分但需区分本机与交叉验证 |
| 07 | helper dispatch、hash/per-CPU/LRU、perf/ringbuf、记账 | 3 个编译示例、helper/map 走读脚本 | 有多个 Makefile；无统一章级运行证据 | 覆盖充分，需统一构建/运行记录 |
| 08 | BTF kinds、`vmlinux.h`、CO-RE 编译/重定位、内核态引擎 | 5 组脚本/示例、`core-read` loader | 有 Makefile/引用校验；CO-RE 跨内核实测未完成 | 覆盖充分，需多内核矩阵 |
| 09 | 12 篇入门路径、kprobe/tracepoint/map/perf/ringbuf/Netfilter | 8 个 C 示例、Go Netfilter、3 个练习 | 章级 `verify-build.sh` 运行 `PASS=13/13`；运行级未完成 | 覆盖充分，需特权运行 |
| 17 | XDP、ACL、conntrack、TC NAT、校验和、Go 控制面、压测 | 5 阶段、4 个练习、拓扑/压测脚本 | 章级 `verify-build.sh` 运行 `PASS=9/9`；运行级/多内核未完成 | 覆盖充分，需隔离网络实测 |

## 初步缺口

1. Chapter 5–8 没有统一的章级 `verify-build.sh`；目前“有示例”不等于“所有示例可重复执行”。
2. Chapter 3 的 bad/fixed 画廊目前证明了 clang 编译口径，尚未证明加载期 verifier 拒绝/接受与 README 关键日志一致。
3. Chapter 4 的类型画廊和 Chapter 8 的 CO-RE 示例需要按程序类型/目标内核分别验收，不能用一个总 PASS 代替。
4. Chapter 17 的阶段 4/5 README 已说明当前拓扑的回程 NAT/可见性限制；验收应同时检查计数、抓包和清理，而不能只看 iperf 成功。
5. 4.19.x、6.6、7.x 的兼容性尚无逐内核运行证据；当前可见环境仅为 7.x 编译级条件。
