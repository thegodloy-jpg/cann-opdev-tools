#!/bin/bash
###############################################################################
# 03-mssanitizer-check.sh — Track 3: msSanitizer 异常检测验证
# 用途: 验证 mssanitizer 的 memcheck/racecheck/initcheck/synccheck 四种模式
# 调用格式: mssanitizer [options] -- <user_program> [program_args]
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-3-mssanitizer"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 3: msSanitizer 异常检测验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 3-1: 工具版本检查 ──
echo ""
echo "【3-1】mssanitizer 版本 / 帮助"
if mssanitizer --help &>"$RESULT_DIR/help.txt" || mssanitizer --version &>>"$RESULT_DIR/help.txt"; then
    ok "mssanitizer 命令可用"
    head -5 "$RESULT_DIR/help.txt"
else
    fail "mssanitizer 命令不可用"
fi

# ── 3-2: 准备测试程序 ──
echo ""
echo "【3-2】准备测试程序"
# 使用一个简单的 Python 脚本调用 aclnn 算子作为测试目标
TEST_PROG="$RESULT_DIR/test_add.py"
cat > "$TEST_PROG" <<'PYEOF'
"""
简单的 torch_npu Add 测试程序，用于 msSanitizer 检测
"""
import torch
try:
    import torch_npu
    device = "npu:0"
except ImportError:
    device = "cpu"
    print("WARNING: torch_npu not available, running on CPU")

x = torch.randn(8, 2048, dtype=torch.float16, device=device)
y = torch.randn(8, 2048, dtype=torch.float16, device=device)
z = x + y
print(f"Result shape: {z.shape}, device: {z.device}, sum: {z.sum().item():.4f}")
print("Test program completed successfully")
PYEOF
echo "  测试程序: $TEST_PROG"

# ── 3-3: memcheck 内存检测 ──
echo ""
echo "【3-3】memcheck — 内存错误检测"
if mssanitizer -t memcheck \
    --log-file="$RESULT_DIR/memcheck.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/memcheck_stdout.log"; then
    ok "memcheck 执行完成"
    if [ -f "$RESULT_DIR/memcheck.log" ]; then
        echo "  日志内容 (前10行):"
        head -10 "$RESULT_DIR/memcheck.log" | sed 's/^/      /'
    fi
else
    fail "memcheck 执行失败"
fi

# ── 3-4: racecheck 竞争检测 ──
echo ""
echo "【3-4】racecheck — 数据竞争检测"
if mssanitizer -t racecheck \
    --log-file="$RESULT_DIR/racecheck.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/racecheck_stdout.log"; then
    ok "racecheck 执行完成"
    if [ -f "$RESULT_DIR/racecheck.log" ]; then
        echo "  日志内容 (前10行):"
        head -10 "$RESULT_DIR/racecheck.log" | sed 's/^/      /'
    fi
else
    fail "racecheck 执行失败"
fi

# ── 3-5: initcheck 未初始化检测 ──
echo ""
echo "【3-5】initcheck — 未初始化内存检测"
if mssanitizer -t initcheck \
    --log-file="$RESULT_DIR/initcheck.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/initcheck_stdout.log"; then
    ok "initcheck 执行完成"
    if [ -f "$RESULT_DIR/initcheck.log" ]; then
        echo "  日志内容 (前10行):"
        head -10 "$RESULT_DIR/initcheck.log" | sed 's/^/      /'
    fi
else
    fail "initcheck 执行失败"
fi

# ── 3-6: synccheck 同步检测 ──
echo ""
echo "【3-6】synccheck — 同步错误检测"
if mssanitizer -t synccheck \
    --log-file="$RESULT_DIR/synccheck.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/synccheck_stdout.log"; then
    ok "synccheck 执行完成"
    if [ -f "$RESULT_DIR/synccheck.log" ]; then
        echo "  日志内容 (前10行):"
        head -10 "$RESULT_DIR/synccheck.log" | sed 's/^/      /'
    fi
else
    fail "synccheck 执行失败"
fi

# ── 3-7: 内存泄漏检测 ──
echo ""
echo "【3-7】memcheck + leak-check — 内存泄漏检测"
if mssanitizer -t memcheck \
    --leak-check=yes \
    --log-file="$RESULT_DIR/leak.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/leak_stdout.log"; then
    ok "leak-check 执行完成"
else
    fail "leak-check 执行失败"
fi

# ── 3-8: 指定算子名检测 ──
echo ""
echo "【3-8】指定算子名检测 (--kernel-name)"
if mssanitizer -t memcheck \
    --kernel-name="Add" \
    --log-file="$RESULT_DIR/kernel_filter.log" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/kernel_filter_stdout.log"; then
    ok "指定算子名检测执行完成"
else
    fail "指定算子名检测执行失败 (--kernel-name 可能不支持此选项)"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 3 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 3: msSanitizer 异常检测验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
检测模式: memcheck, racecheck, initcheck, synccheck, leak-check, kernel-filter
EOF

exit $FAIL
