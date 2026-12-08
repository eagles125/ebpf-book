# Completed Chapters Audit Plan

> **For agentic workers:** This is a read-only audit plan. Do not modify chapter prose, examples, Comet state, or OpenSpec checkboxes while auditing. Record findings with evidence and propose patches separately.

**Goal:** 对已完成的 Chapter 2–9 与 Chapter 17 做知识点覆盖、真实运行可重复性、示例资产、链接、编译证据、验证口径和 4.19.x–7.x 内核兼容性审核，并生成可追踪的章节级与总体验收报告。

**Architecture:** 以任务矩阵和 `book/STYLE.md` 作为验收基线；先建立知识点—示例映射，再分层检查正文、示例、实际运行路径和内核特性矩阵，最后汇总为阻塞问题、重要问题和建议项。Chapter 10 及之后正在生成的章节不纳入范围，避免与 GLM 并发写入冲突。

**Tech Stack:** Markdown、Bash、Git、OpenSpec task matrix、章节 Makefile/verify-build.sh、ripgrep。

## Global Constraints

- 审核范围固定为任务矩阵已完成的 Chapter 2–9 与 Chapter 17，以及对应 `book/examples/chapter-02/` 至 `chapter-09/`、`chapter-17/` 资产；Chapter 1 有未完成矩阵任务，Chapter 10 由 GLM 处理，均不纳入本轮完整验收。
- 不修改 Chapter 10、Comet 状态文件、OpenSpec tasks.md、已有章节正文或示例源码。
- 不把编译级通过写成加载/运行级通过；无 root 或特权环境时必须保留“运行级待验证”。
- 每个发现必须包含文件路径、行号或命令、实际输出、严重级别和建议处置。
- 审核命令只能生成忽略的构建产物或临时日志；不得操作物理网卡、生产接口或宿主网络。
- “完整示例”必须同时满足：有重要知识点对应的独立示例、README 给出可复制步骤、在目标环境完成真实运行或明确记录运行阻塞；仅 clang/make 通过不算运行验收。
- 兼容性按 4.19.x、5.10/5.15、6.6、7.x 四档记录；每档区分编译、加载、挂载、触发、观测和清理六个阶段。4.19.x 不满足某个示例的最低特性时必须给出具体特性和证据，不得笼统写“兼容”。

---

### Task 1: 建立完整章节审核清单

**Files:**
- Read: `book/chapters/`, `book/examples/`, `openspec/changes/generate-ebpf-book/tasks.md`, `book/STYLE.md`
- Create: `.superpowers/audits/2026-12-08-completed-chapters/manifest.md`

**Checks:**

- 列出 Chapter 1–9、17 的正文文件、示例目录、是否存在章级 README、是否存在 `verify-build.sh`。
- 对照 tasks.md 统计每章矩阵任务是否全部勾选；未勾选章节不称为“完整”，但可列为“已落盘/未收口”。
- 明确排除 Chapter 10 及其当前 `Task 1` 状态。

### Task 2: 知识点—示例覆盖审核

**Files:**
- Read: 目标章节正文、`book/STYLE.md`、对应示例 README/源码
- Create: `.superpowers/audits/2026-12-08-completed-chapters/knowledge-coverage.md`

**Checks:**

- 为每章建立表格：重要知识点、正文位置、独立示例、触发方式、观测输出、清理步骤、最低内核特性。
- 重点覆盖：Chapter 2 八要素与 map 生命周期；Chapter 3 verifier 失败/修复对；Chapter 4 程序类型与挂载点；Chapter 5–8 内核实现、JIT、map/helper、BTF/CO-RE；Chapter 9 观测工具链；Chapter 17 XDP/ACL/conntrack/TC-NAT/Go 控制面。
- 标记只有概念讲解而没有可执行示例的知识点，或示例存在但正文没有逐段解释的知识点。

### Task 3: 正文结构与教学规范审核

**Files:**
- Read: 每个目标章节 Markdown、`book/STYLE.md`
- Create: `.superpowers/audits/2026-12-08-completed-chapters/chapter-structure.md`

**Checks:**

- 检查学习目标、导读、原理/内核实现、实战或操作说明、可视化、排错、总结、参考来源等章节要素。
- 对实战章节检查五层环境、核心代码注释、教师/学生双视角和课后任务。
- 检查是否存在“计划代码/计划脚本/待补/TODO”等未完成措辞、空洞提纲和未标注的运行级断言。
- 记录篇幅、标题层级、中文术语和代码块语言标注问题。

### Task 4: 示例资产、链接与命令审核

**Files:**
- Read: 对应 `book/examples/chapter-*`, 所有 Markdown 链接和 README
- Create: `.superpowers/audits/2026-12-08-completed-chapters/example-integrity.md`

**Checks:**

- 解析章节到示例文件、示例到章节/附录的相对链接，记录断链和路径大小写问题。
- 检查 README 中的环境前提、构建/运行命令、预期输出、失败点和验证状态是否与实际文件一致。
- 检查示例源码、Makefile、脚本是否齐套；不因构建产物被 `.gitignore` 排除而误报缺失。
- 检查危险示例是否有 veth/lo 安全警告和 teardown 步骤。

### Task 5: 多内核真实运行验收矩阵

**Files:**
- Read: 各章 README、`00-env/check-env.sh`、`scripts/verify-build.sh`、loader 和 teardown 脚本
- Create: `.superpowers/audits/2026-12-08-completed-chapters/kernel-compatibility.md`

**Checks:**

- 为 4.19.x、5.10/5.15、6.6、7.x 分别记录：kernel config、BTF、tracefs、bpffs、helper/program type、libbpf/bpftool 版本。
- 对每个运行示例执行并记录：编译 → 加载 → verifier 接受 → attach → 触发 → 输出/计数 → detach/teardown。
- Chapter 17 只在 veth/netns 隔离拓扑中运行 XDP/TC；任何物理网卡挂载均视为测试失败和安全阻塞。
- 如果当前会话只有 7.x，先完成 7.x 实测，再把 4.19.x/6.6 标记为“待对应内核实测”，并列出不能由容器镜像替代的原因。

### Task 6: 编译级验证与证据口径审核

**Files:**
- Read: 各章 `scripts/verify-build.sh`、README 验证记录、已有报告
- Create: `.superpowers/audits/2026-12-08-completed-chapters/build-evidence.md`

**Checks:**

- 在当前环境运行已有章级验证脚本；仅运行不加载 BPF、不创建拓扑、不挂 XDP/TC。
- 对失败项保留完整 stderr，并区分源码失败、依赖缺失、Go 模块网络失败和权限阻塞。
- 将当前工具链、内核、BTF、UID、`unprivileged_bpf_disabled` 写入证据；不得把旧环境输出冒充当前实测。
- 对 README 中“已通过”的历史结果标注其日期和环境，发现与当前环境不一致时列为证据陈旧问题。

### Task 7: 交叉章节一致性审核

**Files:**
- Read: 目标章节、`book/README.md`、附录和参考来源
- Create: `.superpowers/audits/2026-12-08-completed-chapters/consistency.md`

**Checks:**

- 检查章节目录、章节标题、示例目录和附录链接是否一致。
- 检查术语（映射、辅助函数、程序类型、挂载点、CO-RE 等）、验证标签和安全警告是否遵循 STYLE.md。
- 检查内核版本、libbpf/cilium/ebpf 版本、源码行号和“已验证/预期输出”口径是否互相矛盾。
- 检查跨章引用是否指向已存在章节或明确标注未来章节。

### Task 8: 汇总报告与修复队列

**Files:**
- Create: `.superpowers/reports/2026-12-08-completed-chapters-audit.md`

**Output:**

- 章节状态表：完整、部分完成、阻塞、证据过期。
- Findings 分级：CRITICAL（错误验收或安全风险）、IMPORTANT（章节交付缺口）、MINOR（口径/格式/可复制性）。
- 每项包含证据、影响、建议修复文件和是否需要重新运行验证。
- 不直接修改 GLM 正在生成的 Chapter 10；待用户确认后另开修复批次。
