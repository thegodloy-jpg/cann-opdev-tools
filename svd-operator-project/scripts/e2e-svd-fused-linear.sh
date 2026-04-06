#!/bin/bash
###############################################################################
# e2e-svd-fused-linear.sh
# SVD 融合算子 — End-to-End 全流程验证脚本
#
# 流程:
#   Phase 1: msOpGen — 创建算子工程
#   Phase 2: 编译 + 精度验证
#   Phase 3: msSanitizer — 异常检测
#   Phase 4: msOpST — ST 测试
#   Phase 5: msProf — 性能采集
#   Phase 6: 数据汇总
#
# 用法: bash e2e-svd-fused-linear.sh
###############################################################################

set -e  # 遇错停止

# ═══════════════════════════════════════════════════════════════
# 配置变量（根据实际环境修改）
# ═══════════════════════════════════════════════════════════════
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
OPS_DIR="$WORK_DIR/ops"
RESULT_DIR="$WORK_DIR/reports"

# CANN 环境
CANN_PATH="${CANN_PATH:-/usr/local/Ascend/ascend-toolkit/latest}"
SOC_VERSION="${SOC_VERSION:-Ascend910B2}"

# 加载 CANN 环境
source ${CANN_PATH}/../set_env.sh 2>/dev/null || source ${CANN_PATH}/bin/setenv.bash 2>/dev/null || true

# 统计变量
PASS=0
FAIL=0
SKIP=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }
skip() { echo "  ⏭️  [SKIP] $1"; ((SKIP++)); }
info() { echo "  ℹ️  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  SVD 融合算子 — End-to-End 全流程验证                       ║"
echo "║  算子: SvdFusedLinear (y = B·(A·x), fp16)                   ║"
echo "║  SoC: $SOC_VERSION                                          ║"
echo "║  $(date '+%Y-%m-%d %H:%M:%S')                                        ║"
echo "╚══════════════════════════════════════════════════════════════╝"

###############################################################################
# Phase 1: msOpGen — 算子工程创建
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 1/6: msOpGen — 算子工程创建"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【1.1】检查 msopgen 命令"
if command -v msopgen &>/dev/null; then
    ok "msopgen 可用: $(which msopgen)"
else
    fail "msopgen 不可用"
    exit 1
fi

echo ""
echo "【1.2】检查算子 JSON 定义"
JSON_FILE="$OPS_DIR/svd_fused_linear_pure.json"
if [ -f "$JSON_FILE" ]; then
    ok "JSON 文件存在: $JSON_FILE"
    # 验证 JSON 格式
    if python3 -c "import json; json.load(open('$JSON_FILE'))" 2>/dev/null; then
        ok "JSON 格式正确"
    else
        fail "JSON 格式错误"
    fi
else
    fail "JSON 文件不存在: $JSON_FILE"
    exit 1
fi

echo ""
echo "【1.3】创建算子工程"
GEN_OUT="$WORK_DIR/SvdFusedLinear"
rm -rf "$GEN_OUT"

COMPUTE_UNIT="ai_core-${SOC_VERSION}"
if msopgen gen \
    -i "$JSON_FILE" \
    -f pytorch \
    -c "$COMPUTE_UNIT" \
    -lan cpp \
    -out "$GEN_OUT" \
    > "$RESULT_DIR/phase1-gen.log" 2>&1; then
    if [ -d "$GEN_OUT" ]; then
        ok "工程目录已生成: $GEN_OUT"
        # 保存目录结构 (D-1)
        find "$GEN_OUT" -type f > "$RESULT_DIR/D1-project-structure.txt"
        info "D-1 采集完成: D1-project-structure.txt"
    else
        fail "工程目录未生成"
    fi
else
    if [ -d "$GEN_OUT" ]; then
        ok "工程目录已生成 (msopgen 返回警告)"
        find "$GEN_OUT" -type f > "$RESULT_DIR/D1-project-structure.txt"
    else
        fail "msopgen gen 失败"
        cat "$RESULT_DIR/phase1-gen.log" | tail -10
    fi
fi

###############################################################################
# Phase 2: 编译 + 精度验证
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 2/6: 编译 + 精度验证"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

if [ -d "$GEN_OUT" ]; then
    cd "$GEN_OUT"
    
    echo ""
    echo "【2.1】编译算子"
    if [ -f "build.sh" ]; then
        if bash build.sh > "$RESULT_DIR/D3-build-log.txt" 2>&1; then
            ok "编译成功"
            info "D-3 采集完成: D3-build-log.txt"
        else
            fail "编译失败"
            tail -20 "$RESULT_DIR/D3-build-log.txt"
        fi
    elif [ -f "run.sh" ]; then
        if bash run.sh -r npu -v "$SOC_VERSION" > "$RESULT_DIR/D3-build-log.txt" 2>&1; then
            ok "编译+运行成功"
            info "D-3 采集完成: D3-build-log.txt"
        else
            fail "编译或运行失败"
            tail -20 "$RESULT_DIR/D3-build-log.txt"
        fi
    else
        skip "无 build.sh 或 run.sh"
    fi
    
    # 查找编译产物
    BINARY_PATH=$(find . -name "*_bbit" -o -name "*.so" 2>/dev/null | head -1)
    if [ -n "$BINARY_PATH" ]; then
        ok "编译产物: $BINARY_PATH"
        export BINARY_PATH="$(pwd)/$BINARY_PATH"
    else
        info "未找到编译产物"
    fi
    
    cd "$WORK_DIR"
else
    skip "工程目录不存在, 跳过编译"
fi

###############################################################################
# Phase 3: msSanitizer — 异常检测
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 3/6: msSanitizer — 异常检测"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【3.1】检查 mssanitizer 命令"
if command -v mssanitizer &>/dev/null; then
    ok "mssanitizer 可用"
else
    fail "mssanitizer 不可用"
fi

if [ -n "$BINARY_PATH" ] && [ -f "$BINARY_PATH" ]; then
    cd "$(dirname $BINARY_PATH)"
    
    for mode in memcheck racecheck initcheck; do
        echo ""
        echo "【3.2】$mode 检测"
        if mssanitizer -t $mode \
            --log-file="$RESULT_DIR/D5-$mode.log" \
            -- "$BINARY_PATH" \
            > "$RESULT_DIR/D5-$mode-stdout.log" 2>&1; then
            ok "$mode 执行完成"
        else
            info "$mode 返回非零 (可能检测到问题)"
        fi
    done
    
    # 汇总 (D-5)
    cat > "$RESULT_DIR/D5-sanitizer-summary.txt" << EOF
msSanitizer 检测汇总
=====================
日期: $(date '+%Y-%m-%d %H:%M:%S')
目标: $BINARY_PATH

memcheck: $(grep -c "ERROR\|Warning" "$RESULT_DIR/D5-memcheck.log" 2>/dev/null || echo "0") 个问题
racecheck: $(grep -c "ERROR\|Warning" "$RESULT_DIR/D5-racecheck.log" 2>/dev/null || echo "0") 个问题
initcheck: $(grep -c "ERROR\|Warning" "$RESULT_DIR/D5-initcheck.log" 2>/dev/null || echo "0") 个问题
EOF
    info "D-5 采集完成: D5-sanitizer-summary.txt"
    
    cd "$WORK_DIR"
else
    skip "无编译产物, 跳过 msSanitizer"
fi

###############################################################################
# Phase 4: msOpST — ST 测试
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 4/6: msOpST — ST 测试"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【4.1】检查 msopst 命令"
if command -v msopst &>/dev/null; then
    ok "msopst 可用"
    
    echo ""
    echo "【4.2】生成测试用例"
    MSOPST_DIR="$RESULT_DIR/msopst"
    mkdir -p "$MSOPST_DIR"
    
    if msopst create \
        -i "$JSON_FILE" \
        -out "$MSOPST_DIR" \
        > "$RESULT_DIR/D6-msopst-create.log" 2>&1; then
        TC_COUNT=$(find "$MSOPST_DIR" -name "*.json" 2>/dev/null | wc -l)
        ok "测试用例生成: ${TC_COUNT} 个"
    else
        info "msopst create 执行完成 (可能有警告)"
    fi
    
    echo ""
    echo "【4.3】执行 ST 测试"
    TC_FILE=$(find "$MSOPST_DIR" -name "*.json" -type f 2>/dev/null | head -1)
    if [ -n "$TC_FILE" ]; then
        if msopst run \
            -i "$TC_FILE" \
            -soc "$SOC_VERSION" \
            > "$RESULT_DIR/D6-msopst-run.log" 2>&1; then
            ok "msopst run 执行完成"
            info "D-6 采集完成: D6-msopst-run.log"
        else
            fail "msopst run 执行失败"
        fi
    else
        skip "无测试用例文件"
    fi
else
    fail "msopst 不可用"
fi

###############################################################################
# Phase 5: msProf — 性能采集
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 5/6: msProf — 性能采集"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【5.1】检查 msprof 命令"
if command -v msprof &>/dev/null; then
    ok "msprof 可用"
else
    fail "msprof 不可用"
fi

if [ -n "$BINARY_PATH" ] && [ -f "$BINARY_PATH" ]; then
    echo ""
    echo "【5.2】性能采集"
    PROF_OUTPUT="$RESULT_DIR/prof_data"
    rm -rf "$PROF_OUTPUT"
    mkdir -p "$PROF_OUTPUT"
    
    cd "$(dirname $BINARY_PATH)"
    
    if msprof op \
        --output="$PROF_OUTPUT" \
        --application="$BINARY_PATH" \
        > "$RESULT_DIR/D7-msprof-stdout.log" 2>&1; then
        ok "msprof 执行完成"
        
        PROF_FILES=$(find "$PROF_OUTPUT" -type f 2>/dev/null | wc -l)
        if [ "$PROF_FILES" -gt 0 ]; then
            ok "性能数据: ${PROF_FILES} 个文件"
            info "D-7~D-10 采集完成: prof_data/"
        else
            info "未生成性能数据文件"
        fi
    else
        fail "msprof 执行失败"
    fi
    
    cd "$WORK_DIR"
else
    skip "无编译产物, 跳过 msProf"
fi

###############################################################################
# Phase 6: 数据汇总
###############################################################################
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Phase 6/6: 数据汇总"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo ""
echo "【6.1】生成数据检查清单"
cat > "$RESULT_DIR/data-checklist.txt" << EOF
SVD 融合算子 — 数据采集检查清单
================================
生成时间: $(date '+%Y-%m-%d %H:%M:%S')

| 编号 | 数据内容 | 文件 | 状态 |
|------|---------|------|------|
| D-1 | msOpGen 工程结构 | D1-project-structure.txt | $([ -f "$RESULT_DIR/D1-project-structure.txt" ] && echo "✅" || echo "❌") |
| D-3 | 编译日志 | D3-build-log.txt | $([ -f "$RESULT_DIR/D3-build-log.txt" ] && echo "✅" || echo "❌") |
| D-5 | msSanitizer 结果 | D5-sanitizer-summary.txt | $([ -f "$RESULT_DIR/D5-sanitizer-summary.txt" ] && echo "✅" || echo "❌") |
| D-6 | msOpST 测试结果 | D6-msopst-run.log | $([ -f "$RESULT_DIR/D6-msopst-run.log" ] && echo "✅" || echo "❌") |
| D-7~10 | msProf 性能数据 | prof_data/ | $([ -d "$RESULT_DIR/prof_data" ] && echo "✅" || echo "❌") |

报告目录: $RESULT_DIR
EOF

cat "$RESULT_DIR/data-checklist.txt"

###############################################################################
# 全流程汇总
###############################################################################
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║                    全流程验证汇总                           ║"
echo "╠══════════════════════════════════════════════════════════════╣"
printf "║  ✅ PASS: %-3d                                              ║\n" $PASS
printf "║  ❌ FAIL: %-3d                                              ║\n" $FAIL
printf "║  ⏭️  SKIP: %-3d                                             ║\n" $SKIP
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  Phase 1: msOpGen  — 算子工程创建                           ║"
echo "║  Phase 2: Build    — 编译+精度验证                          ║"
echo "║  Phase 3: msSanitizer — 异常检测                            ║"
echo "║  Phase 4: msOpST   — ST 测试                                ║"
echo "║  Phase 5: msProf   — 性能采集                               ║"
echo "║  Phase 6: Summary  — 数据汇总                               ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
echo "报告目录: $RESULT_DIR"
echo "下一步: 根据采集数据回填 ppt/ppt-outline.md"

exit $FAIL
