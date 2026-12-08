# 已完成章节审核报告

审核日期：2026-12-08

## 审核范围

纳入：Chapter 2–9、Chapter 17。Chapter 1 仍有 2 项矩阵任务未完成；Chapter 10 由 GLM 正在生成；两者不作为本轮完整章节验收对象。

## 总结

| 维度 | 结果 |
|---|---|
| 知识点覆盖 | Chapter 2–9、17 均有对应正文和独立资产；Chapter 5–8 的资产偏源码走读，需补统一可重复性证据 |
| 当前 7.x 编译级验证 | Chapter 2 `4/4`、Chapter 3 `11/11`、Chapter 4 `13/13`、Chapter 9 `13/13`、Chapter 17 `9/9` 均通过 |
| Shell 脚本语法 | 纳入章节脚本 `bash -n` 全部通过 |
| Markdown 链接 | 未发现真实断链；Chapter 8 一处为正则误报 |
| 4.19.x/6.6/7.x 运行级验证 | 未完成；当前主会话无 root，且容器共享宿主内核，不能用一个 7.x 容器替代 4.19/6.6 |
| Chapter 5–8 静态引用机检 | **阻塞**：4 个脚本全部引用不存在的 `/work/linux/linux-6.6.78` |

## Findings

### IMPORTANT-1：Chapter 5–8 的走读证据不可复现

证据：

- 在场源码树：`/work/linux/linux-4.19.325`、`/work/linux/linux-6.6.163`。
- 缺失源码树：`/work/linux/linux-6.6.78`。
- 实测结果：
  - Chapter 5：`TOTAL=43 PASS=0 FAIL=43`
  - Chapter 6：`TOTAL=32 PASS=0 FAIL=32`
  - Chapter 7：`TOTAL=44 PASS=0 FAIL=44`
  - Chapter 8：`TOTAL=38 PASS=0 FAIL=38`

影响：这些章节不能在当前仓库环境中按 README 重现源码行号和切片结果。建议统一迁移到在场的 v6.6.163，并重新锚定正文、README、citations.txt 和脚本；或者恢复精确的 v6.6.78 源码树。

### IMPORTANT-2：运行级验收尚未覆盖 4.19.x–7.x

当前环境只有 7.x 编译证据，且 UID 1000、`unprivileged_bpf_disabled=2`。因此：

- Chapter 2/3/4/9/17 的章级 PASS 只是编译级；
- Chapter 3 bad/fixed 还没有实际加载期 verifier 日志对照；
- Chapter 4 类型画廊还没有逐类 attach/trigger 证据；
- Chapter 8 CO-RE 还没有在多个 BTF 内核上验证同一对象的行为；
- Chapter 17 还没有特权 veth/netns 下的 attach、流量、stats、tcpdump 和 teardown 证据。

建议为 4.19.x、5.10/5.15、6.6、7.x 分别保存环境报告，并逐示例记录“构建→加载→挂载→触发→观测→清理”六步结果。4.19.x 若缺 BTF 或不满足某程序类型/辅助函数要求，应明确标记为特性不支持，而不是笼统标为兼容。

### MINOR-1：部分源码走读 README 缺少统一验证状态标签

涉及 Chapter 5–8 的多个走读和练习 README。建议按 `book/STYLE.md` 补齐环境前提、实际命令、预期/实测输出、失败模式、清理步骤和验证级别。

### MINOR-2：Chapter 1 不应列为完整章节

正文和示例已存在，但 tasks.md 仍有 2 项未完成任务；后续总体验收应将它列为“已落盘、未收口”，不要与 Chapter 2–9/17 同列为完整章。

## 已生成的审计材料

- `.superpowers/audits/2026-12-08-completed-chapters/manifest.md`
- `.superpowers/audits/2026-12-08-completed-chapters/knowledge-coverage.md`
- `.superpowers/audits/2026-12-08-completed-chapters/structure.md`
- `.superpowers/audits/2026-12-08-completed-chapters/example-integrity.md`
- `.superpowers/audits/2026-12-08-completed-chapters/build-evidence.md`
- `.superpowers/audits/2026-12-08-completed-chapters/kernel-compatibility.md`

本轮没有修改任何章节正文、示例源码、Chapter 10 文件、Comet 状态或 OpenSpec tasks.md。
