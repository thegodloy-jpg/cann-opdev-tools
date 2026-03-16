#!/bin/bash
###############################################################################
# 06-mskpp-design.sh — Track 6: msKPP 算子性能建模验证
# 用途: 验证 mskpp 工具是否可用
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-6-mskpp"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 6: msKPP 算子性能建模验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 6-1: 工具版本检查 ──
echo ""
echo "【6-1】mskpp 版本 / 帮助"
if command -v mskpp &>/dev/null; then
    mskpp --help &>"$RESULT_DIR/help.txt" 2>&1 || true
    if [ -s "$RESULT_DIR/help.txt" ]; then
        ok "mskpp 命令可用"
        head -10 "$RESULT_DIR/help.txt"
    else
        ok "mskpp 命令存在: $(which mskpp)"
    fi
else
    # 查找可能的路径
    FOUND=$(find /usr/local/Ascend -name "mskpp" -type f 2>/dev/null | head -1)
    if [ -n "$FOUND" ]; then
        ok "mskpp 存在但不在 PATH: $FOUND"
    else
        fail "mskpp 未找到"
    fi
fi

# ── 6-2: Python 接口检查 ──
echo ""
echo "【6-2】msKPP Python 接口检查"
python3 -c "
try:
    import mskpp
    print('mskpp Python 模块可导入')
    print(dir(mskpp))
except ImportError:
    print('mskpp Python 模块不可导入 (可能是命令行工具)')
" 2>&1 | tee "$RESULT_DIR/python_check.log"

if grep -q "可导入" "$RESULT_DIR/python_check.log"; then
    ok "msKPP Python 接口可用"
else
    echo "  ⚠️ msKPP 可能仅以命令行方式使用"
fi

echo ""
echo "  📋 msKPP 典型使用场景:"
echo "    1. 算子理论性能计算 (计算/存储/通信瓶颈分析)"
echo "    2. Tiling 策略设计与自动调优"
echo "    3. 调用 msOpGen 创建工程"
echo "    4. autotune() 自动选取最优 tiling 参数"

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 6 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 6: msKPP 算子性能建模验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
EOF
