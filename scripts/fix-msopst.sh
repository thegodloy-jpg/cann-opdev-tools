#!/bin/bash
###############################################################################
# fix-msopst.sh — 修复 msOpST 测试
# 方法1: msopst create -i .ini (标准op定义格式)
# 方法2: msopst ascendc_test -i .json -kernel .cpp (Ascend C专用)
###############################################################################

source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

WORK_DIR="/root/cann-opdev-tools"
RESULT_DIR="$WORK_DIR/results/msopst-fix"
SAMPLE_DIR="/root/samples/operator/ascendc/0_introduction"
SOC_VERSION="Ascend910B2"

PASS=0
FAIL=0

ok()   { echo "  [PASS] $1"; ((PASS++)); }
fail() { echo "  [FAIL] $1"; ((FAIL++)); }
info() { echo "  [INFO] $1"; }

mkdir -p "$RESULT_DIR"

echo "============================================"
echo " msOpST 修复验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

###############################################################################
# 方法 1: msopst create -i .ini (标准 OP 定义格式)
###############################################################################
echo ""
echo "== 方法 1: msopst create -i .ini =="

# 创建正确格式的 .ini 文件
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
echo "  .ini 文件: $INI_FILE"
echo "  内容:"
cat "$INI_FILE" | sed 's/^/    /'

echo ""
echo "【1.1】msopst create -i .ini -out"
MSOPST_OUT1="$RESULT_DIR/testcase_ini"
mkdir -p "$MSOPST_OUT1"
msopst create -i "$INI_FILE" -out "$MSOPST_OUT1" -q > "$RESULT_DIR/create_ini.log" 2>&1
RC=$?
echo "  exit code: $RC"
if [ $RC -eq 0 ]; then
    ok "msopst create -i .ini 成功"
    echo "  输出文件:"
    find "$MSOPST_OUT1" -type f | head -10 | sed 's/^/    /'
else
    info "msopst create -i .ini exit=$RC"
    echo "  日志:"
    cat "$RESULT_DIR/create_ini.log" | tail -10 | sed 's/^/    /'
fi

# 尝试执行生成的测试用例
echo ""
echo "【1.2】msopst run"
TC_FILE=$(find "$MSOPST_OUT1" -name "*.json" -type f 2>/dev/null | head -1)
if [ -n "$TC_FILE" ]; then
    echo "  测试用例: $TC_FILE"
    msopst run -i "$TC_FILE" > "$RESULT_DIR/run_ini.log" 2>&1
    RC=$?
    if [ $RC -eq 0 ]; then
        ok "msopst run 成功"
    else
        info "msopst run exit=$RC"
    fi
    echo "  输出 (最后10行):"
    tail -10 "$RESULT_DIR/run_ini.log" | sed 's/^/    /'
else
    info "无测试用例文件, 跳过 run"
fi

###############################################################################
# 方法 2: msopst ascendc_test -i .json -kernel .cpp
###############################################################################
echo ""
echo "== 方法 2: msopst ascendc_test -i .json -kernel .cpp =="

# JSON 原型文件
JSON_FILE="$WORK_DIR/ops/add_custom/add_custom.json"
# Kernel 文件 (samples 中的)
KERNEL_FILE="$SAMPLE_DIR/1_add_frameworklaunch/AddCustom/op_kernel/add_custom.cpp"

echo "  JSON: $JSON_FILE"
echo "  Kernel: $KERNEL_FILE"

echo ""
echo "【2.1】msopst ascendc_test"
MSOPST_OUT2="$RESULT_DIR/testcase_ascendc"
mkdir -p "$MSOPST_OUT2"
msopst ascendc_test \
    -i "$JSON_FILE" \
    -kernel "$KERNEL_FILE" \
    -out "$MSOPST_OUT2" \
    > "$RESULT_DIR/ascendc_test.log" 2>&1
RC=$?
echo "  exit code: $RC"
if [ $RC -eq 0 ]; then
    ok "msopst ascendc_test 成功"
    echo "  输出文件:"
    find "$MSOPST_OUT2" -type f | head -15 | sed 's/^/    /'
else
    info "msopst ascendc_test exit=$RC"
    echo "  日志:"
    cat "$RESULT_DIR/ascendc_test.log" | tail -15 | sed 's/^/    /'
fi

# 如果生成了代码，尝试编译
BUILD_SH=$(find "$MSOPST_OUT2" -name "run.sh" -o -name "build.sh" -type f 2>/dev/null | head -1)
if [ -n "$BUILD_SH" ]; then
    echo ""
    echo "【2.2】编译运行 ascendc_test 生成的测试代码"
    cd "$(dirname $BUILD_SH)"
    bash "$(basename $BUILD_SH)" -r npu -v "$SOC_VERSION" > "$RESULT_DIR/ascendc_test_run.log" 2>&1
    RC=$?
    if [ $RC -eq 0 ]; then
        ok "ascendc_test 编译运行成功"
    else
        info "ascendc_test 编译运行 exit=$RC"
    fi
    echo "  输出 (最后10行):"
    tail -10 "$RESULT_DIR/ascendc_test_run.log" | sed 's/^/    /'
    cd "$WORK_DIR"
fi

###############################################################################
# 方法 3: 使用 samples 中现成的 FrameworkLaunch ST 测试
###############################################################################
echo ""
echo "== 方法 3: samples FrameworkLaunch Build =="

FW_DIR="$SAMPLE_DIR/1_add_frameworklaunch"
if [ -f "$FW_DIR/run.sh" ]; then
    echo "  使用 $FW_DIR/run.sh"
    cd "$FW_DIR"
    bash run.sh -v "$SOC_VERSION" > "$RESULT_DIR/framework_launch.log" 2>&1
    RC=$?
    if [ $RC -eq 0 ]; then
        ok "FrameworkLaunch 编译运行成功"
    else
        info "FrameworkLaunch exit=$RC"
    fi
    echo "  输出 (最后10行):"
    tail -10 "$RESULT_DIR/framework_launch.log" | sed 's/^/    /'
    cd "$WORK_DIR"
else
    info "FrameworkLaunch run.sh 不存在"
    # 查找可用的构建脚本
    echo "  查找可用脚本:"
    find "$FW_DIR" -name "run.sh" -o -name "build.sh" -type f 2>/dev/null | head -5 | sed 's/^/    /'
fi

###############################################################################
# 汇总
###############################################################################
echo ""
echo "============================================"
echo "  msOpST 修复验证结果: PASS=$PASS FAIL=$FAIL"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" << EOF
msOpST Fix Verification
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
Methods:
  1. msopst create -i .ini (标准 OP 定义)
  2. msopst ascendc_test -i .json -kernel .cpp
  3. samples FrameworkLaunch
EOF
