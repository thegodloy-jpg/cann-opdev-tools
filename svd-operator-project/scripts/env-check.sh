#!/bin/bash
###############################################################################
# env-check.sh — SVD 融合算子环境检查脚本
# 用途: 检查 CANN Toolkit / 算子工具 / NPU 驱动 是否就绪
# 用法: bash env-check.sh
###############################################################################

PASS=0
FAIL=0
WARN=0

ok()   { echo "  ✅ $1"; ((PASS++)); }
fail() { echo "  ❌ $1"; ((FAIL++)); }
warn() { echo "  ⚠️  $1"; ((WARN++)); }

echo "============================================"
echo " SVD 融合算子 — 环境检查"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

# ── 1. NPU 驱动 ──
echo ""
echo "【1】NPU 驱动 & 固件"
if command -v npu-smi &>/dev/null; then
    ok "npu-smi 已安装: $(which npu-smi)"
    NPU_COUNT=$(npu-smi info -l 2>/dev/null | grep -c "NPU ID" || echo 0)
    echo "      NPU 数量: $NPU_COUNT"
    CHIP_NAME=$(npu-smi info 2>/dev/null | grep -oP 'Ascend \S+' | head -1 || echo "unknown")
    echo "      芯片型号: $CHIP_NAME"
else
    fail "npu-smi 未安装"
fi

# ── 2. CANN Toolkit ──
echo ""
echo "【2】CANN Toolkit"
CANN_BASE="/usr/local/Ascend/ascend-toolkit"
CANN_SET_ENV="$CANN_BASE/set_env.sh"

if [ -f "$CANN_SET_ENV" ]; then
    source "$CANN_SET_ENV"
    ok "CANN Toolkit set_env.sh 已加载"
    
    CANN_INFO="$CANN_BASE/latest/ascend_toolkit_install.info"
    if [ -f "$CANN_INFO" ]; then
        CANN_VER=$(grep -oP 'version=\K.*' "$CANN_INFO" 2>/dev/null || echo "unknown")
        echo "      版本: $CANN_VER"
    fi
    
    if [ -L "$CANN_BASE/latest" ]; then
        LATEST_TARGET=$(readlink -f "$CANN_BASE/latest")
        echo "      latest → $LATEST_TARGET"
    fi
else
    # 尝试备用路径
    ALT_ENV="$CANN_BASE/latest/bin/setenv.bash"
    if [ -f "$ALT_ENV" ]; then
        source "$ALT_ENV"
        ok "CANN Toolkit setenv.bash 已加载"
    else
        fail "CANN Toolkit 未安装"
    fi
fi

# ── 3. 算子开发工具可用性 ──
echo ""
echo "【3】算子开发工具可用性检查"
TOOLS=("msopgen" "msopst" "mssanitizer" "msdebug" "msprof" "op_ut_run" "msleaks")
TOOL_NAMES=("msOpGen" "msOpST" "msSanitizer" "msDebug" "msProf" "op_ut_run" "msleaks")

for i in "${!TOOLS[@]}"; do
    tool=${TOOLS[$i]}
    name=${TOOL_NAMES[$i]}
    if command -v "$tool" &>/dev/null; then
        ok "$name ($tool): $(which $tool)"
    else
        FOUND=$(find "$CANN_BASE" -name "$tool" -type f 2>/dev/null | head -1)
        if [ -n "$FOUND" ]; then
            warn "$name ($tool): 不在 PATH 中, 但存在于 $FOUND"
        else
            fail "$name ($tool): 未找到"
        fi
    fi
done

# ── 4. Python 环境 ──
echo ""
echo "【4】Python 环境"
if command -v python3 &>/dev/null; then
    ok "Python3: $(python3 --version 2>&1)"
    python3 -c "import numpy; print('      numpy:', numpy.__version__)" 2>/dev/null || warn "numpy 未安装"
    python3 -c "import torch; print('      torch:', torch.__version__)" 2>/dev/null || warn "torch 未安装"
    python3 -c "import torch_npu; print('      torch_npu:', torch_npu.__version__)" 2>/dev/null || warn "torch_npu 未安装"
else
    fail "Python3 未安装"
fi

# ── 5. 编译工具链 ──
echo ""
echo "【5】编译工具链"
if command -v g++ &>/dev/null; then
    ok "g++: $(g++ --version | head -1)"
else
    fail "g++ 未安装"
fi

if command -v cmake &>/dev/null; then
    ok "cmake: $(cmake --version | head -1)"
else
    warn "cmake 未安装"
fi

# ── 6. msDebug 驱动 ──
echo ""
echo "【6】msDebug 专项检查"
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null || echo "unreadable")
    if [ "$DS" = "1" ]; then
        ok "debug_switch = 1 (已开启)"
    else
        warn "debug_switch = $DS (未开启, msDebug 不可用)"
    fi
else
    warn "/proc/debug_switch 不存在"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " 检查结果汇总"
echo "============================================"
echo "  ✅ PASS: $PASS"
echo "  ❌ FAIL: $FAIL"
echo "  ⚠️  WARN: $WARN"
echo ""

if [ "$FAIL" -eq 0 ]; then
    echo "✅ 环境检查通过, 可以开始实操"
else
    echo "❌ 存在 $FAIL 个关键问题, 请先修复"
fi

exit $FAIL
