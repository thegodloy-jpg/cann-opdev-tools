#!/bin/bash
###############################################################################
# 05-msprof-perf.sh — Track 5: msProf 算子性能采集验证
# 用途: 验证 msprof 能否采集算子性能数据
# 命令格式: msprof op --output=<dir> -- <user_program>
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-5-msprof"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 5: msProf 算子性能采集验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 5-1: 工具版本检查 ──
echo ""
echo "【5-1】msprof 版本 / 帮助"
if msprof --help &>"$RESULT_DIR/help.txt" 2>&1; then
    ok "msprof --help 执行成功"
    head -5 "$RESULT_DIR/help.txt"
else
    fail "msprof --help 执行失败"
fi

# ── 5-2: 准备测试程序 ──
echo ""
echo "【5-2】准备性能测试程序"
TEST_PROG="$RESULT_DIR/test_matmul.py"
cat > "$TEST_PROG" <<'PYEOF'
"""
矩阵乘法性能测试程序, 用于 msProf 采集
"""
import torch
import time

try:
    import torch_npu
    device = "npu:0"
except ImportError:
    device = "cpu"
    print("WARNING: torch_npu not available, running on CPU")

# 预热
print(f"Device: {device}")
a = torch.randn(1024, 1024, dtype=torch.float16, device=device)
b = torch.randn(1024, 1024, dtype=torch.float16, device=device)
c = torch.matmul(a, b)

# 多次执行
start = time.time()
for i in range(10):
    c = torch.matmul(a, b)

if device != "cpu":
    torch.npu.synchronize()

elapsed = time.time() - start
print(f"MatMul 1024x1024 x10: {elapsed*1000:.2f} ms")
print(f"Result shape: {c.shape}, sum: {c.sum().item():.4f}")
print("Performance test completed")
PYEOF
echo "  测试程序: $TEST_PROG"

# ── 5-3: msprof op 性能采集 ──
echo ""
echo "【5-3】msprof op 性能数据采集"
PROF_OUTPUT="$RESULT_DIR/prof_data"
rm -rf "$PROF_OUTPUT"
mkdir -p "$PROF_OUTPUT"

if msprof op \
    --output="$PROF_OUTPUT" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/msprof_stdout.log"; then
    ok "msprof op 执行完成"
    
    # 检查输出文件
    PROF_FILES=$(find "$PROF_OUTPUT" -type f 2>/dev/null | wc -l)
    if [ "$PROF_FILES" -gt 0 ]; then
        ok "性能数据文件: ${PROF_FILES} 个"
        echo "  文件列表:"
        find "$PROF_OUTPUT" -type f | head -20 | sed 's/^/      /'
    else
        echo "  ⚠️ 未生成性能数据文件"
    fi
else
    fail "msprof op 执行失败"
fi

# ── 5-4: 检查性能数据格式 ──
echo ""
echo "【5-4】性能数据格式检查"
# 查找 timeline 或 summary 文件
TIMELINE=$(find "$PROF_OUTPUT" -name "*timeline*" -o -name "*summary*" -o -name "*.json" -o -name "*.csv" 2>/dev/null | head -5)
if [ -n "$TIMELINE" ]; then
    ok "找到性能数据文件"
    echo "$TIMELINE" | sed 's/^/      /'
    # 显示第一个文件的前几行
    FIRST_FILE=$(echo "$TIMELINE" | head -1)
    echo "  内容预览 ($FIRST_FILE):"
    head -5 "$FIRST_FILE" 2>/dev/null | sed 's/^/      /' || echo "      (二进制文件)"
else
    echo "  ⚠️ 未找到 timeline/summary 文件"
fi

# ── 5-5: msprof 其他子命令检查 ──
echo ""
echo "【5-5】msprof 子命令检查"
for subcmd in op; do
    if msprof "$subcmd" --help &>/dev/null 2>&1; then
        ok "msprof $subcmd 子命令可用"
    else
        fail "msprof $subcmd 子命令不可用"
    fi
done

echo ""
echo "  📋 可视化说明:"
echo "    性能数据可通过 MindStudio Insight 工具查看:"
echo "    - Roofline 分析图"
echo "    - 通算流水图 (Pipeline)"
echo "    - 指令流水图"
echo "    - Cache 热力图"
echo "    - Memory/MemoryL0/MemoryUB 带宽"

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 5 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 5: msProf 算子性能采集验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
Prof Data: $PROF_OUTPUT
EOF

exit $FAIL
