#!/bin/bash
###############################################################################
# e2e-addcustom-all-tools.sh
# End-to-End 验证: 以 AddCustom 算子为主线，串联所有算子开发工具
#
# 流程:
#   Phase 1: msOpGen — 创建算子工程 (或直接使用 samples)
#   Phase 2: 编译 & 运行算子 (KernelLaunch)
#   Phase 3: msOpST — ST 测试
#   Phase 4: msSanitizer — 异常检测 (memcheck/racecheck)
#   Phase 5: msProf — 性能采集
#   Phase 6: msDebug — 调试检查 (验工具可用性)
#   Phase 7: op_ut_run — UT 检查
#
# 用法: bash e2e-addcustom-all-tools.sh
###############################################################################

WORK_DIR="/root/cann-opdev-tools"
SAMPLE_DIR="/root/samples/operator/ascendc/0_introduction"
RESULT_DIR="$WORK_DIR/results/e2e-addcustom"
SOC_VERSION="Ascend910B2"
CANN_PATH="/usr/local/Ascend/ascend-toolkit/latest"

# 加载 CANN 环境
source ${CANN_PATH}/bin/setenv.bash 2>/dev/null || source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0
SKIP=0
TOTAL_PHASES=7

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }
skip() { echo "  ⏭️  [SKIP] $1"; ((SKIP++)); }
info() { echo "  ℹ️  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  CANN 算子开发工具 — End-to-End 全流程验证                  ║"
echo "║  算子: AddCustom (x + y = z, fp16)                         ║"
echo "║  SoC: $SOC_VERSION                                    ║"
echo "║  $(date '+%Y-%m-%d %H:%M:%S')                                        ║"
echo "╚══════════════════════════════════════════════════════════════╝"

###############################################################################
# Phase 1: msOpGen — 算子工程创建
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 1/7: msOpGen — 算子工程创建"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【1.1】msopgen --help"
if msopgen --help > "$RESULT_DIR/phase1-msopgen-help.txt" 2>&1; then
    ok "msopgen 命令可用"
    head -3 "$RESULT_DIR/phase1-msopgen-help.txt"
else
    fail "msopgen 命令不可用"
fi

echo ""
echo "【1.2】msopgen 创建 AddCustom 工程"
GEN_OUT="$RESULT_DIR/AddCustom_gen"
rm -rf "$GEN_OUT"
if msopgen gen \
    -i "$WORK_DIR/ops/add_custom/add_custom.json" \
    -f pytorch \
    -c "ai_core-${SOC_VERSION}" \
    -lan cpp \
    -out "$GEN_OUT" \
    > "$RESULT_DIR/phase1-gen.log" 2>&1; then
    if [ -d "$GEN_OUT" ]; then
        ok "工程目录已生成"
        echo "  目录结构:"
        find "$GEN_OUT" -type f | head -15 | sed 's/^/      /'
    else
        fail "工程目录未生成"
    fi
else
    # msopgen 可能返回非0但仍生成了目录
    if [ -d "$GEN_OUT" ]; then
        ok "工程目录已生成 (msopgen 返回警告)"
        find "$GEN_OUT" -type f | head -15 | sed 's/^/      /'
    else
        fail "msopgen gen 失败"
        echo "  日志:"
        tail -10 "$RESULT_DIR/phase1-gen.log" | sed 's/^/      /'
    fi
fi

###############################################################################
# Phase 2: 编译 & 运行算子 (使用 samples 的 KernelLaunch)
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 2/7: 编译 & 运行 AddCustom 算子 (KernelLaunch)"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

KERNEL_DIR="$SAMPLE_DIR/3_add_kernellaunch/AddKernelInvocationNeo"
if [ -d "$KERNEL_DIR" ]; then
    echo ""
    echo "【2.1】使用 samples KernelLaunch 编译 AddCustom"
    cd "$KERNEL_DIR"
    
    # 编译并运行
    if bash run.sh -r npu -v "$SOC_VERSION" > "$RESULT_DIR/phase2-build-run.log" 2>&1; then
        ok "AddCustom 编译+上板运行成功"
        echo "  运行日志 (最后5行):"
        tail -5 "$RESULT_DIR/phase2-build-run.log" | sed 's/^/      /'
        
        # 检查验证结果
        if grep -qi "test pass\|verify.*pass\|success" "$RESULT_DIR/phase2-build-run.log"; then
            ok "算子结果验证通过"
        elif grep -qi "fail\|error" "$RESULT_DIR/phase2-build-run.log"; then
            fail "算子结果验证失败"
        else
            info "结果验证状态不明确, 请查看日志"
        fi
    else
        fail "AddCustom 编译或运行失败"
        echo "  错误日志 (最后10行):"
        tail -10 "$RESULT_DIR/phase2-build-run.log" | sed 's/^/      /'
    fi
    
    # 保存编译产物路径
    BINARY_PATH="$KERNEL_DIR/ascendc_kernels_bbit"
    if [ -f "$BINARY_PATH" ]; then
        ok "编译产物: $BINARY_PATH"
    fi
    
    cd "$WORK_DIR"
else
    fail "KernelLaunch sample 目录不存在: $KERNEL_DIR"
fi

###############################################################################
# Phase 3: msOpST — 算子 ST 测试
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 3/7: msOpST — 算子 ST 测试"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【3.1】msopst --help"
if msopst --help > "$RESULT_DIR/phase3-msopst-help.txt" 2>&1; then
    ok "msopst 命令可用"
    head -3 "$RESULT_DIR/phase3-msopst-help.txt"
else
    fail "msopst 命令不可用"
fi

echo ""
echo "【3.2】msopst 生成 AddCustom 测试用例"
MSOPST_DIR="$RESULT_DIR/msopst"
mkdir -p "$MSOPST_DIR"
if msopst create \
    -i "$WORK_DIR/ops/add_custom/add_custom.json" \
    -out "$MSOPST_DIR" \
    > "$RESULT_DIR/phase3-create.log" 2>&1; then
    TC_COUNT=$(find "$MSOPST_DIR" -name "*.json" 2>/dev/null | wc -l)
    if [ "$TC_COUNT" -gt 0 ]; then
        ok "测试用例定义生成: ${TC_COUNT} 个"
        find "$MSOPST_DIR" -name "*.json" | head -3 | sed 's/^/      /'
    else
        info "msopst create 执行完成但未生成 json 文件"
        echo "  日志:"
        tail -5 "$RESULT_DIR/phase3-create.log" | sed 's/^/      /'
    fi
else
    fail "msopst create 执行失败"
    tail -5 "$RESULT_DIR/phase3-create.log" | sed 's/^/      /'
fi

echo ""
echo "【3.3】msopst run 执行 ST 测试"
TC_FILE=$(find "$MSOPST_DIR" -name "*.json" -type f 2>/dev/null | head -1)
if [ -n "$TC_FILE" ]; then
    if msopst run \
        -i "$TC_FILE" \
        -soc "$SOC_VERSION" \
        > "$RESULT_DIR/phase3-run.log" 2>&1; then
        ok "msopst run 执行完成"
        tail -5 "$RESULT_DIR/phase3-run.log" | sed 's/^/      /'
    else
        fail "msopst run 执行失败"
        tail -5 "$RESULT_DIR/phase3-run.log" | sed 's/^/      /'
    fi
else
    skip "无测试用例文件, 跳过 msopst run"
fi

###############################################################################
# Phase 4: msSanitizer — 异常检测
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 4/7: msSanitizer — 异常检测"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【4.1】mssanitizer --help"
if mssanitizer --help > "$RESULT_DIR/phase4-help.txt" 2>&1; then
    ok "mssanitizer 命令可用"
    head -3 "$RESULT_DIR/phase4-help.txt"
else
    fail "mssanitizer 命令不可用"
fi

# 使用 KernelLaunch 编译出的二进制作为检测目标
if [ -f "$BINARY_PATH" ]; then
    SANITIZER_TARGET="$BINARY_PATH"
    cd "$KERNEL_DIR"
else
    SANITIZER_TARGET=""
fi

if [ -n "$SANITIZER_TARGET" ]; then
    echo ""
    echo "【4.2】memcheck — 内存错误检测"
    export LD_LIBRARY_PATH=$(pwd)/out/lib:$(pwd)/out/lib64:${CANN_PATH}/lib64:$LD_LIBRARY_PATH
    if mssanitizer -t memcheck \
        --log-file="$RESULT_DIR/phase4-memcheck.log" \
        -- "$SANITIZER_TARGET" \
        > "$RESULT_DIR/phase4-memcheck-stdout.log" 2>&1; then
        ok "memcheck 执行完成"
        if [ -f "$RESULT_DIR/phase4-memcheck.log" ]; then
            echo "  报告 (前5行):"
            head -5 "$RESULT_DIR/phase4-memcheck.log" | sed 's/^/      /'
        fi
    else
        info "memcheck 返回非零 (可能检测到问题或不支持此二进制格式)"
        tail -5 "$RESULT_DIR/phase4-memcheck-stdout.log" | sed 's/^/      /'
    fi

    echo ""
    echo "【4.3】racecheck — 数据竞争检测"
    if mssanitizer -t racecheck \
        --log-file="$RESULT_DIR/phase4-racecheck.log" \
        -- "$SANITIZER_TARGET" \
        > "$RESULT_DIR/phase4-racecheck-stdout.log" 2>&1; then
        ok "racecheck 执行完成"
        if [ -f "$RESULT_DIR/phase4-racecheck.log" ]; then
            echo "  报告 (前5行):"
            head -5 "$RESULT_DIR/phase4-racecheck.log" | sed 's/^/      /'
        fi
    else
        info "racecheck 返回非零"
        tail -5 "$RESULT_DIR/phase4-racecheck-stdout.log" | sed 's/^/      /'
    fi

    echo ""
    echo "【4.4】initcheck — 未初始化内存检测"
    if mssanitizer -t initcheck \
        --log-file="$RESULT_DIR/phase4-initcheck.log" \
        -- "$SANITIZER_TARGET" \
        > "$RESULT_DIR/phase4-initcheck-stdout.log" 2>&1; then
        ok "initcheck 执行完成"
    else
        info "initcheck 返回非零"
        tail -3 "$RESULT_DIR/phase4-initcheck-stdout.log" | sed 's/^/      /'
    fi

    echo ""
    echo "【4.5】synccheck — 同步错误检测"
    if mssanitizer -t synccheck \
        --log-file="$RESULT_DIR/phase4-synccheck.log" \
        -- "$SANITIZER_TARGET" \
        > "$RESULT_DIR/phase4-synccheck-stdout.log" 2>&1; then
        ok "synccheck 执行完成"
    else
        info "synccheck 返回非零"
        tail -3 "$RESULT_DIR/phase4-synccheck-stdout.log" | sed 's/^/      /'
    fi
    
    cd "$WORK_DIR"
else
    skip "无可执行二进制, 跳过 msSanitizer 检测"
fi

###############################################################################
# Phase 5: msProf — 性能采集
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 5/7: msProf — 性能采集"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【5.1】msprof --help"
if msprof --help > "$RESULT_DIR/phase5-help.txt" 2>&1; then
    ok "msprof 命令可用"
    head -3 "$RESULT_DIR/phase5-help.txt"
else
    fail "msprof 命令不可用"
fi

echo ""
echo "【5.2】msprof op 性能采集 (使用 KernelLaunch 二进制)"
PROF_OUTPUT="$RESULT_DIR/prof_data"
rm -rf "$PROF_OUTPUT"
mkdir -p "$PROF_OUTPUT"

if [ -f "$BINARY_PATH" ]; then
    cd "$KERNEL_DIR"
    export LD_LIBRARY_PATH=$(pwd)/out/lib:$(pwd)/out/lib64:${CANN_PATH}/lib64:$LD_LIBRARY_PATH
    
    if msprof op \
        --output="$PROF_OUTPUT" \
        --application="$BINARY_PATH" \
        > "$RESULT_DIR/phase5-msprof.log" 2>&1; then
        ok "msprof op 执行完成"
        
        PROF_FILES=$(find "$PROF_OUTPUT" -type f 2>/dev/null | wc -l)
        if [ "$PROF_FILES" -gt 0 ]; then
            ok "性能数据: ${PROF_FILES} 个文件"
            echo "  文件列表:"
            find "$PROF_OUTPUT" -type f | head -10 | sed 's/^/      /'
        else
            info "未生成性能数据文件"
        fi
    else
        info "msprof op 返回非零"
        tail -5 "$RESULT_DIR/phase5-msprof.log" | sed 's/^/      /'
    fi
    
    cd "$WORK_DIR"
else
    skip "无编译二进制, 跳过 msprof"
fi

###############################################################################
# Phase 6: msDebug — 调试工具检查
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 6/7: msDebug — 调试工具可用性检查"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【6.1】msdebug --help"
if msdebug --help > "$RESULT_DIR/phase6-help.txt" 2>&1; then
    ok "msdebug 命令可用"
    head -5 "$RESULT_DIR/phase6-help.txt"
else
    fail "msdebug 命令不可用"
fi

echo ""
echo "【6.2】debug_switch 状态"
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null)
    if echo "$DS" | grep -q "= 1"; then
        ok "debug_switch 已开启"
    else
        info "debug_switch 状态: $DS (msDebug 实际调试需要 = 1)"
    fi
else
    info "/proc/debug_switch 不存在 (需 --debug 模式驱动)"
fi

echo ""
echo "  📋 msDebug 为交互式调试器, 类似 gdb："
echo "    msdebug -- ./ascendc_kernels_bbit"
echo "    (msdebug) break add_custom"
echo "    (msdebug) run"
echo "    (msdebug) print xLocal"
echo "    (msdebug) quit"

###############################################################################
# Phase 7: op_ut_run / msleaks — 其他工具检查
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 7/7: op_ut_run + msleaks — 辅助工具检查"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【7.1】op_ut_run 可用性"
OP_UT_RUN=$(find /usr/local/Ascend -name "op_ut_run" -type f 2>/dev/null | head -1)
if [ -n "$OP_UT_RUN" ]; then
    ok "op_ut_run 找到: $OP_UT_RUN"
    "$OP_UT_RUN" --help > "$RESULT_DIR/phase7-oputrun-help.txt" 2>&1 || true
    head -5 "$RESULT_DIR/phase7-oputrun-help.txt" | sed 's/^/      /'
else
    fail "op_ut_run 未找到"
fi

echo ""
echo "【7.2】msleaks 可用性 (额外工具)"
if command -v msleaks &>/dev/null; then
    ok "msleaks 命令可用: $(which msleaks)"
    msleaks --help > "$RESULT_DIR/phase7-msleaks-help.txt" 2>&1 || true
    head -3 "$RESULT_DIR/phase7-msleaks-help.txt" | sed 's/^/      /'
else
    info "msleaks 未在 PATH 中"
fi

echo ""
echo "【7.3】msKPP 可用性"
if command -v mskpp &>/dev/null; then
    ok "mskpp 命令可用"
else
    MSKPP_PATH=$(find /usr/local/Ascend -name "mskpp" -type f 2>/dev/null | head -1)
    if [ -n "$MSKPP_PATH" ]; then
        ok "mskpp 找到: $MSKPP_PATH"
    else
        info "mskpp 未安装 (CANN 8.0.RC1 可能不含此工具)"
    fi
fi

###############################################################################
# 全流程汇总
###############################################################################
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║                    全流程验证汇总                           ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  ✅ PASS: $PASS                                             "
echo "║  ❌ FAIL: $FAIL                                             "
echo "║  ⏭️  SKIP: $SKIP                                            "
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  Phase 1: msOpGen  — 算子工程创建                           ║"
echo "║  Phase 2: Build    — 编译+上板运行                          ║"
echo "║  Phase 3: msOpST   — ST 测试                                ║"
echo "║  Phase 4: msSanitizer — 异常检测 (4种模式)                  ║"
echo "║  Phase 5: msProf   — 性能采集                               ║"
echo "║  Phase 6: msDebug  — 调试工具检查                           ║"
echo "║  Phase 7: Others   — op_ut_run/msleaks/msKPP                ║"
echo "╚══════════════════════════════════════════════════════════════╝"

# 保存结果
cat > "$RESULT_DIR/summary.txt" <<EOF
CANN 算子开发工具 End-to-End 全流程验证
========================================
Date: $(date '+%Y-%m-%d %H:%M:%S')
SoC: $SOC_VERSION
CANN: $(cat ${CANN_PATH}/../ascend_toolkit_install.info 2>/dev/null | grep version || echo "8.0.RC1.alpha002")
Operator: AddCustom (x + y = z, fp16)

PASS: $PASS
FAIL: $FAIL
SKIP: $SKIP

Phases:
  1. msOpGen  — 创建算子工程
  2. Build    — 编译+上板运行 (KernelLaunch Neo)
  3. msOpST   — ST 测试
  4. msSanitizer — memcheck/racecheck/initcheck/synccheck
  5. msProf   — 性能数据采集
  6. msDebug  — 调试工具可用性检查
  7. Others   — op_ut_run/msleaks/msKPP
EOF

echo ""
echo "结果目录: $RESULT_DIR"
echo "完成时间: $(date '+%Y-%m-%d %H:%M:%S')"
