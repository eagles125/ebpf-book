# 第 10 章练习 03-mini-exec-snoop——纯 Python 程序无构建产物,check 目标 = 编译级探针。
# 用法:make check   (无 root 可跑;BPF(text=…) 真实编译、不加载)
# 判别规则(README「验证状态」节与基线 01-exec-count 同文):
#   exit 0                                                 -> COMPILE OK
#   exit 1 + could not open bpf map + 无 clang error 行    -> COMPILE OK(判别级:失败点
#                                                             map 创建 EPERM = 加载级权限面,
#                                                             §4.2 opensnoop 同判据)
#   其余(clang error 行等)                                -> FAIL,归因首条 error 行
PY := python3
SCRIPT := mini_exec_snoop.py

check:
	@log=$$(mktemp); \
	$(PY) -I -c "from bcc import BPF; import importlib.util as u; s=u.spec_from_file_location('x','$(CURDIR)/$(SCRIPT)'); m=u.module_from_spec(s); s.loader.exec_module(m); BPF(text=m.bpf_text); print('COMPILE OK')" >$$log 2>&1; \
	rc=$$?; \
	if [ $$rc -eq 0 ]; then \
	    echo "COMPILE OK   编译级通过(BPF() 构造真实编译,无 root、不加载)"; rc=0; \
	elif grep -q 'could not open bpf map' $$log && ! grep -qE ':[0-9]+:[0-9]+: error:' $$log; then \
	    echo "COMPILE OK   编译级通过(判别级:失败点 map 创建 EPERM=加载级权限面,§4.2 opensnoop 同判据)"; rc=0; \
	else \
	    echo "FAIL  编译探针 exit=$$rc,首条 error:"; \
	    grep -m1 -E ':[0-9]+:[0-9]+: error:' $$log || sed -n '1,3p' $$log; rc=1; \
	fi; \
	rm -f $$log; exit $$rc

.PHONY: check
