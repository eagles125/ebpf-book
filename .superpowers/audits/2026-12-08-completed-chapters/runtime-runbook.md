# 特权运行验收清单

本清单只在 disposable root 容器/主机执行；容器必须使用目标宿主内核，不能通过更换 Ubuntu 镜像伪造 4.19/6.6/7.x。

## A. 环境留痕

```bash
cd /work/ai/ebpf-book
{
  date -Is
  id
  uname -a
  bpftool version
  bpftool feature probe kernel
  test -r /sys/kernel/btf/vmlinux && echo BTF_OK
  mountpoint /sys/fs/bpf || true
  mountpoint /sys/kernel/tracing || true
  cat /proc/sys/kernel/unprivileged_bpf_disabled 2>/dev/null || true
} | tee "/tmp/ebpf-runtime-$(uname -r).env.log"
```

## B. 每个示例的六步判定

对每个 README 中的主示例和练习执行并记录：

1. `make clean all` 或该示例的构建命令；
2. loader 返回成功且 verifier 未报错；
3. attach 命令返回成功；
4. 用 README 指定的触发命令产生事件/报文；
5. 观察 map、ring/perf buffer、conntrack、stats 或 tcpdump 输出；
6. Ctrl-C/detach 后确认没有残留 link、qdisc、netns 或 pin。

每步记录命令、退出码、关键输出和环境内核版本。

## C. Chapter 2–4、9

- Chapter 2：运行 `01-trace-stat`，用循环进程触发 `sched_switch`，确认 `switches`/`total` 增长。
- Chapter 3：运行 `01-pkt-parse` 通过路径；对 7 对 bad/fixed 分别加载，记录 verifier 接受/拒绝日志，不能只看 clang 编译。
- Chapter 4：按 `01-multi-observe`、`02-xdp-tc` 和类型画廊的 README，按 tracepoint/kprobe/XDP/TC/cgroup/socket 等类型分别记录 attach 和触发结果。
- Chapter 9：逐项运行 01–09 主示例及 exercises；每项按其 README 的触发命令记录输出，Go Netfilter 单独记录依赖与 netfilter hook 结果。

## D. Chapter 17

每个阶段都先执行：

```bash
cd /work/ai/ebpf-book/book/examples/chapter-17
bash scripts/setup-veth.sh setup
ip netns exec ns-client ping -c 3 10.0.2.2
```

然后按 01 → 05 README 顺序运行。只允许使用 `veth-fw-c`/`veth-fw-s`，禁止物理网卡。每个阶段结束：

```bash
bash scripts/setup-veth.sh teardown
ip netns list
```

阶段 4/5 的验收同时记录 NAT 计数和 tcpdump；当前实现的回程 un-NAT 限制必须按 README 解释，不以 iperf 成功作为唯一判据。

## E. 内核矩阵

在 4.19.x、5.10/5.15、6.6、7.x 各自宿主机重复 A–D。每个内核单独保存 `/tmp/ebpf-runtime-<uname-r>.*`；若缺 BTF、helper、program type 或 attach 能力，记录为该示例的特性缺口，不改写成“兼容”。
