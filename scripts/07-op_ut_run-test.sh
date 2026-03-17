#!/bin/bash
###############################################################################
# 07-op_ut_run-test.sh — Track 7: op_ut_run UT 测试验证
# 用途: 验证 op_ut_run 工具是否可用
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-7-op_ut_run"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 7: op_ut_run UT 测试验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 7-1: 工具版本检查 ──
echo ""
echo "【7-1】op_ut_run 版本 / 帮助"
if command -v op_ut_run &>/dev/null; then
    op_ut_run --help &>"$RESULT_DIR/help.txt" 2>&1 || true
    if [ -s "$RESULT_DIR/help.txt" ]; then
        ok "op_ut_run 命令可用"
        head -10 "$RESULT_DIR/help.txt"
    else
        ok "op_ut_run 命令存在: $(which op_ut_run)"
    fi
else
    # 查找可能的路径
    FOUND=$(find /usr/local/Ascend -name "op_ut_run" -type f 2>/dev/null | head -1)
    if [ -n "$FOUND" ]; then
        ok "op_ut_run 存在但不在 PATH: $FOUND"
    else
        fail "op_ut_run 未找到"
    fi
fi

# ── 7-2: 检查并修复 UT 框架依赖 ──
echo ""
echo "【7-2】UT 框架依赖检查 & 修复"

# 检查 pytest
if python3 -c "import pytest" 2>/dev/null; then
    ok "pytest 已安装"
else
    echo "  ⚠️ pytest 未安装，尝试安装..."
    pip3 install pytest -q && ok "pytest 安装成功" || fail "pytest 安装失败"
fi

# 检查 numpy
if python3 -c "import numpy" 2>/dev/null; then
    ok "numpy 已安装"
else
    echo "  ⚠️ numpy 未安装，尝试安装..."
    pip3 install numpy -q && ok "numpy 安装成功" || fail "numpy 安装失败"
fi

# 检查 absl-py (op_ut_run 必需)
echo ""
echo "【7-3】absl-py 依赖检查 & 修复 (op_ut_run 必需)"
if python3 -c "import absl" 2>/dev/null; then
    ok "absl-py 已安装: $(python3 -c 'import absl; print(absl.__version__)' 2>/dev/null || echo 'version unknown')"
else
    echo "  ⚠️ absl-py 未安装 (将导致 ModuleNotFoundError: No module named 'absl')"
    echo "  → 执行: pip3 install absl-py ..."
    if pip3 install absl-py -q 2>&1 | tee "$RESULT_DIR/absl_install.log"; then
        if python3 -c "import absl" 2>/dev/null; then
            ok "absl-py 安装成功: $(python3 -c 'import absl; print(absl.__version__)' 2>/dev/null)"
        else
            fail "absl-py 安装后仍无法 import"
        fi
    else
        fail "absl-py 安装失败，详见 $RESULT_DIR/absl_install.log"
    fi
fi

# ── 7-4: 安装依赖后实际运行 op_ut_run --help ──
echo ""
echo "【7-4】op_ut_run 实际运行验证 (安装依赖后)"
OP_UT_BIN=""
if command -v op_ut_run &>/dev/null; then
    OP_UT_BIN=$(which op_ut_run)
else
    OP_UT_BIN=$(find /usr/local/Ascend -name "op_ut_run" -type f 2>/dev/null | head -1)
fi

if [ -n "$OP_UT_BIN" ]; then
    "$OP_UT_BIN" --help > "$RESULT_DIR/op_ut_run_help.txt" 2>&1
    RC=$?
    if grep -qiE "usage|help|option" "$RESULT_DIR/op_ut_run_help.txt" 2>/dev/null; then
        ok "op_ut_run --help 输出正常，工具完全可用"
        head -5 "$RESULT_DIR/op_ut_run_help.txt" | sed 's/^/    /'
    elif [ $RC -eq 0 ]; then
        ok "op_ut_run --help 执行成功 (exit=0)"
    else
        # 检查是否还有缺失模块
        if grep -q "ModuleNotFoundError" "$RESULT_DIR/op_ut_run_help.txt"; then
            MISSING=$(grep "ModuleNotFoundError" "$RESULT_DIR/op_ut_run_help.txt" | head -1)
            fail "仍有依赖缺失: $MISSING"
            cat "$RESULT_DIR/op_ut_run_help.txt" | sed 's/^/    /'
        else
            fail "op_ut_run --help 异常退出 (exit=$RC)"
            cat "$RESULT_DIR/op_ut_run_help.txt" | sed 's/^/    /'
        fi
    fi
else
    fail "op_ut_run 二进制未找到，跳过运行验证"
fi

echo ""
echo "  📋 op_ut_run 典型使用:"
echo "    1. 配置 UT 测试用例 (JSON/Python)"
echo "    2. 执行: op_ut_run -i test_case.json"
echo "    3. 检查测试结果报告"

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 7 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 7: op_ut_run UT 测试验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
EOF

exit $FAIL
