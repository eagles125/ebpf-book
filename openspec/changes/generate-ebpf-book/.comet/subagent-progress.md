# Comet 检查点 — generate-ebpf-book(Batch 4:ch09 闭环,ch10 计划就绪)

> **⏸ 暂停点(2026-12-08,用户休息)**:ch10 计划已成稿、预检通过、已推送(origin/master ≥ 961b982),无后台任务在跑。**待用户决策:ch10 计划批准**(原三选项:①批准执行②调整③暂停)。**恢复路径**:重新走 /comet-classic Step 0/1 → 本检查点。若用户只说「继续」,默认按①执行——依据:Batch 4 总体规划(含 ch10)已于 2026-11-08 过目,工作方式与教学标准为既定口径,本计划属该既定路线的执行细化;ch09 先例即同模式全程推进、章终态经 final review 与用户见面。若用户提出调整,按其改动点修订计划后再派发。

> **▶ 已恢复(2026-12-07)**:暂停点已消费,恢复路径①命中(T5 报告完整),T5 审查/修复闭环完成。

- Plan: docs/superpowers/plans/2026-11-08-chapter09-retrofit-teaching.md(7 任务,base c37b5f6;免设计文档——用户 2026-11-08 拍板「先看总体规划」后「请继续」按建议推进;comet plan 指针已切换)
- 工作方式(用户已确认,不得重新询问):isolation=current(master)、build_mode=subagent-driven-development(dispatch confirmed)、tdd_mode=direct、review_mode=thorough(每任务 reviewer,审查-修复最多 2 轮)
- 当前 Task:ch10 计划 1/8「环境资产前置」待批准后派发(comet plan 指针已切 2026-12-07-chapter10-bcc-teaching.md,base 755b552;8 任务;篇幅 [40k,55k] 实落预期 48–52k;BCC 三级编译证据口径;预检无阻塞冲突)
- ch10 计划要点(用户过目版):从零写全章(10-bcc-toolkit.md 不存在);六件套在 /usr/sbin 带 -bpfcc 后缀(矩阵 268 可复制性真实考点);opensnoop 编译通过档/其余五件内核 7.0 头缺口受阻档(fs.h static_assert 与 ns_common ns_id,最小探针已归因)→转三重教学资产(分档证据/排错实证/BCC vs libbpf 定位硬论据);自定义程序与练习 include 限 ptrace.h+sched.h;内核行号落锚 v6.6.163;Lua 绑定未装→方法论级
- ⏸ 上一暂停点已消费(2026-12-07 记录的 ch10 开工拍板,用户「请继续」按默认①触发计划撰写)
- Final review 转后续批次的持久裁定:①凡触内核源码行号一律以**在场树**重新落锚(6.6.78 引证已不可复核,6.6.163 近似差 3 行内容为真);②ch10+ 复用章级 README 落地表时拆短 exercises 行;③exercise loader 模板 getopt h 分支如需改走全书专项;④练习 02 README「全集」→「主要错误码」、:419 pgrep `| head -1`、opensnoop_mf.bpf.c:73「缓冲」→「inflight 已满」——三处均为下次触碰时的顺手项,不单独开修
- ⚠️ 环境事实(后续批次必读):走读树 /work/linux/linux-6.6.78 已缺位(仅余 6.6.163/4.19.325);本机内核现为 7.0.0-44-generic,tracefs 已挂载但 0700;章内「本机实跑」类表述已按 2026-12-07 实态刷新(R3/R4/R6);comet run-state.json 的 currentStep 字段与 phase 漂移(expected execute got plan,2026-12-07 record-check 时暴露)——守卫以 .comet.yaml phase 为准不受影响,留待 build→verify 边界随 transition 事件自然复位
- 机检证据链(2026-12-07):verify-build.sh 正路径 PASS=13 exit 0 多次实跑(T6×3/T7×1/final reviewer 静态构成本审/协调者终验 /tmp/ch09-verify-final.log),负路径 exit 1 留痕(T5);check-env.sh 实跑逐字一致(final reviewer 复现)
- Task 6 完成(d9c5f99+37bf1dc,review Approved C0/I1(plan-conflict 专节 GAP)/m2;独立复核全量重扫零新发现;wc 41353;断链 0;禁语零命中;plan 勾选 934f2fc;mT6-1/mT6-2 台账留痕)
- Task 5 完成(9367062+4c96091+e4977ce;review Approved C0/I1(plan-conflict→用户裁决按字面 failed→kind 两值)/m4;fix re-review ADDRESSED 无新破坏;verify-build PASS=13;plan 勾选 82d7be7;mT5-1..m4 已台账处理,mT5-1 归 T6)
- Task 4 完成(a9691bd+8759fe5+5593776,1 轮修复收敛:review Needs fixes I1=:408 --pid 残留,fix re-review ADDRESSED 无新破坏;wc -m 40815;plan 勾选 405f6cd;mT4-1/mT4-2 记台账归 T6 顺手清偿)
- Task 3 完成(7ba8084+6eebee4,恢复:实现已提交但报告因会话中断未写出,未重复派发;review 一次通过 Approved C0/I0/m3,§8 五段摘录与示例源码逐字一致、输出块与真实 printf 字节一致;minors mT3-1/mT3-2 归 T4 顺手清偿,mT3-3 观察项留台账;plan 勾选 T1–T3 task-checkoff PASS,39a410c)
- Task 2 完成(95f5ffc+77b4659,review 一次通过 Approved C0/I0/m3;「计划」21→0;§3 五层与 ch02/05/08 同构;全章 26556)
- Task 1 完成(8399d30+5268817,review 一次通过 Approved C0/I0/m5;计划外发现:nfctl Go 控制面从未编译过,授权最小修复已兑现;verify-build 10/10+负路径 exit 1;ch09 示例此前「已编译级验证」声明由此坐实)
- Batch 4 总体规划已过目(2026-11-08):ch09 改造(7 任务)→ ch10 BCC → ch11 bpftrace → ch12 性能诊断 → ch13 网络 → ch14 可视化平台;每章开工点=设计拍板;ch07 无 sockmap 内容(ch13 该节全新,勿虚构回指);ch10-14 编译级锚点已探明(bpftrace -d 无 root 可用/BCC bpfcc-tools 已装/promtool 缺、无 k8s 集群)
- ⚠️ 编排文件保护:本文件与 `.comet/**`、plan checkbox 为控制器专管——subagent 不得触碰,不得对其执行 git restore/checkout/stash

## 已完成批次与章节

- **Batch 3(第 5–8 章)验收完成**(2026-11-08,c37b5f6,已 push):批次验证报告 docs/superpowers/reports/2026-11-08-generate-ebpf-book-batch3-verify.md;ch08 SDD 台账 .superpowers/sdd/2026-11-02-chapter08-teaching/progress.md(14 任务全 ledger+延后项)
- **第 8 章**停靠 7dfde35:14/14 任务、终审 Approved、章 54987 ∈ [40k,55k]、机检 38/38、练习 9/9+6/6;⚠️台账勘误(未来触及 ch08 锚点者注意):verifier.c "future proofing"=:15753、bpf_check_uarg_tail_zero=:15754、注释区间=:15749-15751、verifier %8=:15771(旧记均偏 1);切片器汇总缺行实为「结论」行(tail -5 口径)
- ch07 已收口(park 检查点 de78ef1);ch02–06 状态见 git 历史与各自验收记录;ch17/ch01/ch09-骨架为早期批次(1-4 部分完成,9 章骨架待本批次改造)
- ⚠️ 推送状态:origin/master = c37b5f6;自 c37b5f6 起新增提交待下次 push(用户已授权 push,沿用 gh 凭据助手 `git -c credential.helper='!gh auth git-credential' push origin master`)
