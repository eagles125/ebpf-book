#!/usr/bin/env bash
# 第 10 章示例环境自检(五段式)——BCC 工具集章的「编译级」自检:点 BCC 资产、认六件套、
# 量工具链与内核头、定权限档、跑编译级探针三支,末段给三档结论。
#
# 【用途与输入】
#   检查本机是否具备《第 10 章 BCC 工具集》全部示例与走读资产的前置条件。
#   输入:两个环境变量可覆盖,均可选:
#     BCC_TOOL_DIRS  六件套探测目录(空格分隔,默认 "/usr/sbin /sbin" 双目录);
#     WALK_TREE      走读树路径(默认 /work/linux/linux-6.6.163),可换树自检。
#   不接受位置参数。本脚本只探测,不构建、不加载任何 BPF 程序(唯一的临时写入是
#   ⑤ 编译级探针在系统临时目录写 C 文件并让 BCC 前端编译,探针结束立即删除;
#   编译级探针无 root 可跑、不触发加载——verifier 属加载级,不在本探针范围)。
#
# 【输出结构】
#   五个检查区 + 末尾三档结论,正文 §安装五层与排错节逐档引用:
#   ①BCC 包与绑定(dpkg -l 三包版本 + python3 绑定 import bcc 版本输出)
#   ②六件套在场探测(/usr/sbin/*-bpfcc 等路径与 --ebpf 旗标可用性,execsnoop 抽查)
#   ③工具链与内核头(clang 版本、/usr/src/linux-headers-$(uname -r)、
#     /lib/modules/$(uname -r)/build 链接)
#   ④权限档(id -u、kernel.unprivileged_bpf_disabled、/sys/kernel/tracing 权限位)
#   ⑤编译级探针三支(python3 -I + BPF(text=…),真实编译、无 root、不加载):
#     基线探针(ptrace.h + int t(void *ctx){return 0;},预期 COMPILE OK)、
#     fs.h 缺口探针(预期 FAIL,记录首条 error 行)、
#     ns_common 缺口探针(预期 FAIL,记录首条 error 行)。
#   末段 == 结论 三档:[1] 编译级 [2] 加载级 [3] 走读级。
#
# 【行形态与降级行为】
#   OK/FAIL 行形态与 ch08/ch09 自检脚本同构;两支缺口探针「按基线预期失败」用
#   预期-FAIL 前缀标注(它证明缺口成立,不计入退出码);若缺口探针意外通过则记
#   FAIL 并计入退出码(此时本机与基线口径不符,结论 [1] 不再成立)。
#   grep 为硬依赖(缺失直接报错退出);wc/readlink/stat/head 为软依赖(缺失只降级提示)。
#
# 【失败模式(退出码)】
#   1  存在 FAIL 项(BCC 资产缺失、六件套缺件、工具链/内核头缺失、基线探针失败、
#      缺口探针意外通过、走读树不可用等);
#   0  环境与本机基线口径一致(含「缺口探针按预期 FAIL」这一预期档)。

set -u

# ---- grep:本脚本与后续机检脚本的硬依赖,缺失无法继续 ----
if ! command -v grep >/dev/null 2>&1; then
    echo 'FATAL  缺少 grep:本脚本与 verify-build.sh 都以 grep 为硬依赖,请先安装后重试。'
    exit 1
fi

fail=0   # FAIL 计数(0/1 旗标,同 ch09 约定);预期-FAIL 与预期档不计入

cleanup() { [ -n "${probe_dir:-}" ] && rm -rf "$probe_dir"; }
trap cleanup EXIT
probe_dir="$(mktemp -d 2>/dev/null || true)"   # ② --ebpf 抽查与 ⑤ 编译级探针的临时目录

echo "== ① BCC 包与绑定(dpkg -l 三包版本 + python3 绑定 import bcc 版本输出) =="
for pkg in bpfcc-tools libbpfcc python3-bpfcc; do
    ver="$(dpkg -l "$pkg" 2>/dev/null | awk -v p="$pkg" '$1=="ii" && ($2==p || $2 ~ "^"p":") {print $3; exit}')"
    if [ -n "$ver" ]; then
        echo "OK    $pkg $ver(dpkg -l)——BCC 资产三件套齐"
    else
        echo "FAIL  $pkg 未安装(dpkg -l 查无)——BCC 工具集前提缺失(Ubuntu: sudo apt install bpfcc-tools python3-bpfcc)"
        fail=1
    fi
done
lua_ver="$(dpkg -l liblua-bpfcc 2>/dev/null | awk '$1=="ii" {print $3; exit}')"
if [ -n "$lua_ver" ]; then
    echo "OK    liblua-bpfcc $lua_ver 在场——Lua 绑定可实测"
else
    echo 'INFO  liblua-bpfcc(Lua 绑定)未安装——Lua 路线一律按方法论级表述(与基线一致)'
fi
bcc_ver="$(python3 -c 'import bcc; print(bcc.__version__)' 2>/dev/null)"
if [ -n "$bcc_ver" ]; then
    echo "OK    python3 绑定 import bcc 成功(bcc.__version__=$bcc_ver)——⑤ 编译级探针的运行时"
else
    echo 'FAIL  python3 绑定 import bcc 失败(或 python3 缺失)——BPF(text=…) 编译探针无法执行(apt install python3-bpfcc)'
    fail=1
fi
echo

echo "== ② 六件套在场探测(-bpfcc 后缀路径与 --ebpf 旗标;可 BCC_TOOL_DIRS=\"<目录…>\" 覆盖) =="
BCC_TOOL_DIRS="${BCC_TOOL_DIRS:-/usr/sbin /sbin}"
tools_present=1
execsnoop_path=""
for t in execsnoop opensnoop biolatency biosnoop tcpconnect tcptracer; do
    first=""; dirs_hit=""
    for d in $BCC_TOOL_DIRS; do
        if [ -x "$d/$t-bpfcc" ]; then
            [ -z "$first" ] && first="$d/$t-bpfcc"
            dirs_hit="$dirs_hit $d"
        fi
    done
    if [ "$t" = execsnoop ] && [ -n "$first" ]; then execsnoop_path="$first"; fi
    if [ -n "$first" ]; then
        dirs_hit="${dirs_hit# }"
        if command -v wc >/dev/null 2>&1; then
            echo "OK    $t-bpfcc 在场($dirs_hit,$(wc -l < "$first") 行)"
        else
            echo "OK    $t-bpfcc 在场($dirs_hit)"
        fi
    else
        echo "FAIL  $t-bpfcc 不在场(探测目录:$BCC_TOOL_DIRS)——六件套缺件,走读与编译级叙事断裂"
        tools_present=0
        fail=1
    fi
done
if [ -n "$execsnoop_path" ]; then
    if "$execsnoop_path" --ebpf >"${probe_dir:-/tmp}/ebpf-src.txt" 2>&1 && [ -s "${probe_dir:-/tmp}/ebpf-src.txt" ]; then
        echo "OK    execsnoop-bpfcc --ebpf 源抽取探针通过(输出 $(wc -l < "${probe_dir:-/tmp}/ebpf-src.txt" 2>/dev/null || echo '?') 行内嵌 C)——源抽取级口径成立"
    else
        echo 'FAIL  execsnoop-bpfcc --ebpf 源抽取失败:前端无法从 Python 脚本抽取 BPF 文本'
        sed -n '1,5p' "${probe_dir:-/tmp}/ebpf-src.txt" 2>/dev/null
        fail=1
    fi
else
    echo 'FAIL  execsnoop-bpfcc 不在场,--ebpf 源抽取探针无法执行'
    fail=1
fi
if command -v execsnoop >/dev/null 2>&1; then
    echo 'WARN  裸名 execsnoop 在 PATH(与基线「裸名不在 PATH」不符)——教学统一以 <dir>/<tool>-bpfcc 全路径调用'
else
    echo 'OK    裸名 execsnoop 不在 PATH(与基线一致:六件套以 -bpfcc 后缀落 sbin 双目录,教学统一全路径调用)'
fi
echo

echo "== ③ 工具链与内核头(BCC 编译的真实前提) =="
if command -v clang >/dev/null 2>&1; then
    echo "OK    clang 在场($(clang --version 2>/dev/null | head -n 1))——BCC 前端编译实际走 libbpfcc 内嵌 clang,系统 clang 供独立编译与教学演示"
else
    echo 'FAIL  clang 不在 PATH——工具链缺件(apt install clang)'
    fail=1
fi
hdr="/usr/src/linux-headers-$(uname -r)"
if [ -d "$hdr" ]; then
    echo "OK    内核头目录 $hdr 在场——BCC 编译 include 的真实来源"
else
    echo "FAIL  内核头目录 $hdr 不在场——BPF 编译缺头(apt install linux-headers-$(uname -r))"
    fail=1
fi
bl="/lib/modules/$(uname -r)/build"
if [ -L "$bl" ] || [ -d "$bl" ]; then
    echo "OK    $bl 在场(→ $(readlink -f "$bl" 2>/dev/null || echo '?'))——内核头链接链成立"
else
    echo "FAIL  $bl 不在场——内核头链接链断裂,模块编译前提缺失"
    fail=1
fi
echo

echo "== ④ 权限档(加载级三档结论的判据) =="
if [ "$(id -u)" -eq 0 ]; then
    echo 'OK    当前 root(uid=0)——编译级同样可跑,加载级可实测(运行级输出仍需标注验证档)'
else
    echo "OK    当前非 root(uid=$(id -u))——本章设计档:编译级三支探针与全部机检无 root 可复现"
fi
ubd="$(cat /proc/sys/kernel/unprivileged_bpf_disabled 2>/dev/null)"; ubd="${ubd:-未知}"
case "$ubd" in
    2)   echo 'OK    kernel.unprivileged_bpf_disabled=2(与基线一致:非特权加载彻底禁用,[2] 加载级全部预期档)' ;;
    0|1) echo "WARN  kernel.unprivileged_bpf_disabled=$ubd(与基线 =2 不符)——加载级预期档措辞需按本机重估" ;;
    *)   echo "WARN  kernel.unprivileged_bpf_disabled 不可读(得:$ubd)——加载级档位按 root 档保守表述" ;;
esac
tp="$(stat -c %a /sys/kernel/tracing 2>/dev/null)"; tp="${tp:-未知}"
case "$tp" in
    700) echo 'OK    /sys/kernel/tracing 权限位 700(root-only,tracefs 非 root 不可达——与基线一致)' ;;
    未知) echo 'WARN  /sys/kernel/tracing 权限位不可读(stat 失败)——tracefs 可达性按人工确认' ;;
    *)   echo "WARN  /sys/kernel/tracing 权限位 $tp(与基线 700 不符)——非 root 可达性变化,[2] 档需重估" ;;
esac
echo

echo "== ⑤ 编译级探针三支(python3 -I + BPF(text=…),真实编译、无 root、不触发加载) =="
if [ -n "$probe_dir" ] && [ -d "$probe_dir" ]; then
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
    base_ok=0
    printf '#include <uapi/linux/ptrace.h>\nint t(void *ctx){return 0;}\n' > "$probe_dir/base.c"
    if probe_compile "$probe_dir/base.c" "$probe_dir/base.log"; then
        base_ok=1
        echo 'OK    基线探针(ptrace.h + int t(void *ctx){return 0;})COMPILE OK——BCC 前端 clang 真实编译,编译级-通过档成立'
    else
        echo 'FAIL  基线探针编译失败(基线预期 COMPILE OK)——BCC 前端编译链断裂:'
        echo "       $(first_err "$probe_dir/base.log")"
        fail=1
    fi
    fsh_state=""
    printf '#include <uapi/linux/ptrace.h>\n#include <linux/fs.h>\nint t(void *ctx){return 0;}\n' > "$probe_dir/fsh.c"
    if probe_compile "$probe_dir/fsh.c" "$probe_dir/fsh.log"; then
        fsh_state="passed"
        echo 'FAIL  fs.h 缺口探针(ptrace.h + linux/fs.h)意外通过——与本机基线(内核头缺口挡住编译)不符,结论 [1] 的缺口叙事不再成立,请复核内核头版本'
        fail=1
    else
        fsh_state="expected"
        echo "预期-FAIL  fs.h 缺口探针(ptrace.h + linux/fs.h)按基线预期编译失败——首条 error: $(first_err "$probe_dir/fsh.log")"
    fi
    nsc_state=""
    printf '#include <uapi/linux/ptrace.h>\n#include <net/sock.h>\nint t(void *ctx){return 0;}\n' > "$probe_dir/nsc.c"
    if probe_compile "$probe_dir/nsc.c" "$probe_dir/nsc.log"; then
        nsc_state="passed"
        echo 'FAIL  ns_common 缺口探针(ptrace.h + net/sock.h)意外通过——与本机基线(头文件缺口,no member named ns_id)不符,结论 [1] 的缺口叙事不再成立,请复核内核头版本'
        fail=1
    else
        nsc_state="expected"
        echo "预期-FAIL  ns_common 缺口探针(ptrace.h + net/sock.h)按基线预期编译失败——首条 error: $(first_err "$probe_dir/nsc.log")"
    fi
    echo 'INFO  基线口径:自定义程序与练习的 include 集合以「ptrace.h+sched.h」为限;fs.h / net/sock.h 等更宽集合会被内核头缺口挡住(见上两支缺口探针)'
else
    echo 'FAIL  mktemp 不可用,编译级探针三支无法执行——结论 [1] 无从判定'
    base_ok=0; fsh_state=""; nsc_state=""
    fail=1
fi
echo

echo "== 结论(本章三档验证口径,正文 §安装五层与排错节逐档引用) =="

# [3] 走读级判据之一:走读树(可 WALK_TREE=<路径> 换树自检)
WALK_TREE="${WALK_TREE:-/work/linux/linux-6.6.163}"
tree_ok=0
tree_ver="未知"
if [ -f "$WALK_TREE/Makefile" ]; then
    v="$(grep -m1 '^VERSION'    "$WALK_TREE/Makefile")"
    p="$(grep -m1 '^PATCHLEVEL' "$WALK_TREE/Makefile")"
    s="$(grep -m1 '^SUBLEVEL'   "$WALK_TREE/Makefile")"
    v="${v##*=}"; v="${v// /}"; p="${p##*=}"; p="${p// /}"; s="${s##*=}"; s="${s// /}"
    if [ -n "$v" ] && [ -n "$p" ] && [ -n "$s" ]; then
        tree_ver="v$v.$p.$s"
    fi
    echo "OK    走读树 $WALK_TREE($tree_ver)在场——本章源码行号一律以 $tree_ver 落锚并在行文钉版本"
    tree_ok=1
else
    echo "FAIL  走读树不可用:$WALK_TREE(未找到 Makefile)——[3] 走读级断裂,可用 WALK_TREE=<路径> 换树自检"
    fail=1
fi

if [ "$base_ok" -eq 1 ] && [ "$fsh_state" = expected ] && [ "$nsc_state" = expected ]; then
    echo '[1] 编译级  PASS  前端 clang 可用(基线探针 OK)+ 两支缺口探针按基线预期失败——与基线一致:opensnoop 编译通过(失败点 map 创建 EPERM)而五个工具被内核头缺口挡住(逐工具判别级证据在 Task 3/4 正文引用)'
else
    echo '[1] 编译级  FAIL  编译级三支探针未全部符合基线预期(见⑤):基线探针必须 OK,缺口探针必须 FAIL'
fi
if [ "$(id -u)" -eq 0 ]; then
    echo '[2] 加载级  PASS  root 档:加载/attach/读取可实测(运行级验证不再是「预期输出示例」档)'
elif [ "$ubd" = 2 ] && [ "$tp" = 700 ]; then
    echo '[2] 加载级  预期  非 root + kernel.unprivileged_bpf_disabled=2 + /sys/kernel/tracing 0700——全部加载运行按「预期输出示例/运行级待验证」档表述;非 root 可复现的编译错误原文与 EPERM 失败点按「本机非 root 实测输出」如实标注'
else
    echo '[2] 加载级  WARN  权限档与基线不符(见④)——加载级档位措辞需按本机重估'
fi
if [ "$tree_ok" -eq 1 ] && [ "$tools_present" -eq 1 ]; then
    echo "[3] 走读级  PASS  六件套脚本(-bpfcc 后缀,sbin 双目录)与 $tree_ver 走读树在场——六件套行数与源码行号走读可本机复现"
else
    echo '[3] 走读级  FAIL  六件套或走读树缺件(见②/上文)——走读级叙事断裂'
fi
if [ "$fail" -eq 0 ]; then
    echo '结论:编译级前提与基线口径一致(缺口探针按预期失败即「缺口成立」);加载级按权限档位给预期口径;走读级资产在场。'
else
    echo '结论:存在 FAIL 项(见上),环境与本机基线口径不一致——先补齐缺失资产或复核偏差,再复检。'
fi
exit "$fail"
