#!/bin/bash
###############################################################################
# 02-msopst-test.sh — Track 2: msOpST 算子 ST 测试验证
# 用途: 验证 msopst 能否生成测试用例定义并在真实硬件上执行 ST 测试
# 依赖: Track 1 的算子工程已编译部署
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
OPS_DIR="$WORK_DIR/ops/add_custom"
RESULT_DIR="$WORK_DIR/results/track-2-msopst"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 2: msOpST 算子 ST 测试验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 2-1: 工具版本检查 ──
echo ""
echo "【2-1】msopst 版本检查"
if msopst --help &>"$RESULT_DIR/help.txt"; then
    ok "msopst --help 执行成功"
    head -5 "$RESULT_DIR/help.txt"
else
    fail "msopst --help 执行失败"
fi

# ── 2-2: 生成测试用例定义 ──
echo ""
echo "【2-2】生成测试用例定义"
TESTCASE_DIR="$RESULT_DIR/testcase"
mkdir -p "$TESTCASE_DIR"

if msopst create \
    -i "$OPS_DIR/add_custom.json" \
    -out "$TESTCASE_DIR" \
    2>&1 | tee "$RESULT_DIR/create.log"; then
    
    TC_FILES=$(find "$TESTCASE_DIR" -name "*.json" 2>/dev/null | wc -l)
    if [ "$TC_FILES" -gt 0 ]; then
        ok "测试用例定义生成: ${TC_FILES} 个文件"
        find "$TESTCASE_DIR" -name "*.json" | head -5 | sed 's/^/      /'
    else
        fail "未生成测试用例定义文件"
    fi
else
    fail "msopst create 执行失败"
fi

# ── 2-3: 执行测试用例 ──
echo ""
echo "【2-3】执行 ST 测试用例"
TC_FILE=$(find "$TESTCASE_DIR" -name "*.json" -type f 2>/dev/null | head -1)
if [ -n "$TC_FILE" ]; then
    if msopst run \
        -i "$TC_FILE" \
        2>&1 | tee "$RESULT_DIR/run.log"; then
        ok "msopst run 执行完成"
        # 检查是否有 PASS/FAIL 结果
        if grep -qi "pass" "$RESULT_DIR/run.log"; then
            ok "测试结果包含 PASS"
        elif grep -qi "fail" "$RESULT_DIR/run.log"; then
            fail "测试结果包含 FAIL"
        else
            echo "  ⚠️ 测试结果未明确标识 PASS/FAIL"
        fi
    else
        fail "msopst run 执行失败"
    fi
else
    echo "  ⚠️ 无测试用例文件, 跳过执行"
fi

# ── 2-4: 自定义 shape 测试 ──
echo ""
echo "【2-4】自定义 shape 测试"
# 创建一个自定义测试定义
CUSTOM_TC="$TESTCASE_DIR/custom_test.json"
cat > "$CUSTOM_TC" <<'TCEOF'
{
    "op": "AddCustom",
    "input_desc": [
        {"name": "x", "shape": [8, 2048], "format": "ND", "type": "fp16"},
        {"name": "y", "shape": [8, 2048], "format": "ND", "type": "fp16"}
    ],
    "output_desc": [
        {"name": "z", "shape": [8, 2048], "format": "ND", "type": "fp16"}
    ]
}
TCEOF

echo "  自定义测试用例: shape=[8, 2048], dtype=fp16"
if msopst run -i "$CUSTOM_TC" 2>&1 | tee "$RESULT_DIR/custom_run.log"; then
    ok "自定义 shape 测试执行完成"
else
    fail "自定义 shape 测试执行失败 (算子可能未部署)"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 2 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 2: msOpST 算子 ST 测试验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
EOF

exit $FAIL
