# 示例资产、链接与命令审计

## 自动检查结果

- 纳入章节全部 shell 脚本通过 `bash -n`，`bash_syntax_fail=0`。
- 章节 Markdown 链接扫描未发现真实断链；Chapter 8 的普通中文括号被正则误判为链接，人工确认不是断链。
- Chapter 17 README/脚本中均能找到 veth/物理网卡安全警告或拓扑清理提示。
- Chapter 2、3、4、9、17 的章级验证脚本已在当前 7.x 环境退出 0。

## README 证据缺口

以下 README 未被自动扫描到统一的“验证状态/编译验证/运行级待验证”标签，需要人工补查其实际语义：

- Chapter 5：`01-source-map/README.md`
- Chapter 6：`02-jit-x86/README.md`、`03-jit-arm64/README.md`、两个练习 README
- Chapter 7：`04-helper-dispatch/README.md`、`05-map-internals/README.md`、两个练习 README
- Chapter 8：`04-relo-slicer/README.md`、`05-kernel-relo/README.md`

这不是自动判定为错误，但在“所有示例可重复实验”的新标准下必须逐个补足：环境前提、命令、预期/实测输出、失败模式、清理步骤和验证级别。

## 重要一致性问题

Chapter 5–8 的正文、README、引用清单和脚本大量使用 `v6.6.78`，而当前在场源码树为 `v6.6.163` 和 `v4.19.325`，`v6.6.78` 不存在。其 `verify-citations.sh` 已实测全量失败，因此这些示例目前不能称为在当前环境可重复执行。
