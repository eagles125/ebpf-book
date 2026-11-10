# Comet 检查点 — generate-ebpf-book(ch09 改造,Batch 4 首项)

> **⏸ 暂停点(2026-11-11,用户休息)**:Task 5 implementer 仍在后台运行,让其自然收尾(自行提交+写报告),完成后协调者只登记不派审。**恢复路径**:重新走 /comet-classic Step 0/1 → 本检查点 → ①若 task-5-report.md 存在且含状态行/提交哈希=Task 5 已完成,直接生成审查包(BASE=405f6cd, HEAD=当时 HEAD)派发 thorough reviewer;②若报告缺失但 exercises 提交已在=按 Task 3 恢复先例(协调者实测证据替代自报,直接进入审查,不重复派发);③若两皆无=Task 5 未完成,核对脏工作区归属后重新派发 implementer。任务间禁止暂停的连续执行约束在恢复后继续生效。

- Plan: docs/superpowers/plans/2026-11-08-chapter09-retrofit-teaching.md(7 任务,base c37b5f6;免设计文档——用户 2026-11-08 拍板「先看总体规划」后「请继续」按建议推进;comet plan 指针已切换)
- 工作方式(用户已确认,不得重新询问):isolation=current(master)、build_mode=subagent-driven-development(dispatch confirmed)、tdd_mode=direct、review_mode=thorough(每任务 reviewer,审查-修复最多 2 轮)
- 当前 Task 5「exercises ≥3 项(02 变体按 comm 过滤/05 加 minimal+failed 字段/ring buffer→perf buffer 迁移对照)+verify-build.sh 扩展覆盖」:阶段=implemented(2026-11-11 后台 implementer 回报 DONE_WITH_CONCERNS,9367062+4c96091;报告 task-5-report.md 完整;三项 make exit 0,verify-build PASS=13 正路径 exit 0+负路径 exit 1 还原;误暂存 .comet 事件已复核恢复干净;**恢复后第一步=生成审查包 BASE 405f6cd→HEAD 派发 thorough reviewer**,待审要点见 SDD 台账 Task 5: 待审要点四条)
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
