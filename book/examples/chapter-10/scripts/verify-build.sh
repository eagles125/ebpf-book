#!/usr/bin/env bash
# 第 10 章编译级机检(BCC 工具集):00-env 自检 + 断言①–⑨,负路径内建。
# 无 root 可执行;只编译不加载(编译级探针走 python3 -I + BPF(text=…),不向内核加载任何 BPF 程序)。
#
# 断言清单(与 ch09 verify-build 的 PASS/FAIL 汇总、FAIL≠0 exit 1 骨架同构):
#   ① bash 00-env/check-env.sh exit 0 且输出含「== 结论」三档标记
#   ② 六件套(-bpfcc 后缀)路径存在(/usr/sbin)
#   ③ 基线探针(ptrace.h + int t(void *ctx){return 0;})编译通过
#   ④ fs.h 缺口探针必 FAIL(负路径内建:断言其失败——内核头缺口是本章编译级叙事的前提)
#   ⑤ 不存在目录探测:BCC_TOOL_DIRS 指向不存在目录复跑 check-env.sh 必须 exit 1
#   ⑥ 01-exec-count exec_count.py 编译级探针(import 后取 m.bpf_text 送 BPF(text=…))
#   ⑦ 练习 01-uid-dim uid_count.py 编译级探针(判别口径同⑥)
#   ⑧ 练习 02-perf-stream perf_count.py 编译级探针(判别口径同⑥)
#   ⑨ 练习 03-mini-exec-snoop mini_exec_snoop.py 编译级探针(判别口径同⑥)
# 退出码:0=无 FAIL(PASS=n FAIL=0),1=存在 FAIL。
# 用法:bash book/examples/chapter-10/scripts/verify-build.sh

set -u
cd "$(dirname "$0")/.."                      # 进入 book/examples/chapter-10

LOG="$(mktemp)"; PROBE="$(mktemp -d)"
cleanup() { [ -n "${LOG:-}" ] && rm -f "$LOG"; [ -n "${PROBE:-}" ] && rm -rf "$PROBE"; }
trap cleanup EXIT
pass=0; fail=0

# probe_compile <c 文件> <日志文件>:编译级探针统一入口,exit 0=编译通过(同 check-env.sh ⑤)
if command -v timeout >/dev/null 2>&1; then
    probe_compile() { timeout 120 python3 -I -c 'import sys; from bcc import BPF; BPF(text=open(sys.argv[1]).read())' "$1" >"$2" 2>&1; }
else
    probe_compile() { python3 -I -c 'import sys; from bcc import BPF; BPF(text=open(sys.argv[1]).read())' "$1" >"$2" 2>&1; }
fi
# first_err <日志文件>:取首条 error 行;无则取首个非空行(兜底归因)
first_err() {
    local l
    l="$(grep -m1 -E 'error:' "$1" 2>/dev/null)"
    [ -z "$l" ] && l="$(grep -m1 -v '^[[:space:]]*$' "$1" 2>/dev/null)"
    printf '%s' "${l:-}"
}
# probe_compile_module <py 文件> <日志文件>:示例模块编译级探针统一入口——逐字探针模式
# (import 示例文件取模块级 bpf_text 送 BPF(text=…),无 root、不加载)。⑥–⑨ 的三分类
# 判别(README「验证状态」同文):exit 0 → 通过;exit 1 + could not open bpf map +
# 无 clang error 行 → 编译级通过(判别级:失败点 map 创建 EPERM=加载级权限面,§4.2
# opensnoop 同判据);其余(clang error 行等)→ FAIL。
if command -v timeout >/dev/null 2>&1; then
    probe_compile_module() { timeout 120 python3 -I -c "from bcc import BPF; import importlib.util as u; s=u.spec_from_file_location('x','$1'); m=u.module_from_spec(s); s.loader.exec_module(m); BPF(text=m.bpf_text); print('COMPILE OK')" >"$2" 2>&1; }
else
    probe_compile_module() { python3 -I -c "from bcc import BPF; import importlib.util as u; s=u.spec_from_file_location('x','$1'); m=u.module_from_spec(s); s.loader.exec_module(m); BPF(text=m.bpf_text); print('COMPILE OK')" >"$2" 2>&1; }
fi

echo "== 断言① 00-env 自检(exit 0 且「== 结论」三档标记在场) =="
rc=0
bash 00-env/check-env.sh >"$LOG" 2>&1 || rc=$?
if [ "$rc" -eq 0 ] && grep -q '^== 结论' "$LOG"; then
    echo "PASS  ① check-env.sh exit 0 且「== 结论」在场"; pass=$((pass+1))
else
    echo "FAIL  ① check-env.sh 退出码 $rc(预期 0)或「== 结论」缺失"; sed -n '1,30p' "$LOG"; fail=$((fail+1))
fi

echo "== 断言② 六件套路径存在(/usr/sbin/*-bpfcc) =="
tools_missing=0
for t in execsnoop opensnoop biolatency biosnoop tcpconnect tcptracer; do
    if [ ! -x "/usr/sbin/$t-bpfcc" ]; then
        echo "FAIL  ② /usr/sbin/$t-bpfcc 不在场"; tools_missing=1
    fi
done
if [ "$tools_missing" -eq 0 ]; then
    echo "PASS  ② 六件套路径全部在场"; pass=$((pass+1))
else
    echo 'FAIL  ② 六件套有缺件(见上)'; fail=$((fail+1))
fi

echo "== 断言③ 基线探针编译通过(ptrace.h + int t(void *ctx){return 0;}) =="
printf '#include <uapi/linux/ptrace.h>\nint t(void *ctx){return 0;}\n' > "$PROBE/base.c"
rc=0
probe_compile "$PROBE/base.c" "$PROBE/base.log" || rc=$?
if [ "$rc" -eq 0 ]; then
    echo "PASS  ③ 基线探针 COMPILE OK——BCC 前端 clang 真实编译,无 root、不加载"; pass=$((pass+1))
else
    echo "FAIL  ③ 基线探针编译失败(exit=$rc)——$(first_err "$PROBE/base.log")"; fail=$((fail+1))
fi

echo "== 断言④ fs.h 缺口探针必 FAIL(负路径内建:断言其失败) =="
printf '#include <uapi/linux/ptrace.h>\n#include <linux/fs.h>\nint t(void *ctx){return 0;}\n' > "$PROBE/fsh.c"
rc=0
probe_compile "$PROBE/fsh.c" "$PROBE/fsh.log" || rc=$?
if [ "$rc" -ne 0 ]; then
    echo "PASS  ④ fs.h 缺口探针按基线预期 FAIL——内核头缺口成立,首条 error: $(first_err "$PROBE/fsh.log")"; pass=$((pass+1))
else
    echo 'FAIL  ④ fs.h 缺口探针意外通过——与本机基线(内核头缺口挡住编译)不符,请复核内核头版本'; fail=$((fail+1))
fi

echo "== 断言⑤ 不存在目录探测 exit 1(BCC_TOOL_DIRS 指向不存在目录复跑 check-env.sh) =="
NEGDIR="/nonexistent-ch10-verify-build/$$"
rc=0
BCC_TOOL_DIRS="$NEGDIR" bash 00-env/check-env.sh >"$LOG" 2>&1 || rc=$?
if [ "$rc" -eq 1 ]; then
    echo "PASS  ⑤ 不存在目录探测 exit 1(BCC_TOOL_DIRS=$NEGDIR)——FAIL 判定生效,机检不是永远 PASS 的假断言"; pass=$((pass+1))
else
    echo "FAIL  ⑤ 不存在目录探测退出码 $rc(预期 1)——FAIL 判定失效"; sed -n '1,30p' "$LOG"; fail=$((fail+1))
fi

echo "== 断言⑥ 01-exec-count exec_count.py 编译级探针(import 后取 m.bpf_text 送 BPF(text=…)) =="
rc=0
probe_compile_module "01-exec-count/exec_count.py" "$PROBE/execc.log" || rc=$?
if [ "$rc" -eq 0 ] && grep -q 'COMPILE OK' "$PROBE/execc.log"; then
    echo "PASS  ⑥ exec_count.py COMPILE OK——BPF() 构造真实编译,无 root、不加载"; pass=$((pass+1))
elif grep -q 'could not open bpf map' "$PROBE/execc.log" && ! grep -qE ':[0-9]+:[0-9]+: error:' "$PROBE/execc.log"; then
    echo "PASS  ⑥ exec_count.py 编译级通过(判别级)——失败点 map 创建 EPERM=加载级权限面,非编译错误(§4.2 opensnoop 同判据): $(grep -m1 'could not open bpf map' "$PROBE/execc.log")"; pass=$((pass+1))
else
    echo "FAIL  ⑥ exec_count.py 编译失败(exit=$rc)——$(first_err "$PROBE/execc.log")"; fail=$((fail+1))
fi

echo "== 断言⑦ 练习 01-uid-dim uid_count.py 编译级探针(判别口径同⑥) =="
rc=0
probe_compile_module "exercises/01-uid-dim/uid_count.py" "$PROBE/uid.log" || rc=$?
if [ "$rc" -eq 0 ] && grep -q 'COMPILE OK' "$PROBE/uid.log"; then
    echo "PASS  ⑦ uid_count.py COMPILE OK——BPF() 构造真实编译,无 root、不加载"; pass=$((pass+1))
elif grep -q 'could not open bpf map' "$PROBE/uid.log" && ! grep -qE ':[0-9]+:[0-9]+: error:' "$PROBE/uid.log"; then
    echo "PASS  ⑦ uid_count.py 编译级通过(判别级)——失败点 map 创建 EPERM=加载级权限面,非编译错误(§4.2 opensnoop 同判据): $(grep -m1 'could not open bpf map' "$PROBE/uid.log")"; pass=$((pass+1))
else
    echo "FAIL  ⑦ uid_count.py 编译失败(exit=$rc)——$(first_err "$PROBE/uid.log")"; fail=$((fail+1))
fi

echo "== 断言⑧ 练习 02-perf-stream perf_count.py 编译级探针(判别口径同⑥) =="
rc=0
probe_compile_module "exercises/02-perf-stream/perf_count.py" "$PROBE/perf.log" || rc=$?
if [ "$rc" -eq 0 ] && grep -q 'COMPILE OK' "$PROBE/perf.log"; then
    echo "PASS  ⑧ perf_count.py COMPILE OK——BPF() 构造真实编译,无 root、不加载"; pass=$((pass+1))
elif grep -q 'could not open bpf map' "$PROBE/perf.log" && ! grep -qE ':[0-9]+:[0-9]+: error:' "$PROBE/perf.log"; then
    echo "PASS  ⑧ perf_count.py 编译级通过(判别级)——失败点 map 创建 EPERM=加载级权限面,非编译错误(§4.2 opensnoop 同判据): $(grep -m1 'could not open bpf map' "$PROBE/perf.log")"; pass=$((pass+1))
else
    echo "FAIL  ⑧ perf_count.py 编译失败(exit=$rc)——$(first_err "$PROBE/perf.log")"; fail=$((fail+1))
fi

echo "== 断言⑨ 练习 03-mini-exec-snoop mini_exec_snoop.py 编译级探针(判别口径同⑥) =="
rc=0
probe_compile_module "exercises/03-mini-exec-snoop/mini_exec_snoop.py" "$PROBE/mini.log" || rc=$?
if [ "$rc" -eq 0 ] && grep -q 'COMPILE OK' "$PROBE/mini.log"; then
    echo "PASS  ⑨ mini_exec_snoop.py COMPILE OK——BPF() 构造真实编译,无 root、不加载"; pass=$((pass+1))
elif grep -q 'could not open bpf map' "$PROBE/mini.log" && ! grep -qE ':[0-9]+:[0-9]+: error:' "$PROBE/mini.log"; then
    echo "PASS  ⑨ mini_exec_snoop.py 编译级通过(判别级)——失败点 map 创建 EPERM=加载级权限面,非编译错误(§4.2 opensnoop 同判据): $(grep -m1 'could not open bpf map' "$PROBE/mini.log")"; pass=$((pass+1))
else
    echo "FAIL  ⑨ mini_exec_snoop.py 编译失败(exit=$rc)——$(first_err "$PROBE/mini.log")"; fail=$((fail+1))
fi

echo
echo "== 汇总: PASS=$pass FAIL=$fail =="
[ "$fail" -eq 0 ]
