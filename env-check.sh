#!/bin/bash
###############################################################################
# env-check.sh — CANN 算子开发工具 环境检查脚本
# 用途: 检查 .110 机器上 CANN Toolkit / 算子工具 / NPU 驱动 是否就绪
# 用法: bash env-check.sh
###############################################################################

PASS=0
FAIL=0
WARN=0

ok()   { echo "  ✅ $1"; ((PASS++)); }
fail() { echo "  ❌ $1"; ((FAIL++)); }
warn() { echo "  ⚠️  $1"; ((WARN++)); }

echo "============================================"
echo " CANN 算子开发工具 — 环境检查"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

# ── 1. NPU 驱动 ──
echo ""
echo "【1】NPU 驱动 & 固件"
if command -v npu-smi &>/dev/null; then
    ok "npu-smi 已安装: $(which npu-smi)"
    NPU_COUNT=$(npu-smi info -l 2>/dev/null | grep -c "NPU ID" || echo 0)
    echo "      NPU 数量: $NPU_COUNT"
    # 获取 SoC 版本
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
    
    # 版本信息
    CANN_INFO="$CANN_BASE/latest/ascend_toolkit_install.info"
    if [ -f "$CANN_INFO" ]; then
        CANN_VER=$(grep -oP 'version=\K.*' "$CANN_INFO" 2>/dev/null || echo "unknown")
        echo "      版本: $CANN_VER"
    fi
    
    # latest 链接
    if [ -L "$CANN_BASE/latest" ]; then
        LATEST_TARGET=$(readlink -f "$CANN_BASE/latest")
        echo "      latest → $LATEST_TARGET"
    fi
else
    fail "CANN Toolkit 未安装 ($CANN_SET_ENV 不存在)"
fi

# ── 3. OPP 算子包 ──
echo ""
echo "【3】OPP 算子包"
OPP_DIR="$CANN_BASE/latest/opp"
if [ -d "$OPP_DIR" ]; then
    ok "OPP 目录存在: $OPP_DIR"
    echo "      子目录: $(ls $OPP_DIR | head -10 | tr '\n' ' ')"
else
    fail "OPP 目录不存在"
fi

# ── 4. 工具可用性 ──
echo ""
echo "【4】算子开发工具可用性检查"
TOOLS=("msopgen" "msopst" "mssanitizer" "msdebug" "msprof" "mskpp" "op_ut_run")
TOOL_NAMES=("msOpGen" "msOpST" "msSanitizer" "msDebug" "msProf" "msKPP" "op_ut_run")

for i in "${!TOOLS[@]}"; do
    tool=${TOOLS[$i]}
    name=${TOOL_NAMES[$i]}
    if command -v "$tool" &>/dev/null; then
        ok "$name ($tool): $(which $tool)"
    else
        # 尝试在 CANN_BASE 下查找
        FOUND=$(find "$CANN_BASE" -name "$tool" -type f 2>/dev/null | head -1)
        if [ -n "$FOUND" ]; then
            warn "$name ($tool): 不在 PATH 中, 但存在于 $FOUND"
        else
            fail "$name ($tool): 未找到"
        fi
    fi
done

# ── 5. Python 环境 ──
echo ""
echo "【5】Python 环境"
if command -v python3 &>/dev/null; then
    ok "Python3: $(python3 --version 2>&1)"
    # 检查 numpy (msOpST 需要)
    python3 -c "import numpy; print('      numpy:', numpy.__version__)" 2>/dev/null || warn "numpy 未安装 (msOpST 可能需要)"
    # 检查 torch
    python3 -c "import torch; print('      torch:', torch.__version__)" 2>/dev/null || warn "torch 未安装 (PyTorch 场景需要)"
    # 检查 torch_npu
    python3 -c "import torch_npu; print('      torch_npu:', torch_npu.__version__)" 2>/dev/null || warn "torch_npu 未安装"
else
    fail "Python3 未安装"
fi

# ── 6. 编译工具链 ──
echo ""
echo "【6】编译工具链"
if command -v g++ &>/dev/null; then
    ok "g++: $(g++ --version | head -1)"
else
    fail "g++ 未安装"
fi

if command -v cmake &>/dev/null; then
    ok "cmake: $(cmake --version | head -1)"
else
    warn "cmake 未安装 (部分编译可能需要)"
fi

# ── 7. msDebug 驱动 ──
echo ""
echo "【7】msDebug 专项检查"
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null || echo "unreadable")
    if [ "$DS" = "1" ]; then
        ok "debug_switch = 1 (已开启)"
    else
        warn "debug_switch = $DS (未开启, msDebug 不可用)"
    fi
else
    warn "/proc/debug_switch 不存在 (驱动未以 --debug/--full 模式安装)"
fi

# ── 8. 安全设置 ──
echo ""
echo "【8】安全设置"
CURRENT_UMASK=$(umask)
echo "      当前用户: $(whoami)"
echo "      umask: $CURRENT_UMASK"
if [ "$CURRENT_UMASK" = "0027" ] || [ "$CURRENT_UMASK" = "0077" ]; then
    ok "umask 符合要求 (≥ 0027)"
else
    UMASK_VAL=$((8#$CURRENT_UMASK))
    if [ $UMASK_VAL -ge $((8#0027)) ]; then
        ok "umask 符合要求 ($CURRENT_UMASK ≥ 0027)"
    else
        warn "umask = $CURRENT_UMASK (建议设为 0027 或更严格)"
    fi
fi

# ── 9. samples 代码仓 ──
echo ""
echo "【9】samples 代码仓"
if [ -d "$HOME/samples" ]; then
    ok "samples 代码仓: $HOME/samples"
elif [ -d "/tmp/samples" ]; then
    ok "samples 代码仓: /tmp/samples"
else
    warn "samples 代码仓未克隆 (需执行: git clone https://gitee.com/ascend/samples.git -b master)"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " 汇总: ✅PASS=$PASS  ❌FAIL=$FAIL  ⚠️ WARN=$WARN"
echo "============================================"

if [ $FAIL -gt 0 ]; then
    echo " ⛔ 存在 $FAIL 个失败项，需修复后再进行工具验证"
    exit 1
else
    echo " 🎉 环境检查通过，可开始工具验证"
    exit 0
fi
