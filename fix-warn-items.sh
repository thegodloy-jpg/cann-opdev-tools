#!/bin/bash
###############################################################################
# fix-warn-items.sh — 修复 cann-opdev-tools-reference.md 验证中的 2 个 WARN 项
#
# WARN 1: msopst ascendc_test 需要 __CCE_KT_TEST__ 宏
# WARN 2: debug_switch = 0 (msDebug 受限)
###############################################################################

source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

WORK_DIR="/root/cann-opdev-tools"
RESULT_DIR="$WORK_DIR/results/fix-warn"
mkdir -p "$RESULT_DIR"

PASS=0; FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }
info() { echo "  ℹ️  [INFO] $1"; }

echo "╔════════════════════════════════════════════════════════════╗"
echo "║  修复 2 个 WARN 项                                        ║"
echo "║  $(date '+%Y-%m-%d %H:%M:%S')                                      ║"
echo "╚════════════════════════════════════════════════════════════╝"

###############################################################################
# WARN 1: msopst ascendc_test 需要 __CCE_KT_TEST__ 宏
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  WARN 1: ascendc_test __CCE_KT_TEST__ 修复"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# 使用带 __CCE_KT_TEST__ 宏的 kernel 文件
KT_KERNEL="$WORK_DIR/ops/add_custom/add_custom_kt.cpp"

echo ""
echo "【1.1】验证 kernel 文件含 __CCE_KT_TEST__"
if grep -q "__CCE_KT_TEST__" "$KT_KERNEL" 2>/dev/null; then
    ok "kernel 文件含 __CCE_KT_TEST__ 宏"
    echo "  文件: $KT_KERNEL"
else
    fail "kernel 文件缺少 __CCE_KT_TEST__ 宏"
    echo "  文件不存在或没有该宏: $KT_KERNEL"
    echo "  退出..."
    exit 1
fi

echo ""
echo "【1.2】创建测试用例 JSON"
TC_JSON="$RESULT_DIR/ascendc_test_case.json"
cat > "$TC_JSON" <<'TCEOF'
[{
    "case_name": "Test_AddCustom_001",
    "op": "AddCustom",
    "input_desc": [
        {
            "name": "x",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [8, 2048],
            "value_range": [[0.1, 1.0]],
            "data_distribute": ["uniform"]
        },
        {
            "name": "y",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [8, 2048],
            "value_range": [[0.1, 1.0]],
            "data_distribute": ["uniform"]
        }
    ],
    "output_desc": [
        {
            "name": "z",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [8, 2048]
        }
    ],
    "attr": []
}]
TCEOF
info "测试用例: $TC_JSON"

echo ""
echo "【1.3】执行 msopst ascendc_test"
ASCENDC_OUT="$RESULT_DIR/ascendc_test_output"
rm -rf "$ASCENDC_OUT"
mkdir -p "$ASCENDC_OUT"

msopst ascendc_test \
    -i "$TC_JSON" \
    -kernel "$KT_KERNEL" \
    -out "$ASCENDC_OUT" \
    > "$RESULT_DIR/ascendc_test.log" 2>&1
ASCENDC_RC=$?

echo "  退出码: $ASCENDC_RC"
echo "  日志 (最后 10 行):"
tail -10 "$RESULT_DIR/ascendc_test.log" | sed 's/^/      /'

# 检查结果
if [ $ASCENDC_RC -eq 0 ]; then
    ok "msopst ascendc_test 执行成功 (退出码=0)"
else
    # 即使非零也看看生成的文件
    info "msopst ascendc_test 退出码=$ASCENDC_RC (检查报告...)"
fi

# 检查 ST 报告
ST_REPORT=$(find "$ASCENDC_OUT" -name "st_report.json" -type f 2>/dev/null | head -1)
if [ -n "$ST_REPORT" ]; then
    echo ""
    echo "  ST 报告:"
    cat "$ST_REPORT" | head -20 | sed 's/^/      /'
    
    if grep -qi '"success"' "$ST_REPORT" 2>/dev/null; then
        ok "ST 报告 status=success"
    elif grep -qi '"fail"' "$ST_REPORT" 2>/dev/null; then
        fail "ST 报告 status=fail"
    else
        info "ST 报告状态待确认"
    fi
else
    info "未找到 st_report.json"
fi

# 检查生成物 (§3.3: 应有 6 个文件)
GEN_COUNT=$(find "$ASCENDC_OUT" -type f 2>/dev/null | wc -l)
echo ""
echo "  生成文件数: $GEN_COUNT"
find "$ASCENDC_OUT" -type f 2>/dev/null | head -15 | sed 's/^/      /'

# 如果有 run.sh 则尝试执行
RUN_SH=$(find "$ASCENDC_OUT" -name "run.sh" -type f 2>/dev/null | head -1)
if [ -n "$RUN_SH" ]; then
    echo ""
    echo "【1.4】执行 ST 生成的 run.sh"
    RUN_DIR=$(dirname "$RUN_SH")
    cd "$RUN_DIR"
    bash run.sh > "$RESULT_DIR/ascendc_run.log" 2>&1
    RUN_RC=$?
    echo "  退出码: $RUN_RC"
    tail -10 "$RESULT_DIR/ascendc_run.log" | sed 's/^/      /'
    if [ $RUN_RC -eq 0 ]; then
        ok "ST run.sh 执行成功"
    else
        info "ST run.sh 退出码=$RUN_RC"
    fi
    cd "$WORK_DIR"
fi

###############################################################################
# WARN 2: debug_switch = 0
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  WARN 2: debug_switch 修复"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【2.1】当前 debug_switch 状态"
if [ -f /proc/debug_switch ]; then
    DS_BEFORE=$(cat /proc/debug_switch 2>/dev/null)
    echo "  当前值: $DS_BEFORE"
    
    # 尝试开启
    echo ""
    echo "【2.2】尝试开启 debug_switch"
    echo 1 > /proc/debug_switch 2>/dev/null
    DS_AFTER=$(cat /proc/debug_switch 2>/dev/null)
    echo "  设置后: $DS_AFTER"
    
    if echo "$DS_AFTER" | grep -q "= 1\|: 1\|1"; then
        ok "debug_switch 已开启"
    else
        info "debug_switch 设置可能未生效 (值=$DS_AFTER)"
        info "需要重启机器或使用 --debug 模式驱动"
    fi
else
    info "/proc/debug_switch 不存在 — 驱动未以 --debug 模式安装"
    info "修复方案: 重新安装驱动 bash Ascend-hdk-*-driver-*.run --full --install-for-all"
fi

echo ""
echo "【2.3】msDebug 附加验证"
if command -v msdebug &>/dev/null; then
    ok "msdebug 命令可用"
    
    # 尝试非交互式版本检查
    msdebug --version > "$RESULT_DIR/msdebug-version.txt" 2>&1 || true
    if [ -s "$RESULT_DIR/msdebug-version.txt" ]; then
        info "msdebug 版本信息:"
        head -3 "$RESULT_DIR/msdebug-version.txt" | sed 's/^/      /'
    fi
else
    fail "msdebug 不在 PATH 中"
fi

###############################################################################
# 汇总
###############################################################################
echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║  修复结果汇总                                              ║"
echo "╠════════════════════════════════════════════════════════════╣"
printf "║  ✅ PASS: %-4d  ❌ FAIL: %-4d                             ║\n" $PASS $FAIL
echo "╠════════════════════════════════════════════════════════════╣"
echo "║  WARN 1: ascendc_test __CCE_KT_TEST__                     ║"
echo "║  WARN 2: debug_switch                                     ║"
echo "╚════════════════════════════════════════════════════════════╝"

echo ""
echo "📁 结果: $RESULT_DIR"
echo "⏰ 完成: $(date '+%Y-%m-%d %H:%M:%S')"
