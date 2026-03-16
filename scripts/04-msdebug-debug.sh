#!/bin/bash
###############################################################################
# 04-msdebug-debug.sh — Track 4: msDebug 算子调试验证
# 前提: NPU 驱动需以 --debug 或 --full 模式安装
#       且 /proc/debug_switch = 1
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-4-msdebug"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0
SKIP=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }
skip() { echo "  ⏭️  [SKIP] $1"; ((SKIP++)); }

echo "============================================"
echo " Track 4: msDebug 算子调试验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 4-1: 工具版本检查 ──
echo ""
echo "【4-1】msdebug 版本 / 帮助"
if command -v msdebug &>/dev/null; then
    msdebug --help &>"$RESULT_DIR/help.txt" 2>&1 || true
    if [ -s "$RESULT_DIR/help.txt" ]; then
        ok "msdebug 命令可用"
        head -5 "$RESULT_DIR/help.txt"
    else
        fail "msdebug 命令存在但无输出"
    fi
else
    fail "msdebug 命令不可用"
fi

# ── 4-2: 驱动 debug_switch 检查 ──
echo ""
echo "【4-2】驱动 debug_switch 检查"
DEBUG_AVAILABLE=false
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null || echo "0")
    if [ "$DS" = "1" ]; then
        ok "debug_switch = 1 (调试通道已开启)"
        DEBUG_AVAILABLE=true
    else
        echo "  ⚠️ debug_switch = $DS (调试通道未开启)"
        echo "  需要执行: echo 1 > /proc/debug_switch"
        skip "debug_switch 未开启"
    fi
else
    echo "  ⚠️ /proc/debug_switch 不存在"
    echo "  驱动未以 --debug/--full 模式安装"
    skip "/proc/debug_switch 不存在"
fi

# ── 4-3~4-6: 调试功能验证 (需要 debug_switch) ──
if [ "$DEBUG_AVAILABLE" = true ]; then
    echo ""
    echo "【4-3】断点设置测试"
    echo "  说明: msDebug 通常需要交互式操作 (类似 gdb)"
    echo "  交互命令示例:"
    echo "    msdebug -- python3 test_program.py"
    echo "    (msdebug) break kernel_function"
    echo "    (msdebug) run"
    echo "    (msdebug) print variable"
    echo "    (msdebug) next"
    echo "    (msdebug) quit"
    echo ""
    echo "  🔧 msDebug 为交互式工具，需手动验证以下功能:"
    echo "    4-3: 断点设置 (break)"
    echo "    4-4: 变量打印 (print)"
    echo "    4-5: 单步调试 (step/next)"
    echo "    4-6: 寄存器读取 (info registers)"
    skip "交互式工具, 需手动验证"
else
    echo ""
    echo "【4-3~4-6】调试功能验证"
    skip "debug_switch 未就绪, 跳过调试功能验证"
    echo ""
    echo "  📋 手动验证步骤 (需管理员开启 debug_switch):"
    echo "  1. 确认驱动安装模式: ./driver_install.sh --debug 或 --full"
    echo "  2. 开启调试通道: echo 1 > /proc/debug_switch"
    echo "  3. 启动调试: msdebug -- python3 test_program.py"
    echo "  4. 验证功能: break/print/step/next/info registers"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 4 结果: ✅PASS=$PASS ❌FAIL=$FAIL ⏭️SKIP=$SKIP"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 4: msDebug 算子调试验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
SKIP: $SKIP
Note: msDebug 为交互式调试工具, 需要:
  1. 驱动以 --debug/--full 模式安装
  2. /proc/debug_switch = 1
  3. 手动交互验证
EOF
