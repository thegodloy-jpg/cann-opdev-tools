#!/bin/bash
###############################################################################
# 05-msprof-perf.sh — Track 5: msProf 算子性能采集验证
# 用途: 验证 msprof 能否采集算子性能数据
# 命令格式: msprof op --output=<dir> -- <user_program>
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
RESULT_DIR="$WORK_DIR/results/track-5-msprof"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 5: msProf 算子性能采集验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 5-1: 工具版本检查 ──
echo ""
echo "【5-1】msprof 版本 / 帮助"
if msprof --help &>"$RESULT_DIR/help.txt" 2>&1; then
    ok "msprof --help 执行成功"
    head -5 "$RESULT_DIR/help.txt"
else
    fail "msprof --help 执行失败"
fi

# ── 5-2: 准备测试程序 ──
echo ""
echo "【5-2】准备性能测试程序"
TEST_PROG="$RESULT_DIR/test_matmul.py"
cat > "$TEST_PROG" <<'PYEOF'
"""
矩阵乘法性能测试程序, 用于 msProf 采集
"""
import torch
import time

try:
    import torch_npu
    device = "npu:0"
except ImportError:
    device = "cpu"
    print("WARNING: torch_npu not available, running on CPU")

# 预热
print(f"Device: {device}")
a = torch.randn(1024, 1024, dtype=torch.float16, device=device)
b = torch.randn(1024, 1024, dtype=torch.float16, device=device)
c = torch.matmul(a, b)

# 多次执行
start = time.time()
for i in range(10):
    c = torch.matmul(a, b)

if device != "cpu":
    torch.npu.synchronize()

elapsed = time.time() - start
print(f"MatMul 1024x1024 x10: {elapsed*1000:.2f} ms")
print(f"Result shape: {c.shape}, sum: {c.sum().item():.4f}")
print("Performance test completed")
PYEOF
echo "  测试程序: $TEST_PROG"

# ── 5-3: msprof op 性能采集 ──
echo ""
echo "【5-3】msprof op 性能数据采集"
PROF_OUTPUT="$RESULT_DIR/prof_data"
rm -rf "$PROF_OUTPUT"
mkdir -p "$PROF_OUTPUT"

if msprof op \
    --output="$PROF_OUTPUT" \
    -- python3 "$TEST_PROG" \
    2>&1 | tee "$RESULT_DIR/msprof_stdout.log"; then
    ok "msprof op 执行完成"
    
    # 检查输出文件
    PROF_FILES=$(find "$PROF_OUTPUT" -type f 2>/dev/null | wc -l)
    if [ "$PROF_FILES" -gt 0 ]; then
        ok "性能数据文件: ${PROF_FILES} 个"
        echo "  文件列表:"
        find "$PROF_OUTPUT" -type f | head -20 | sed 's/^/      /'
    else
        echo "  ⚠️ 未生成性能数据文件"
    fi
else
    fail "msprof op 执行失败"
fi

# ── 5-4: 检查性能数据格式 ──
echo ""
echo "【5-4】性能数据格式检查"
# 查找 timeline 或 summary 文件
TIMELINE=$(find "$PROF_OUTPUT" -name "*timeline*" -o -name "*summary*" -o -name "*.json" -o -name "*.csv" 2>/dev/null | head -5)
if [ -n "$TIMELINE" ]; then
    ok "找到性能数据文件"
    echo "$TIMELINE" | sed 's/^/      /'
    # 显示第一个文件的前几行
    FIRST_FILE=$(echo "$TIMELINE" | head -1)
    echo "  内容预览 ($FIRST_FILE):"
    head -5 "$FIRST_FILE" 2>/dev/null | sed 's/^/      /' || echo "      (二进制文件)"
else
    echo "  ⚠️ 未找到 timeline/summary 文件"
fi

# ── 5-5: msprof 其他子命令检查 ──
echo ""
echo "【5-5】msprof 子命令检查"
for subcmd in op; do
    if msprof "$subcmd" --help &>/dev/null 2>&1; then
        ok "msprof $subcmd 子命令可用"
    else
        fail "msprof $subcmd 子命令不可用"
    fi
done

echo ""
echo "  📋 可视化说明:"
echo "    性能数据可通过 MindStudio Insight 工具查看:"
echo "    - Roofline 分析图"
echo "    - 通算流水图 (Pipeline)"
echo "    - 指令流水图"
echo "    - Cache 热力图"
echo "    - Memory/MemoryL0/MemoryUB 带宽"

# ── 5-6: MTE3 Wait 优化分析 ──
echo ""
echo "【5-6】MTE3 Wait 优化分析 (AddCustom 性能调优)"
echo ""
echo "  ■ 当前基线指标 (tileNum=1, BUFFER_NUM=2):"
echo "    Vec 利用率  : ~7.5%   (计算密度低，属正常)"
echo "    MTE3 Wait   : ~18.1%  (DMA写GM等待，可优化)"
echo ""
echo "  ■ 根因分析:"
echo "    TPipe 双缓冲(BUFFER_NUM=2)可让 CopyIn(n+1) 掩盖 Compute(n)，"
echo "    但 CopyOut(n) 的 MTE3 需要下一个 CopyIn 的 MTE2 来掩盖。"
echo "    当 tileNum 过小时，每个 tile 的 CopyIn 窗口短，"
echo "    CopyOut 的写GM操作无法被充分掩盖，导致 MTE3 Wait 偏高 (15~21%)。"
echo "    此外 8 Block 同时写 DDR 带宽竞争也会加剧等待。"
echo ""
echo "  ■ 优化方案 1 — 增大 tileNum (推荐优先尝试):"
echo ""
echo "    原理: tileNum↑ → tileLength↓ → 单次 CopyIn/CopyOut 量减少"
echo "          → 流水切换更频繁 → MTE3 等待窗口被下一 tile 的 MTE2 掩盖"
echo ""
echo "    UB 容量约束 (910B2C UB=256KB):"
echo "      tileLength * sizeof(fp16) * 3队列 * BUFFER_NUM ≤ 256*1024"
echo "      tileLength * 2 * 3 * 2 ≤ 262144  →  tileLength ≤ 21845"
echo ""

# 打印不同 tileNum 对应的 tileLength 和 UB 占用
echo "  ┌──────────┬─────────────┬──────────┬─────────────────────────┐"
echo "  │ tileNum  │ tileLength  │ UB 占用  │ 预期 MTE3 Wait          │"
echo "  ├──────────┼─────────────┼──────────┼─────────────────────────┤"
# blockLength = 2048 (totalLength=16384 / blockNum=8)
# tileLength  = blockLength / tileNum / BUFFER_NUM = 2048 / tileNum / 2
DATA=(
    "1    1024    12KB    ~18%  (当前基线)"
    "2     512     6KB    ~14%  (轻度改善)"
    "4     256     3KB    ~10%  (推荐)"
    "8     128   1.5KB     ~7%  (推荐)"
    "16     64   768B      ~5%  (激进，需验证精度)"
)
for row in "${DATA[@]}"; do
    IFS=' ' read -r tilenum tilelen ub pred rest <<< "$row"
    printf "  │ %-8s │ %-11s │ %-8s │ %-23s │\n" "$tilenum" "$tilelen" "$ub" "$pred $rest"
done
echo "  └──────────┴─────────────┴──────────┴─────────────────────────┘"
echo ""
echo "  ■ 修改方式 (host 侧调用参数):"
echo "    在 KernelLaunch 的 main.cpp 中，将 tileNum 参数从 1 修改为 8:"
echo ""
echo "    // before"
echo "    uint32_t tileNum = 1;"
echo "    AddKernelLaunch<<<8, nullptr, stream>>>(x, y, z, totalLength, tileNum);"
echo ""
echo "    // after (推荐)"
echo "    uint32_t tileNum = 8;"
echo "    AddKernelLaunch<<<8, nullptr, stream>>>(x, y, z, totalLength, tileNum);"
echo ""
echo "  ■ 优化方案 2 — 确认 BUFFER_NUM=2 (双缓冲已启用):"
echo "    当前 BUFFER_NUM=2 已开启双缓冲，这是基础优化，一般无需修改。"
echo "    如需极致性能可尝试 BUFFER_NUM=4，但需要更多 UB 空间。"
echo ""
echo "  ■ 优化方案 3 — 减少 block 间 DDR 竞争:"
echo "    使用 SetAtomicAdd 或调整 block 间写入 offset 时序，"
echo "    避免多 block 同一时刻写相邻 GM 地址（cache line 竞争）。"
echo ""
echo "  ■ 验证优化效果:"
echo "    修改 tileNum 后重新编译并用 msprof 采集:"
echo "    bash run.sh -r npu -v Ascend910B2"
echo "    msprof op --output=./prof_tilenum8 --application=./ascendc_kernels_bbit"
echo "    # 对比 PipeUtilization.csv 中 MTE3 wait 列前后变化"

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 5 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

cat > "$RESULT_DIR/summary.txt" <<EOF
Track 5: msProf 算子性能采集验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
PASS: $PASS
FAIL: $FAIL
Prof Data: $PROF_OUTPUT
EOF

exit $FAIL
