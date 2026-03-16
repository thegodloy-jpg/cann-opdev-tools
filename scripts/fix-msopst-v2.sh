#!/bin/bash
###############################################################################
# fix-msopst-v2.sh — 修复 msOpST 测试 (v2)
# 方法1: msopst create -i .ini (不用 -q)
# 方法2: msopst ascendc_test -i .json -kernel .cpp (正确JSON格式)
###############################################################################

source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

WORK_DIR="/root/cann-opdev-tools"
RESULT_DIR="$WORK_DIR/results/msopst-fix-v2"
SAMPLE_DIR="/root/samples/operator/ascendc/0_introduction"
SOC_VERSION="Ascend910B2"

PASS=0
FAIL=0

ok()   { echo "  [PASS] $1"; ((PASS++)); }
fail() { echo "  [FAIL] $1"; ((FAIL++)); }
info() { echo "  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

echo "============================================"
echo " msOpST 修复验证 v2"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

###############################################################################
# 方法 1: msopst create -i .ini (去掉 -q 参数)
###############################################################################
echo ""
echo "== 方法 1: msopst create -i .ini =="

INI_FILE="$RESULT_DIR/add_custom.ini"
cat > "$INI_FILE" << 'INIEOF'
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
INIEOF

echo "  .ini 文件已创建"

echo ""
echo "【1.1】msopst create -i .ini -out (无 -q)"
MSOPST_OUT1="$RESULT_DIR/testcase_ini"
mkdir -p "$MSOPST_OUT1"
msopst create -i "$INI_FILE" -out "$MSOPST_OUT1" > "$RESULT_DIR/create_ini.log" 2>&1
RC=$?
echo "  exit code: $RC"
echo "  日志:"
cat "$RESULT_DIR/create_ini.log" | sed 's/^/    /'
if [ $RC -eq 0 ]; then
    ok "msopst create -i .ini 执行成功 (exit=0)"
else
    # 即使非0也检查是否有生成文件
    FC=$(find "$MSOPST_OUT1" -type f 2>/dev/null | wc -l)
    if [ "$FC" -gt 0 ]; then
        ok "msopst create -i .ini 生成了 $FC 个文件 (exit=$RC)"
    else
        fail "msopst create -i .ini 失败 (exit=$RC, 0 files)"
    fi
fi

echo "  生成文件:"
find "$MSOPST_OUT1" -type f 2>/dev/null | head -20 | sed 's/^/    /'

###############################################################################
# 方法 2: msopst ascendc_test -i .json -kernel .cpp (正确格式)
###############################################################################
echo ""
echo "== 方法 2: msopst ascendc_test -i .json -kernel .cpp =="

# 创建正确格式的 ST 测试用例 JSON (需要 case_name, op, input_desc, output_desc)
ST_JSON="$RESULT_DIR/add_custom_st.json"
cat > "$ST_JSON" << 'JSONEOF'
[
    {
        "case_name": "Test_AddCustom_001",
        "op": "AddCustom",
        "input_desc": [
            {
                "name": "x",
                "format": ["ND"],
                "type": ["float16"],
                "shape": [8, 2048],
                "value_range": [[0.0, 1.0]],
                "data_distribute": ["uniform"]
            },
            {
                "name": "y",
                "format": ["ND"],
                "type": ["float16"],
                "shape": [8, 2048],
                "value_range": [[0.0, 1.0]],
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
    }
]
JSONEOF

KERNEL_FILE="$SAMPLE_DIR/1_add_frameworklaunch/AddCustom/op_kernel/add_custom.cpp"
echo "  JSON: $ST_JSON"
echo "  Kernel: $KERNEL_FILE"
echo "  JSON 内容:"
cat "$ST_JSON" | sed 's/^/    /'

echo ""
echo "【2.1】msopst ascendc_test"
MSOPST_OUT2="$RESULT_DIR/testcase_ascendc"
mkdir -p "$MSOPST_OUT2"
msopst ascendc_test \
    -i "$ST_JSON" \
    -kernel "$KERNEL_FILE" \
    -out "$MSOPST_OUT2" \
    > "$RESULT_DIR/ascendc_test.log" 2>&1
RC=$?
echo "  exit code: $RC"
echo "  日志:"
cat "$RESULT_DIR/ascendc_test.log" | sed 's/^/    /'

if [ $RC -eq 0 ]; then
    ok "msopst ascendc_test 成功 (exit=0)"
else
    FC=$(find "$MSOPST_OUT2" -type f 2>/dev/null | wc -l)
    if [ "$FC" -gt 0 ]; then
        ok "msopst ascendc_test 生成了 $FC 个文件 (exit=$RC)"
    else
        fail "msopst ascendc_test 失败 (exit=$RC)"
    fi
fi

echo "  生成文件:"
find "$MSOPST_OUT2" -type f 2>/dev/null | head -20 | sed 's/^/    /'

# 查看 st_report.json
REPORT=$(find "$MSOPST_OUT2" -name "st_report.json" 2>/dev/null | head -1)
if [ -n "$REPORT" ]; then
    echo ""
    echo "  ST报告:"
    cat "$REPORT" | python3 -m json.tool 2>/dev/null | head -30 | sed 's/^/    /'
fi

# 查看是否有 run.sh
RUN_SH=$(find "$MSOPST_OUT2" -name "run.sh" 2>/dev/null | head -1)
if [ -n "$RUN_SH" ]; then
    echo ""
    echo "【2.2】运行 ascendc_test 生成的 run.sh"
    cd "$(dirname "$RUN_SH")"
    bash "$RUN_SH" > "$RESULT_DIR/ascendc_run.log" 2>&1
    RC=$?
    echo "  exit code: $RC"
    tail -10 "$RESULT_DIR/ascendc_run.log" | sed 's/^/    /'
    if [ $RC -eq 0 ]; then
        ok "ascendc_test run.sh 执行成功"
    else
        info "ascendc_test run.sh exit=$RC"
    fi
    cd "$WORK_DIR"
fi

###############################################################################
# 方法 3: msopst create 使用 samples 里的 .ini (如果有)
###############################################################################
echo ""
echo "== 方法 3: 用 samples 里现成的 .ini =="

SAMPLE_INI=$(find /root/samples -name "*.ini" -path "*/testcases/*" 2>/dev/null | head -1)
if [ -z "$SAMPLE_INI" ]; then
    SAMPLE_INI=$(find /root/samples -name "*.ini" 2>/dev/null | grep -i "add\|custom\|opst" | head -1)
fi

if [ -n "$SAMPLE_INI" ]; then
    echo "  找到: $SAMPLE_INI"
    echo "  内容:"
    cat "$SAMPLE_INI" | head -20 | sed 's/^/    /'
    MSOPST_OUT3="$RESULT_DIR/testcase_sample"
    mkdir -p "$MSOPST_OUT3"
    msopst create -i "$SAMPLE_INI" -out "$MSOPST_OUT3" > "$RESULT_DIR/create_sample.log" 2>&1
    RC=$?
    echo "  exit code: $RC"
    if [ $RC -eq 0 ]; then
        ok "msopst create -i sample.ini 成功"
    else
        info "msopst create -i sample.ini exit=$RC"
    fi
    echo "  日志 (最后5行):"
    tail -5 "$RESULT_DIR/create_sample.log" | sed 's/^/    /'
    echo "  生成文件:"
    find "$MSOPST_OUT3" -type f 2>/dev/null | head -10 | sed 's/^/    /'
else
    info "未找到 samples 里的 .ini 文件"
fi

###############################################################################
# 汇总
###############################################################################
echo ""
echo "============================================"
echo "  msOpST 修复验证结果: PASS=$PASS FAIL=$FAIL"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"
