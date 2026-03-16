#!/bin/bash
###############################################################################
# 01-msopgen-create.sh — Track 1: msOpGen 算子工程创建验证
# 用途: 验证 msopgen 能否正常创建、编译 Ascend C 算子工程
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
OPS_DIR="$WORK_DIR/ops/add_custom"
RESULT_DIR="$WORK_DIR/results/track-1-msopgen"

# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh 2>/dev/null || true

PASS=0
FAIL=0

ok()   { echo "  ✅ [PASS] $1"; ((PASS++)); }
fail() { echo "  ❌ [FAIL] $1"; ((FAIL++)); }

echo "============================================"
echo " Track 1: msOpGen 算子工程创建验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

mkdir -p "$RESULT_DIR"

# ── 1-1: 工具版本检查 ──
echo ""
echo "【1-1】msopgen 版本检查"
if msopgen --help &>"$RESULT_DIR/help.txt"; then
    ok "msopgen --help 执行成功"
    head -5 "$RESULT_DIR/help.txt"
else
    fail "msopgen --help 执行失败"
fi

# ── 1-2: 获取 SoC 版本 ──
echo ""
echo "【1-2】SoC 版本检测"
SOC_VERSION=""
# 尝试从 npu-smi 获取
if command -v npu-smi &>/dev/null; then
    # 典型输出含 "910B2" 等
    SOC_VERSION=$(npu-smi info 2>/dev/null | grep -oP 'Ascend\s*\K\S+' | head -1 || echo "")
fi
# 如果识别不到，用默认值
if [ -z "$SOC_VERSION" ]; then
    SOC_VERSION="Ascend910B2"
    echo "  ⚠️ 未自动检测到 SoC，使用默认值: $SOC_VERSION"
else
    echo "  检测到 SoC: $SOC_VERSION"
fi
COMPUTE_UNIT="ai_core-${SOC_VERSION}"

# ── 1-3: 创建 AddCustom 算子工程 ──
echo ""
echo "【1-3】创建 AddCustom 算子工程"
GEN_OUT="$RESULT_DIR/AddCustom"
rm -rf "$GEN_OUT"

if msopgen gen \
    -i "$OPS_DIR/add_custom.json" \
    -f pytorch \
    -c "$COMPUTE_UNIT" \
    -lan cpp \
    -out "$GEN_OUT" \
    2>&1 | tee "$RESULT_DIR/gen.log"; then
    
    # 验证目录结构
    if [ -d "$GEN_OUT" ]; then
        ok "工程目录已生成: $GEN_OUT"
        echo "  目录结构:"
        find "$GEN_OUT" -type f | head -20 | sed 's/^/      /'
    else
        fail "工程目录未生成"
    fi
else
    fail "msopgen gen 执行失败"
fi

# ── 1-4: 检查关键文件 ──
echo ""
echo "【1-4】关键文件检查"
KEY_FILES=("CMakeLists.txt" "build.sh")
for kf in "${KEY_FILES[@]}"; do
    FOUND=$(find "$GEN_OUT" -name "$kf" -type f 2>/dev/null | head -1)
    if [ -n "$FOUND" ]; then
        ok "$kf 存在: $FOUND"
    else
        fail "$kf 不存在"
    fi
done

# ── 1-5: 编译算子 (如果 build.sh 存在) ──
echo ""
echo "【1-5】编译算子工程"
BUILD_SH=$(find "$GEN_OUT" -name "build.sh" -type f 2>/dev/null | head -1)
if [ -n "$BUILD_SH" ]; then
    BUILD_DIR=$(dirname "$BUILD_SH")
    cd "$BUILD_DIR"
    if bash build.sh 2>&1 | tee "$RESULT_DIR/build.log"; then
        ok "编译执行完成"
        # 检查产物
        BUILD_OUT=$(find "$BUILD_DIR" -name "*.so" -o -name "*.o" 2>/dev/null | head -5)
        if [ -n "$BUILD_OUT" ]; then
            ok "编译产物存在:"
            echo "$BUILD_OUT" | sed 's/^/      /'
        else
            echo "  ⚠️ 未找到 .so/.o 编译产物 (可能需要手动开发 kernel 代码)"
        fi
    else
        fail "编译失败 (可能需要先完成 kernel 开发)"
    fi
    cd "$WORK_DIR"
else
    echo "  ⚠️ build.sh 不存在, 跳过编译"
fi

# ── 汇总 ──
echo ""
echo "============================================"
echo " Track 1 结果: ✅PASS=$PASS ❌FAIL=$FAIL"
echo "============================================"

# 保存结果
cat > "$RESULT_DIR/summary.txt" <<EOF
Track 1: msOpGen 算子工程创建验证
Date: $(date '+%Y-%m-%d %H:%M:%S')
SoC: $SOC_VERSION
PASS: $PASS
FAIL: $FAIL
EOF

exit $FAIL
