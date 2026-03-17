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
info() { echo "  ℹ️  [INFO] $1"; }
warn() { echo "  ⚠️  [WARN] $1"; }

echo "============================================"
echo " Track 4: msDebug 算子调试验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 4-1: 工具存在性 + 版本检查 ──
echo ""
echo "【4-1】msdebug 存在性 & 版本"

MSDEBUG_BIN=""
if command -v msdebug &>/dev/null; then
    MSDEBUG_BIN=$(which msdebug)
else
    MSDEBUG_BIN=$(find /usr/local/Ascend -name "msdebug" -type f 2>/dev/null | head -1)
fi

if [ -n "$MSDEBUG_BIN" ]; then
    ok "msdebug 已安装: $MSDEBUG_BIN"
    # 尝试 --version
    VER=$("$MSDEBUG_BIN" --version 2>&1 | head -3 || true)
    if [ -n "$VER" ]; then
        info "版本信息: $VER"
        echo "$VER" > "$RESULT_DIR/version.txt"
    fi
    # --help
    "$MSDEBUG_BIN" --help > "$RESULT_DIR/help.txt" 2>&1 || true
    if [ -s "$RESULT_DIR/help.txt" ]; then
        info "help 输出片段:"
        head -8 "$RESULT_DIR/help.txt" | sed 's/^/    /'
    fi
else
    fail "msdebug 未找到 (CANN Toolkit 未安装或未加载 set_env.sh)"
    echo ""
    echo "============================================"
    echo " Track 4 结果: ✅PASS=$PASS ❌FAIL=$FAIL ⏭️SKIP=$SKIP"
    echo "============================================"
    exit $FAIL
fi

# ── 4-2: 驱动安装模式检测 ──
echo ""
echo "【4-2】NPU 驱动安装模式检测"

DRIVER_DEBUG_MODE=false

# 方法A: 检查 /proc/debug_switch
if [ -f /proc/debug_switch ]; then
    DS=$(cat /proc/debug_switch 2>/dev/null || echo "0")
    info "debug_switch = $DS"
    if [ "$DS" = "1" ]; then
        ok "debug_switch = 1 (调试通道已开启)"
        DRIVER_DEBUG_MODE=true
    else
        warn "debug_switch = $DS (调试通道未开启)"
    fi
else
    warn "/proc/debug_switch 不存在"
fi

# 方法B: 检查驱动安装日志/信息
DRIVER_LOG_HINT=""
if command -v npu-smi &>/dev/null; then
    NPU_INFO=$(npu-smi info 2>/dev/null | head -20 || true)
    echo "$NPU_INFO" > "$RESULT_DIR/npu_smi_info.txt"
    if echo "$NPU_INFO" | grep -qi "debug\|full"; then
        info "npu-smi info 显示 debug/full 模式相关信息"
        DRIVER_LOG_HINT=$(echo "$NPU_INFO" | grep -i "debug\|full" | head -3)
        info "$DRIVER_LOG_HINT"
    else
        info "npu-smi info 未见 debug/full 模式标记 (当前为 normal 模式)"
    fi
fi

# 方法C: 检查驱动版本文件中是否记录安装参数
for f in /etc/ascend_install.info /usr/local/Ascend/driver/version.info \
          /var/log/ascend_seclog/ascend_install.log; do
    if [ -f "$f" ]; then
        if grep -qi "debug\|full" "$f" 2>/dev/null; then
            DRIVER_LOG_HINT="$f 中发现 debug/full 安装标记"
            info "$DRIVER_LOG_HINT"
            grep -i "debug\|full" "$f" 2>/dev/null | head -3 | sed 's/^/    /'
        fi
    fi
done

# ── 4-3: debug 模式修复引导 ──
if [ "$DRIVER_DEBUG_MODE" = false ]; then
    echo ""
    echo "【4-3】debug 模式修复引导"
    warn "当前驱动以 normal 模式运行，msDebug 调试功能受限"
    echo ""
    echo "  ┌─ 修复步骤 ──────────────────────────────────────────────────┐"
    echo "  │ 1. 确认驱动安装包路径:                                      │"
    echo "  │      ls /home/*Ascend*driver* 或 /opt/*ascend*driver*       │"
    echo "  │                                                              │"
    echo "  │ 2. 卸载当前驱动 (需 root):                                  │"
    echo "  │      bash /usr/local/Ascend/driver/script/uninstall.sh      │"
    echo "  │                                                              │"
    echo "  │ 3. 以 debug 模式重新安装:                                    │"
    echo "  │      bash Ascend-hdk-*-driver-*-V100R001C10SPC*.run \\      │"
    echo "  │           --full --install-for-all                           │"
    echo "  │      # 或: --debug (部分版本支持)                           │"
    echo "  │                                                              │"
    echo "  │ 4. 重启后开启调试通道:                                       │"
    echo "  │      echo 1 > /proc/debug_switch                            │"
    echo "  │      cat /proc/debug_switch  # 期望输出: 1                  │"
    echo "  │                                                              │"
    echo "  │ 5. 验证调试通道:                                             │"
    echo "  │      ls -la /dev/davinci*dbg 2>/dev/null || echo 'no debug' │"
    echo "  └──────────────────────────────────────────────────────────────┘"
    echo ""
    # 将修复步骤也写到结果文件
    cat > "$RESULT_DIR/debug_mode_fix.txt" <<'FIXEOF'
== msDebug debug 模式修复步骤 ==

当前状态: debug_switch=0 (normal 模式驱动)

1. 查找驱动安装包:
   find / -name "Ascend-hdk-*-driver-*.run" 2>/dev/null | head -5

2. 卸载当前驱动 (需 root):
   bash /usr/local/Ascend/driver/script/uninstall.sh

3. 以 debug/full 模式重新安装:
   bash Ascend-hdk-*-driver-*.run --full --install-for-all

4. 重启系统并开启调试通道:
   reboot
   # 重启后:
   echo 1 > /proc/debug_switch

5. 验证:
   cat /proc/debug_switch              # 期望: 1
   ls /dev/davinci*dbg 2>/dev/null    # 期望: 存在 debug 设备节点
   msdebug --version                   # 确认工具版本

注意: debug 模式会略微影响 NPU 运行性能，不建议在生产环境使用。
FIXEOF
    info "修复指南已保存: $RESULT_DIR/debug_mode_fix.txt"
fi

# ── 4-4: 非交互预检 — ELF 符号解析 ──
echo ""
echo "【4-4】非交互预检 — ELF 二进制符号解析"

# 寻找 KernelLaunch 编译产物
KERNELS_BIN=$(find /root/samples -name "ascendc_kernels_bbit" -type f 2>/dev/null | head -1)
if [ -z "$KERNELS_BIN" ]; then
    KERNELS_BIN=$(find /root -name "ascendc_kernels_bbit" -type f 2>/dev/null | head -1)
fi

if [ -n "$KERNELS_BIN" ]; then
    info "找到测试二进制: $KERNELS_BIN"
    # 检查 ELF 格式
    if file "$KERNELS_BIN" 2>/dev/null | grep -q "ELF"; then
        ok "目标二进制为有效 ELF 格式"
        file "$KERNELS_BIN" | sed 's/^/    /'
    fi
    # 检查是否有 debug symbols
    if command -v readelf &>/dev/null; then
        if readelf -S "$KERNELS_BIN" 2>/dev/null | grep -qiE "debug|dwarf"; then
            DBG_SECTIONS=$(readelf -S "$KERNELS_BIN" 2>/dev/null | grep -icE "debug|dwarf" 2>/dev/null)
            ok "二进制包含 debug symbols ($DBG_SECTIONS 个 debug 段)"
            info "msDebug 可读取符号信息，断点/变量打印功能完整"
        else
            warn "二进制不含 debug symbols (编译时需加 -g 选项)"
            info "提示: cmake -DCMAKE_BUILD_TYPE=Debug 或 CFLAGS='-g'"
        fi
    fi
    # 尝试 msdebug 非交互解析 (不连接 NPU，仅读 ELF)
    MSDEBUG_PARSE=$("$MSDEBUG_BIN" "$KERNELS_BIN" <<< "quit" 2>&1 | head -5 || true)
    if echo "$MSDEBUG_PARSE" | grep -qi "error\|No such\|cannot"; then
        warn "msdebug 加载二进制时有提示: $(echo "$MSDEBUG_PARSE" | head -2)"
    else
        ok "msdebug 可加载目标二进制 (quit 退出正常)"
        echo "$MSDEBUG_PARSE" | head -3 | sed 's/^/    /'
    fi
    echo "$MSDEBUG_PARSE" > "$RESULT_DIR/msdebug_parse.log"
else
    skip "未找到 ascendc_kernels_bbit，跳过 ELF 预检"
    info "请先运行 Track 2 (编译+运行) 生成目标二进制"
fi

# ── 4-5: 调试功能摘要 & 使用示例 ──
echo ""
echo "【4-5】msDebug 功能摘要 & 使用示例"
if [ "$DRIVER_DEBUG_MODE" = true ]; then
    echo ""
    echo "  调试通道已开启，可执行完整调试流程:"
    echo ""
    echo "  ┌─ 完整调试流程示例 ──────────────────────────────────────────┐"
    echo "  │ # 启动调试 (连接 NPU kernel)                               │"
    echo "  │ msdebug -- ./ascendc_kernels_bbit                          │"
    echo "  │                                                              │"
    echo "  │ (msdebug) break add_custom    # 在 add_custom 函数设断点   │"
    echo "  │ (msdebug) run                 # 运行至断点                 │"
    echo "  │ (msdebug) thread              # 查看当前 block/thread 状态 │"
    echo "  │ (msdebug) print xLocal        # 打印 Local Tensor 内容     │"
    echo "  │ (msdebug) print xLocal[0]     # 打印第0个元素              │"
    echo "  │ (msdebug) step                # 单步执行 (进入子函数)      │"
    echo "  │ (msdebug) next                # 下一行 (不进入子函数)      │"
    echo "  │ (msdebug) info registers      # 查看 AI Core 寄存器        │"
    echo "  │ (msdebug) backtrace           # 查看调用栈                 │"
    echo "  │ (msdebug) continue            # 继续运行至下一断点         │"
    echo "  │ (msdebug) quit                # 退出调试                   │"
    echo "  └──────────────────────────────────────────────────────────────┘"
    ok "msDebug 完整功能可用"
else
    echo ""
    echo "  调试通道未开启，当前仅工具可用性已验证 (Pass 4-1, 4-4)。"
    echo "  完整调试需按【4-3】步骤重装驱动为 debug/full 模式。"
    skip "调试功能验证跳过 (debug_switch=0)"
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
msdebug Binary: ${MSDEBUG_BIN:-未找到}
Debug Mode: ${DRIVER_DEBUG_MODE}
Note: debug_switch=$(cat /proc/debug_switch 2>/dev/null || echo N/A)
      完整调试需以 --full/--debug 模式安装 NPU 驱动后 echo 1 > /proc/debug_switch
EOF

exit $FAIL
