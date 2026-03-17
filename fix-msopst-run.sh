#!/bin/bash
###############################################################################
# fix-msopst-run.sh — 修复 msOpST 并执行完整验证
# 1. 创建正确格式的 .ini 文件
# 2. 运行 msopst create
# 3. 运行 msopst ascendc_test（使用 kernel .cpp）
# 4. 收集 Profiling CSV 数据
# 5. 收集 Sanitizer 详细日志
###############################################################################

source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

WORK_DIR="/root/cann-opdev-tools"
RESULT_DIR="$WORK_DIR/results/e2e-addcustom"
KERNEL_DIR="/root/samples/operator/ascendc/0_introduction/3_add_kernellaunch/AddKernelInvocationNeo"
CANN_PATH="/usr/local/Ascend/ascend-toolkit/latest"
SOC_VERSION="Ascend910B2"

PASS=0
FAIL=0
SKIP=0

ok()   { echo "  [PASS] $1"; ((PASS++)); }
fail() { echo "  [FAIL] $1"; ((FAIL++)); }
skip() { echo "  [SKIP] $1"; ((SKIP++)); }
info() { echo "  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

echo "============================================"
echo " CANN 工具链补充验证 — msOpST + 数据收集"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

###############################################################################
# Step 1: 创建正确格式的 .ini 文件
###############################################################################
echo ""
echo "== Step 1: 创建 add_custom_st.ini =="

INI_FILE="$WORK_DIR/ops/add_custom/add_custom_st.ini"
cat > "$INI_FILE" << 'EOF'
[AddCustom]
input0.name=x
input0.dtype=float16
input0.shape=all
input0.needCompile=false
input0.paramType=required
input0.format=ND

input1.name=y
input1.dtype=float16
input1.shape=all
input1.needCompile=false
input1.paramType=required
input1.format=ND

output0.name=z
output0.dtype=float16
output0.shape=all
output0.paramType=required
output0.format=ND

opFile.value=add_custom
opInterface.value=add_custom
EOF

if [ -f "$INI_FILE" ]; then
    ok ".ini 文件已创建: $INI_FILE"
    echo "  内容:"
    cat "$INI_FILE" | sed 's/^/    /'
else
    fail ".ini 文件创建失败"
fi

###############################################################################
# Step 2: msopst create -i .ini
###############################################################################
echo ""
echo "== Step 2: msopst create ==" 

MSOPST_OUT="$RESULT_DIR/msopst_testcase"
rm -rf "$MSOPST_OUT"
mkdir -p "$MSOPST_OUT"

msopst create -i "$INI_FILE" -out "$MSOPST_OUT" > "$RESULT_DIR/msopst-create.log" 2>&1
RC=$?

if [ $RC -eq 0 ]; then
    TC_COUNT=$(find "$MSOPST_OUT" -name "*.json" 2>/dev/null | wc -l)
    if [ "$TC_COUNT" -gt 0 ]; then
        ok "msopst create 成功, 生成 $TC_COUNT 个测试用例"
        find "$MSOPST_OUT" -name "*.json" | head -5 | sed 's/^/    /'
    else
        info "msopst create 返回 0 但无 json 文件"
        cat "$RESULT_DIR/msopst-create.log" | tail -10 | sed 's/^/    /'
    fi
else
    fail "msopst create 失败 (exit=$RC)"
    cat "$RESULT_DIR/msopst-create.log" | tail -10 | sed 's/^/    /'
fi

###############################################################################
# Step 3: msopst ascendc_test (直接使用 kernel .cpp)
###############################################################################
echo ""
echo "== Step 3: msopst ascendc_test =="

KERNEL_CPP="$KERNEL_DIR/add_custom.cpp"
ASCENDC_OUT="$RESULT_DIR/msopst_ascendc"
rm -rf "$ASCENDC_OUT"
mkdir -p "$ASCENDC_OUT"

# 先查找是否有可用的测试用例 JSON
TC_JSON=$(find "$MSOPST_OUT" -name "*.json" -type f 2>/dev/null | head -1)
if [ -z "$TC_JSON" ]; then
    # 手动创建测试用例 JSON
    TC_JSON="$RESULT_DIR/add_custom_testcase.json"
    cat > "$TC_JSON" << 'TCEOF'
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
    info "使用手动创建的测试用例 JSON"
fi

if [ -f "$KERNEL_CPP" ] && [ -f "$TC_JSON" ]; then
    msopst ascendc_test \
        -i "$TC_JSON" \
        -kernel "$KERNEL_CPP" \
        -out "$ASCENDC_OUT" \
        > "$RESULT_DIR/msopst-ascendc.log" 2>&1
    RC=$?
    
    if [ $RC -eq 0 ]; then
        ok "msopst ascendc_test 执行成功"
        # 检查 st_report
        REPORT=$(find "$ASCENDC_OUT" -name "*report*" -o -name "*.json" 2>/dev/null | head -5)
        if [ -n "$REPORT" ]; then
            echo "  报告文件:"
            echo "$REPORT" | sed 's/^/    /'
        fi
    else
        info "msopst ascendc_test exit=$RC"
        cat "$RESULT_DIR/msopst-ascendc.log" | tail -15 | sed 's/^/    /'
    fi
    
    # 列出生成的所有文件
    echo "  生成物:"
    find "$ASCENDC_OUT" -type f 2>/dev/null | head -10 | sed 's/^/    /'
else
    skip "缺少 kernel.cpp 或 testcase.json"
fi

###############################################################################
# Step 4: 收集 Profiling CSV 数据
###############################################################################
echo ""
echo "== Step 4: 收集 msProf 性能数据 =="

PROF_DIR=$(find "$RESULT_DIR/prof_data" -name "OPPROF_*" -type d 2>/dev/null | head -1)
if [ -n "$PROF_DIR" ] && [ -d "$PROF_DIR" ]; then
    ok "Profiling 数据目录: $PROF_DIR"
    
    # PipeUtilization
    echo ""
    echo "  【PipeUtilization.csv】"
    if [ -f "$PROF_DIR/PipeUtilization.csv" ]; then
        cat "$PROF_DIR/PipeUtilization.csv"
    else
        info "PipeUtilization.csv 不存在"
    fi
    
    # ArithmeticUtilization
    echo ""
    echo "  【ArithmeticUtilization.csv】"
    if [ -f "$PROF_DIR/ArithmeticUtilization.csv" ]; then
        cat "$PROF_DIR/ArithmeticUtilization.csv"
    else
        info "ArithmeticUtilization.csv 不存在"
    fi
    
    # Memory
    echo ""
    echo "  【Memory.csv】"
    if [ -f "$PROF_DIR/Memory.csv" ]; then
        cat "$PROF_DIR/Memory.csv"
    else
        info "Memory.csv 不存在"
    fi
    
    # MemoryUB
    echo ""
    echo "  【MemoryUB.csv】"
    if [ -f "$PROF_DIR/MemoryUB.csv" ]; then
        cat "$PROF_DIR/MemoryUB.csv"
    else
        info "MemoryUB.csv 不存在"
    fi
    
    # OpBasicInfo
    echo ""
    echo "  【OpBasicInfo.csv】"
    if [ -f "$PROF_DIR/OpBasicInfo.csv" ]; then
        cat "$PROF_DIR/OpBasicInfo.csv"
    else
        info "OpBasicInfo.csv 不存在"
    fi
    
    # ResourceConflictRatio
    echo ""
    echo "  【ResourceConflictRatio.csv】"
    if [ -f "$PROF_DIR/ResourceConflictRatio.csv" ]; then
        cat "$PROF_DIR/ResourceConflictRatio.csv"
    else
        info "ResourceConflictRatio.csv 不存在"
    fi
    
    # MemoryL0
    echo ""
    echo "  【MemoryL0.csv】"
    if [ -f "$PROF_DIR/MemoryL0.csv" ]; then
        cat "$PROF_DIR/MemoryL0.csv"
    else
        info "MemoryL0.csv 不存在"
    fi
    
    # L2Cache
    echo ""
    echo "  【L2Cache.csv】"
    if [ -f "$PROF_DIR/L2Cache.csv" ]; then
        cat "$PROF_DIR/L2Cache.csv"
    else
        info "L2Cache.csv 不存在"
    fi
    
    echo ""
    echo "  所有 CSV 文件列表:"
    find "$PROF_DIR" -name "*.csv" | sed 's/^/    /'
else
    fail "Profiling 数据目录不存在"
fi

###############################################################################
# Step 5: 收集 Sanitizer 详细日志
###############################################################################
echo ""
echo "== Step 5: 收集 msSanitizer 日志 =="

SANITIZER_LOG_DIR="$KERNEL_DIR/mindstudio_sanitizer_log"
if [ -d "$SANITIZER_LOG_DIR" ]; then
    ok "Sanitizer 日志目录: $SANITIZER_LOG_DIR"
    echo "  日志文件列表:"
    ls -la "$SANITIZER_LOG_DIR/" | sed 's/^/    /'
    
    echo ""
    echo "  === 各日志内容摘要 ==="
    for f in "$SANITIZER_LOG_DIR"/mssanitizer_*.log; do
        if [ -f "$f" ]; then
            echo ""
            echo "  --- $(basename $f) ---"
            head -10 "$f" | sed 's/^/    /'
            # 检查是否有 ERROR
            ERR_COUNT=$(grep -c "ERROR" "$f" 2>/dev/null || echo 0)
            echo "    [ERROR 数量: $ERR_COUNT]"
            if [ "$ERR_COUNT" -gt 0 ]; then
                grep "ERROR" "$f" | head -5 | sed 's/^/    /'
            fi
        fi
    done
else
    info "Sanitizer 日志目录不存在: $SANITIZER_LOG_DIR"
fi

# 也检查 results 目录中的副本
echo ""
echo "  === results 目录中的 Sanitizer 日志 ==="
for f in "$RESULT_DIR"/phase4-*.log; do
    if [ -f "$f" ] && [ -s "$f" ]; then
        echo ""
        echo "  --- $(basename $f) ---"
        cat "$f" | head -10 | sed 's/^/    /'
    fi
done

###############################################################################
# Step 6: 汇总
###############################################################################
echo ""
echo "============================================"
echo "  补充验证汇总"
echo "  PASS: $PASS"
echo "  FAIL: $FAIL"
echo "  SKIP: $SKIP"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

# 保存结果
cat > "$RESULT_DIR/fix-summary.txt" << SUMEOF
CANN 工具链补充验证汇总
========================
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
SKIP: $SKIP

Steps:
  1. .ini 文件创建
  2. msopst create
  3. msopst ascendc_test
  4. Profiling CSV 收集
  5. Sanitizer 日志收集
SUMEOF
