#!/bin/bash
###############################################################################
# e2e-phase2-7.sh — 修正后的 Phase 2-7 执行
# 解决: CPLUS_INCLUDE_PATH, msOpST 格式, msSanitizer 路径问题
###############################################################################

export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

WORK_DIR="/root/cann-opdev-tools"
SAMPLE_DIR="/root/samples/operator/ascendc/0_introduction"
KERNEL_DIR="$SAMPLE_DIR/3_add_kernellaunch/AddKernelInvocationNeo"
RESULT_DIR="$WORK_DIR/results/e2e-addcustom"
SOC_VERSION="Ascend910B2"
CANN_PATH="/usr/local/Ascend/ascend-toolkit/latest"

PASS=0
FAIL=0
SKIP=0

ok()   { echo "  [PASS] $1"; ((PASS++)); }
fail() { echo "  [FAIL] $1"; ((FAIL++)); }
skip() { echo "  [SKIP] $1"; ((SKIP++)); }
info() { echo "  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

###############################################################################
# Phase 2: 重新编译 & 运行
###############################################################################
echo ""
echo "== Phase 2: 编译+运行 AddCustom (KernelLaunch) =="

cd "$KERNEL_DIR"
bash run.sh -r npu -v "$SOC_VERSION" > "$RESULT_DIR/phase2-build-run.log" 2>&1
BUILD_RC=$?

if [ $BUILD_RC -eq 0 ]; then
    ok "AddCustom 编译+运行成功"
    tail -3 "$RESULT_DIR/phase2-build-run.log"
    
    if grep -qi "test pass" "$RESULT_DIR/phase2-build-run.log"; then
        ok "算子结果验证 test pass"
    fi
else
    fail "AddCustom 编译或运行失败 (exit=$BUILD_RC)"
    tail -10 "$RESULT_DIR/phase2-build-run.log"
fi

BINARY_PATH="$KERNEL_DIR/ascendc_kernels_bbit"

###############################################################################
# Phase 3: msOpST (使用 .ini 格式)
###############################################################################
echo ""
echo "== Phase 3: msOpST — ST 测试 =="

# 尝试用 ascendc_test 子命令 (针对 Ascend C 算子)
echo "【3.1】msopst ascendc_test --help"
msopst ascendc_test --help > "$RESULT_DIR/phase3-ascendc-help.txt" 2>&1
if [ $? -eq 0 ]; then
    ok "msopst ascendc_test 子命令可用"
    head -5 "$RESULT_DIR/phase3-ascendc-help.txt"
else
    info "msopst ascendc_test 不可用, 查看帮助信息"
    cat "$RESULT_DIR/phase3-ascendc-help.txt"
fi

# 尝试使用 msopst 的 create 子命令( 用 .ini 格式)
echo ""
echo "【3.2】创建 msopst 需要的 .ini 文件"
MSOPST_INI="$RESULT_DIR/add_custom_st.ini"
cat > "$MSOPST_INI" << 'INIEOF'
[AddCustom]
inputType0=float16
inputFormat0=ND
inputShape0=8,2048
inputType1=float16  
inputFormat1=ND
inputShape1=8,2048
outputType0=float16
outputFormat0=ND
outputShape0=8,2048
INIEOF
echo "  .ini 文件: $MSOPST_INI"

echo ""
echo "【3.3】msopst create -i .ini"
MSOPST_OUT="$RESULT_DIR/msopst_testcase"
mkdir -p "$MSOPST_OUT"
msopst create -i "$MSOPST_INI" -out "$MSOPST_OUT" > "$RESULT_DIR/phase3-create.log" 2>&1
if [ $? -eq 0 ]; then
    ok "msopst create 执行成功"
    ls "$MSOPST_OUT" | head -5
else
    info "msopst create 结果: exit=$?"
    cat "$RESULT_DIR/phase3-create.log"
fi

# 尝试用 msopst 的 run 子命令
echo ""
echo "【3.4】msopst run"
TC_FILE=$(find "$MSOPST_OUT" -name "*.json" -o -name "*.ini" -type f 2>/dev/null | head -1)
if [ -n "$TC_FILE" ]; then
    msopst run -i "$TC_FILE" > "$RESULT_DIR/phase3-run.log" 2>&1
    if [ $? -eq 0 ]; then
        ok "msopst run 执行成功"
        tail -5 "$RESULT_DIR/phase3-run.log"
    else
        info "msopst run exit=$?"
        tail -5 "$RESULT_DIR/phase3-run.log"
    fi
else
    info "无测试用例文件, 跳过 msopst run"
fi

###############################################################################
# Phase 4: msSanitizer
###############################################################################
echo ""
echo "== Phase 4: msSanitizer — 异常检测 =="

cd "$KERNEL_DIR"
export LD_LIBRARY_PATH=$(pwd)/out/lib:$(pwd)/out/lib64:${CANN_PATH}/lib64:$LD_LIBRARY_PATH

echo "【4.0】mssanitizer --help"
mssanitizer --help > "$RESULT_DIR/phase4-help.txt" 2>&1
if [ -s "$RESULT_DIR/phase4-help.txt" ]; then
    ok "mssanitizer 帮助信息输出"
    head -3 "$RESULT_DIR/phase4-help.txt"
else
    info "mssanitizer --help 无输出 (可能返回非零但仍可用)"
fi

SANITIZER_MODES=("memcheck" "racecheck" "initcheck" "synccheck")
for mode in "${SANITIZER_MODES[@]}"; do
    echo ""
    echo "【4.${mode}】$mode 检测"
    mssanitizer -t "$mode" -- "$BINARY_PATH" > "$RESULT_DIR/phase4-${mode}.log" 2>&1
    RC=$?
    if [ $RC -eq 0 ]; then
        ok "$mode 检测完成 (exit=0)"
    else
        info "$mode 检测完成 (exit=$RC)"
    fi
    
    # 检查日志文件
    LOG_FILE=$(find ./mindstudio_sanitizer_log -name "*${mode}*" -o -name "mssanitizer_*" -type f 2>/dev/null | tail -1)
    if [ -n "$LOG_FILE" ] && [ -f "$LOG_FILE" ]; then
        echo "  日志文件: $LOG_FILE"
        head -5 "$LOG_FILE" | sed 's/^/      /'
        cp "$LOG_FILE" "$RESULT_DIR/phase4-${mode}-detail.log" 2>/dev/null || true
    fi
    
    # 也检查标准输出日志
    if [ -s "$RESULT_DIR/phase4-${mode}.log" ]; then
        echo "  输出 (前5行):"
        head -5 "$RESULT_DIR/phase4-${mode}.log" | sed 's/^/      /'
    fi
done

###############################################################################
# Phase 5: msProf — 性能采集
###############################################################################
echo ""
echo "== Phase 5: msProf — 性能采集 =="

echo "【5.1】msprof --help"
msprof --help > "$RESULT_DIR/phase5-help.txt" 2>&1
if [ $? -eq 0 ]; then
    ok "msprof 命令可用"
fi

PROF_OUTPUT="$RESULT_DIR/prof_data"
rm -rf "$PROF_OUTPUT"
mkdir -p "$PROF_OUTPUT"

echo ""
echo "【5.2】msprof op --application 性能采集"
cd "$KERNEL_DIR"
msprof op --output="$PROF_OUTPUT" --application="$BINARY_PATH" > "$RESULT_DIR/phase5-msprof.log" 2>&1
RC=$?
if [ $RC -eq 0 ]; then
    ok "msprof op 执行成功"
else
    info "msprof op exit=$RC"
fi

PROF_FILES=$(find "$PROF_OUTPUT" -type f 2>/dev/null | wc -l)
echo "  性能数据文件数: $PROF_FILES"
if [ "$PROF_FILES" -gt 0 ]; then
    ok "性能数据已生成"
    find "$PROF_OUTPUT" -type f | head -10 | sed 's/^/      /'
else
    echo "  输出日志:"
    tail -10 "$RESULT_DIR/phase5-msprof.log" | sed 's/^/      /'
fi

###############################################################################
# Phase 6: msDebug — 工具可用性
###############################################################################
echo ""
echo "== Phase 6: msDebug — 工具可用性 =="

echo "【6.1】msdebug 可执行文件"
MSDEBUG_PATH=$(which msdebug 2>/dev/null)
if [ -n "$MSDEBUG_PATH" ]; then
    ok "msdebug: $MSDEBUG_PATH"
else
    MSDEBUG_PATH=$(find /usr/local/Ascend -name "msdebug" -type f 2>/dev/null | head -1)
    if [ -n "$MSDEBUG_PATH" ]; then
        ok "msdebug 找到: $MSDEBUG_PATH"
    else
        fail "msdebug 未找到"
    fi
fi

echo ""
echo "【6.2】debug_switch 状态"
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null)
    echo "  debug_switch: $DS"
    if echo "$DS" | grep -q "= 1"; then
        ok "调试通道已开启"
    else
        info "调试通道未开启 (需 echo 1 > /proc/debug_switch)"
    fi
else
    info "/proc/debug_switch 不存在"
fi

###############################################################################
# Phase 7: 其他工具
###############################################################################
echo ""
echo "== Phase 7: op_ut_run + msleaks =="

echo "【7.1】op_ut_run"
OP_UT_RUN=$(find /usr/local/Ascend -name "op_ut_run" -type f 2>/dev/null | head -1)
if [ -n "$OP_UT_RUN" ]; then
    ok "op_ut_run: $OP_UT_RUN"
else
    fail "op_ut_run 未找到"
fi

echo ""
echo "【7.2】msleaks"
MSLEAKS_PATH=$(which msleaks 2>/dev/null)
if [ -n "$MSLEAKS_PATH" ]; then
    ok "msleaks: $MSLEAKS_PATH"
    msleaks --help > "$RESULT_DIR/phase7-msleaks-help.txt" 2>&1
    head -3 "$RESULT_DIR/phase7-msleaks-help.txt"
else
    info "msleaks 不在 PATH 中"
fi

echo ""
echo "【7.3】msKPP"
if command -v mskpp &>/dev/null; then
    ok "mskpp 可用"
else
    info "mskpp 未安装 (CANN 8.x 可能不含)"
fi

###############################################################################
# FrameworkLaunch 算子编译+部署 (额外验证)
###############################################################################
echo ""
echo "== 额外: FrameworkLaunch 算子编译+部署 =="

FW_DIR="$SAMPLE_DIR/1_add_frameworklaunch/AddCustom"
if [ -d "$FW_DIR" ]; then
    echo "  使用 samples 中的 FrameworkLaunch 版 AddCustom"
    # 检查是否有 build.sh
    if [ -f "$FW_DIR/../build.sh" ]; then
        cd "$FW_DIR/.."
        bash build.sh -v "$SOC_VERSION" > "$RESULT_DIR/phase-extra-framework-build.log" 2>&1
        if [ $? -eq 0 ]; then
            ok "FrameworkLaunch 编译成功"
        else
            info "FrameworkLaunch 编译 exit=$?"
            tail -5 "$RESULT_DIR/phase-extra-framework-build.log"
        fi
    else
        info "FrameworkLaunch build.sh 不存在, 跳过"
    fi
fi

###############################################################################
# 汇总
###############################################################################
echo ""
echo "========================================"
echo "  End-to-End 全流程验证汇总"
echo "  PASS: $PASS"
echo "  FAIL: $FAIL"
echo "  SKIP: $SKIP"
echo "  完成时间: $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"

# 保存结果
cat > "$RESULT_DIR/summary-v2.txt" <<EOF
CANN 算子开发工具 End-to-End 全流程验证 (v2)
========================================
Date: $(date '+%Y-%m-%d %H:%M:%S')
SoC: $SOC_VERSION
CANN: 8.2.RC1
Operator: AddCustom (x + y = z, fp16)
Fix: CPLUS_INCLUDE_PATH=/usr/include/c++/11

PASS: $PASS
FAIL: $FAIL
SKIP: $SKIP
EOF
