# SVD 融合算子 — 细粒度操作指南

> **版本**: 通用版（变量占位，机器信息后替换）
> **目标**: 从登录机器到完成全部数据采集的完整命令序列
> **适用**: CANN 8.x/9.x + Ascend 910B 系列

---

## 变量定义（机器信息后替换）

```bash
# ═══════════════════════════════════════════════════════════════
# 以下变量需根据实际机器环境修改
# ═══════════════════════════════════════════════════════════════
export MACHINE_IP="your.machine.ip"           # 机器 IP
export MACHINE_USER="root"                     # SSH 用户名
export MACHINE_PORT="22"                       # SSH 端口

export CANN_PATH="/usr/local/Ascend/ascend-toolkit/latest"  # CANN 安装路径
export SOC_VERSION="Ascend910B2"               # 芯片型号: Ascend910B2C/Ascend910B3/Ascend910B4
export WORK_DIR="/root/svd-operator-project"   # 工作目录
export SAMPLES_DIR="/root/samples"             # samples 代码仓路径（如有）

# 算子参数
export D_IN=4096                               # 输入维度
export D_OUT=4096                              # 输出维度
export RANK=64                                 # SVD 分解秩
export BATCH=1                                 # batch size
```

---

## 0. 环境准备

### 0.1 登录机器

```bash
# 从本地终端登录
ssh -p ${MACHINE_PORT} ${MACHINE_USER}@${MACHINE_IP}
```

### 0.2 加载 CANN 环境变量

```bash
# 方式 1: 使用 set_env.sh
source ${CANN_PATH}/../set_env.sh

# 方式 2: 如果上述不存在，使用 latest/bin/setenv.bash
source ${CANN_PATH}/bin/setenv.bash

# 验证环境加载成功
echo "ASCEND_HOME_PATH=${ASCEND_HOME_PATH}"
```

### 0.3 检查 NPU 状态

```bash
# 检查 NPU 可见性
npu-smi info

# 预期输出示例:
# +------------------------------------------------------------------------------------------------+
# | npu-smi 24.1.rc2                   Version: 24.1.rc2                                           |
# +------------------------------------------------------------------------------------------------+
# | NPU   Name      Health    Power(W)    Temp(C)    Hugepages-Usage(page) | Bus-Id       |
# | ...                                                                                            |
# +------------------------------------------------------------------------------------------------+

# 获取 SoC 版本
npu-smi info | grep -oP 'Ascend\s*\K\S+' | head -1
```

### 0.4 检查工具可用性

```bash
# 批量检查 7 大工具
for tool in msopgen msopst mssanitizer msdebug msprof op_ut_run msleaks; do
    if command -v $tool &>/dev/null; then
        echo "✅ $tool: $(which $tool)"
    else
        echo "❌ $tool: 未找到"
    fi
done
```

### 0.5 准备工作目录

```bash
# 创建工作目录
mkdir -p ${WORK_DIR}/{ops,scripts,reports,benchmarks}
cd ${WORK_DIR}

# 如果有 Git 仓库，克隆（可选）
# git clone https://github.com/xxx/svd-operator-project.git ${WORK_DIR}
```

---

## 1. Phase 1: 算子工程创建 (msOpGen)

### 1.1 准备算子 JSON 定义文件

```bash
cd ${WORK_DIR}/ops

# 创建算子定义 JSON（纯 JSON，无 markdown 包裹）
cat > svd_fused_linear.json << 'EOF'
[{
    "op": "SvdFusedLinear",
    "language": "cpp",
    "input_desc": [
        {"name": "x",     "param_type": "required", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_a", "param_type": "required", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_b", "param_type": "required", "format": ["ND"], "type": ["float16"]}
    ],
    "output_desc": [
        {"name": "y", "param_type": "required", "format": ["ND"], "type": ["float16"]}
    ]
}]
EOF

# 验证 JSON 格式
python3 -c "import json; json.load(open('svd_fused_linear.json')); print('✅ JSON 格式正确')"
```

### 1.2 执行 msopgen gen 命令

```bash
cd ${WORK_DIR}

# 生成算子工程骨架
msopgen gen \
    -i ${WORK_DIR}/ops/svd_fused_linear.json \
    -f pytorch \
    -c "ai_core-${SOC_VERSION}" \
    -lan cpp \
    -out ${WORK_DIR}/SvdFusedLinear

# 预期输出:
# Generate op project successfully.
```

### 1.3 验证生成的工程结构

```bash
# 显示目录树
find ${WORK_DIR}/SvdFusedLinear -type f | head -30

# 预期结构:
# SvdFusedLinear/
# ├── build.sh
# ├── run.sh
# ├── CMakeLists.txt
# ├── op_host/
# │   ├── svd_fused_linear.cpp          ← host 侧代码（需编写 tiling 逻辑）
# │   └── svd_fused_linear_tiling.h
# ├── op_kernel/
# │   └── svd_fused_linear.cpp          ← kernel 侧代码（需编写核心计算）
# └── ...
```

### 1.4 截图采集 (D-1)

```bash
# 保存工程结构截图
tree ${WORK_DIR}/SvdFusedLinear > ${WORK_DIR}/reports/D1-project-structure.txt 2>/dev/null \
    || find ${WORK_DIR}/SvdFusedLinear -type f > ${WORK_DIR}/reports/D1-project-structure.txt

echo "📸 D-1 采集完成: reports/D1-project-structure.txt"
```

---

## 2. Phase 1: Kernel 代码开发

### 2.1 理解生成的代码骨架

```bash
# 查看 kernel 侧模板
cat ${WORK_DIR}/SvdFusedLinear/op_kernel/svd_fused_linear.cpp

# 查看 host 侧模板
cat ${WORK_DIR}/SvdFusedLinear/op_host/svd_fused_linear.cpp
```

### 2.2 编写融合 Kernel (svd_fused_linear.cpp)

```bash
# 备份原模板
cp ${WORK_DIR}/SvdFusedLinear/op_kernel/svd_fused_linear.cpp \
   ${WORK_DIR}/SvdFusedLinear/op_kernel/svd_fused_linear.cpp.bak

# 编写 Kernel（以下为模板，需根据实际 Ascend C API 调整）
cat > ${WORK_DIR}/SvdFusedLinear/op_kernel/svd_fused_linear.cpp << 'KERNEL_EOF'
/*
 * SvdFusedLinear Kernel
 * 功能: y = B · (A · x)
 * 
 * 数据流:
 *   Step 1: t = A · x   (Cube MatMul, 中间结果 t 保留在 UB/L0C)
 *   Step 2: y = B · t   (Cube MatMul, 从 UB/L0C 读取 t)
 *
 * 关键优化: 中间结果 t 不落 GM，减少一次 GM 写+读
 */

#include "kernel_operator.h"

// ═══════════════════════════════════════════════════════════════
// 编译期常量（后续可通过 tiling 动态传入）
// ═══════════════════════════════════════════════════════════════
constexpr int32_t D_IN = 4096;       // 输入维度
constexpr int32_t D_OUT = 4096;      // 输出维度
constexpr int32_t RANK = 64;         // SVD 分解秩
constexpr int32_t BATCH = 1;         // batch size

constexpr int32_t USE_CORE_NUM = 8;  // 使用的 AI Core 数量
constexpr int32_t BUFFER_NUM = 2;    // 双缓冲

// 每个 Core 处理的 d_out 切片
constexpr int32_t D_OUT_PER_CORE = D_OUT / USE_CORE_NUM;

// Tile 参数（沿 rank 维度分块）
constexpr int32_t TILE_RANK = 16;    // 每次处理的 rank 块大小
constexpr int32_t TILE_NUM = RANK / TILE_RANK;

class KernelSvdFusedLinear {
public:
    __aicore__ inline KernelSvdFusedLinear() {}

    __aicore__ inline void Init(GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y) {
        // 获取当前 Core 索引
        int32_t blockIdx = AscendC::GetBlockIdx();
        
        // 设置 Global Memory Buffer
        // x: [d_in, batch] — 所有 Core 读取同一份 x
        xGm.SetGlobalBuffer((__gm__ half *)x, D_IN * BATCH);
        
        // mat_a: [rank, d_in] — 所有 Core 读取同一份 A
        matAGm.SetGlobalBuffer((__gm__ half *)mat_a, RANK * D_IN);
        
        // mat_b: [d_out, rank] — 每个 Core 读取自己负责的 d_out 切片
        matBGm.SetGlobalBuffer((__gm__ half *)mat_b + blockIdx * D_OUT_PER_CORE * RANK, 
                               D_OUT_PER_CORE * RANK);
        
        // y: [d_out, batch] — 每个 Core 写入自己负责的 d_out 切片
        yGm.SetGlobalBuffer((__gm__ half *)y + blockIdx * D_OUT_PER_CORE * BATCH, 
                            D_OUT_PER_CORE * BATCH);
        
        // 初始化 TPipe 队列
        // 输入队列: x, A, B
        pipe.InitBuffer(inQueueX, BUFFER_NUM, D_IN * BATCH * sizeof(half));
        pipe.InitBuffer(inQueueA, BUFFER_NUM, TILE_RANK * D_IN * sizeof(half));
        pipe.InitBuffer(inQueueB, BUFFER_NUM, D_OUT_PER_CORE * TILE_RANK * sizeof(half));
        
        // 中间结果队列: t = A·x (保留在 UB，不落 GM)
        pipe.InitBuffer(midQueueT, BUFFER_NUM, TILE_RANK * BATCH * sizeof(half));
        
        // 输出队列: y
        pipe.InitBuffer(outQueueY, BUFFER_NUM, D_OUT_PER_CORE * BATCH * sizeof(half));
    }

    __aicore__ inline void Process() {
        // Step 0: 加载 x（只需加载一次）
        CopyInX();
        
        // Step 1 & 2: 分 tile 处理
        for (int32_t tileIdx = 0; tileIdx < TILE_NUM; tileIdx++) {
            // Step 1.1: 加载 A 的当前 tile
            CopyInA(tileIdx);
            
            // Step 1.2: 计算 t_tile = A_tile · x (结果暂存 UB)
            ComputeT(tileIdx);
            
            // Step 1.3: 加载 B 的当前 tile
            CopyInB(tileIdx);
            
            // Step 2: 累加 y += B_tile · t_tile
            ComputeY(tileIdx);
        }
        
        // Step 3: 写回 y
        CopyOutY();
    }

private:
    // ─── CopyIn 阶段 ───
    __aicore__ inline void CopyInX() {
        AscendC::LocalTensor<half> xLocal = inQueueX.AllocTensor<half>();
        AscendC::DataCopy(xLocal, xGm, D_IN * BATCH);
        inQueueX.EnQue(xLocal);
    }

    __aicore__ inline void CopyInA(int32_t tileIdx) {
        AscendC::LocalTensor<half> aLocal = inQueueA.AllocTensor<half>();
        // A 的当前 tile: [TILE_RANK, D_IN]
        AscendC::DataCopy(aLocal, matAGm[tileIdx * TILE_RANK * D_IN], TILE_RANK * D_IN);
        inQueueA.EnQue(aLocal);
    }

    __aicore__ inline void CopyInB(int32_t tileIdx) {
        AscendC::LocalTensor<half> bLocal = inQueueB.AllocTensor<half>();
        // B 的当前 tile: [D_OUT_PER_CORE, TILE_RANK]
        // 注意: B 存储为 [d_out, rank]，需要按 rank 维度分块
        AscendC::DataCopy(bLocal, matBGm[tileIdx * TILE_RANK], D_OUT_PER_CORE * TILE_RANK);
        inQueueB.EnQue(bLocal);
    }

    // ─── Compute 阶段 ───
    __aicore__ inline void ComputeT(int32_t tileIdx) {
        AscendC::LocalTensor<half> xLocal = inQueueX.DeQue<half>();
        AscendC::LocalTensor<half> aLocal = inQueueA.DeQue<half>();
        AscendC::LocalTensor<half> tLocal = midQueueT.AllocTensor<half>();
        
        // t_tile = A_tile · x
        // MatMul: [TILE_RANK, D_IN] × [D_IN, BATCH] → [TILE_RANK, BATCH]
        // TODO: 使用 AscendC::Mmad 或 AscendC::MatMul API
        // AscendC::Mmad(tLocal, aLocal, xLocal, ...);
        
        // 占位: 简化版（实际需要调用 Cube 指令）
        for (int32_t i = 0; i < TILE_RANK * BATCH; i++) {
            tLocal.SetValue(i, half(0.0f));
        }
        
        midQueueT.EnQue(tLocal);
        inQueueX.EnQue(xLocal);  // x 还需要用于下一个 tile，重新入队
        inQueueA.FreeTensor(aLocal);
    }

    __aicore__ inline void ComputeY(int32_t tileIdx) {
        AscendC::LocalTensor<half> tLocal = midQueueT.DeQue<half>();
        AscendC::LocalTensor<half> bLocal = inQueueB.DeQue<half>();
        AscendC::LocalTensor<half> yLocal;
        
        if (tileIdx == 0) {
            yLocal = outQueueY.AllocTensor<half>();
            // 初始化为 0
            for (int32_t i = 0; i < D_OUT_PER_CORE * BATCH; i++) {
                yLocal.SetValue(i, half(0.0f));
            }
        } else {
            yLocal = outQueueY.DeQue<half>();
        }
        
        // y += B_tile · t_tile
        // MatMul: [D_OUT_PER_CORE, TILE_RANK] × [TILE_RANK, BATCH] → [D_OUT_PER_CORE, BATCH]
        // TODO: 使用 AscendC::Mmad 累加模式
        
        if (tileIdx == TILE_NUM - 1) {
            // 最后一个 tile，结果入输出队列
            outQueueY.EnQue(yLocal);
        } else {
            outQueueY.EnQue(yLocal);
        }
        
        midQueueT.FreeTensor(tLocal);
        inQueueB.FreeTensor(bLocal);
    }

    // ─── CopyOut 阶段 ───
    __aicore__ inline void CopyOutY() {
        AscendC::LocalTensor<half> yLocal = outQueueY.DeQue<half>();
        AscendC::DataCopy(yGm, yLocal, D_OUT_PER_CORE * BATCH);
        outQueueY.FreeTensor(yLocal);
    }

private:
    AscendC::TPipe pipe;
    
    // 输入队列
    AscendC::TQue<AscendC::TPosition::VECIN, BUFFER_NUM> inQueueX;
    AscendC::TQue<AscendC::TPosition::VECIN, BUFFER_NUM> inQueueA;
    AscendC::TQue<AscendC::TPosition::VECIN, BUFFER_NUM> inQueueB;
    
    // 中间结果队列 (t = A·x，保留在 UB)
    AscendC::TQue<AscendC::TPosition::VECOUT, BUFFER_NUM> midQueueT;
    
    // 输出队列
    AscendC::TQue<AscendC::TPosition::VECOUT, BUFFER_NUM> outQueueY;
    
    // Global Tensor
    AscendC::GlobalTensor<half> xGm;
    AscendC::GlobalTensor<half> matAGm;
    AscendC::GlobalTensor<half> matBGm;
    AscendC::GlobalTensor<half> yGm;
};

// ═══════════════════════════════════════════════════════════════
// Kernel 入口函数
// ═══════════════════════════════════════════════════════════════
extern "C" __global__ __aicore__ void svd_fused_linear(
    GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y) {
    KernelSvdFusedLinear op;
    op.Init(x, mat_a, mat_b, y);
    op.Process();
}

// ═══════════════════════════════════════════════════════════════
// KT 测试入口（CPU 模拟）
// ═══════════════════════════════════════════════════════════════
#ifdef __CCE_KT_TEST__
#include "tikicpulib.h"
extern "C" void svd_fused_linear_do(uint32_t coreDim, void* l2ctrl, void* stream,
                                    uint8_t* x, uint8_t* mat_a, uint8_t* mat_b, uint8_t* y) {
    svd_fused_linear(x, mat_a, mat_b, y);
}
#else
void svd_fused_linear_do(uint32_t blockDim, void *stream, 
                         uint8_t *x, uint8_t *mat_a, uint8_t *mat_b, uint8_t *y) {
    svd_fused_linear<<<blockDim, nullptr, stream>>>(x, mat_a, mat_b, y);
}
#endif
KERNEL_EOF

echo "✅ Kernel 代码已写入: op_kernel/svd_fused_linear.cpp"
echo "⚠️  注意: 当前 MatMul 部分为占位实现，需替换为实际 Cube 指令"
```

### 2.3 编写 Host 侧 Tiling 代码

```bash
# 编写 host 侧 tiling 逻辑（简化版）
cat > ${WORK_DIR}/SvdFusedLinear/op_host/svd_fused_linear_tiling.h << 'TILING_EOF'
#ifndef SVD_FUSED_LINEAR_TILING_H
#define SVD_FUSED_LINEAR_TILING_H

#include <cstdint>

struct SvdFusedLinearTilingData {
    uint32_t d_in;
    uint32_t d_out;
    uint32_t rank;
    uint32_t batch;
    uint32_t tileRank;
    uint32_t useCoreNum;
};

#endif
TILING_EOF

echo "✅ Tiling header 已写入"
```

### 2.4 截图采集 (D-2)

```bash
# 保存 Kernel 代码片段
head -80 ${WORK_DIR}/SvdFusedLinear/op_kernel/svd_fused_linear.cpp \
    > ${WORK_DIR}/reports/D2-kernel-snippet.txt

echo "📸 D-2 采集完成: reports/D2-kernel-snippet.txt"
```

---

## 3. Phase 1: 编译 + 精度验证

### 3.1 编译算子

```bash
cd ${WORK_DIR}/SvdFusedLinear

# 方式 1: 使用 build.sh
bash build.sh

# 方式 2: 使用 run.sh（编译+运行）
bash run.sh -r npu -v ${SOC_VERSION}

# 预期输出:
# [100%] Built target svd_fused_linear
# 或
# test pass!
```

### 3.2 生成 PyTorch fp32 Golden

```bash
# 创建 golden 生成脚本
cat > ${WORK_DIR}/scripts/gen_golden.py << 'PYEOF'
"""
生成 SVD 融合算子的 PyTorch fp32 golden 数据
用于精度对比验证
"""
import torch
import numpy as np
import os

# 参数（与 Kernel 一致）
D_IN = 4096
D_OUT = 4096
RANK = 64
BATCH = 1

SAVE_DIR = os.environ.get("WORK_DIR", "/root/svd-operator-project") + "/reports"

def main():
    torch.manual_seed(42)
    
    # 生成输入数据
    x = torch.randn(D_IN, BATCH, dtype=torch.float32)
    mat_a = torch.randn(RANK, D_IN, dtype=torch.float32)
    mat_b = torch.randn(D_OUT, RANK, dtype=torch.float32)
    
    # 计算 golden: y = B · (A · x)
    t = torch.matmul(mat_a, x)      # [RANK, BATCH]
    y_golden = torch.matmul(mat_b, t)  # [D_OUT, BATCH]
    
    # 保存为 fp16（与算子一致）
    os.makedirs(SAVE_DIR, exist_ok=True)
    
    np.save(f"{SAVE_DIR}/input_x.npy", x.numpy().astype(np.float16))
    np.save(f"{SAVE_DIR}/input_mat_a.npy", mat_a.numpy().astype(np.float16))
    np.save(f"{SAVE_DIR}/input_mat_b.npy", mat_b.numpy().astype(np.float16))
    np.save(f"{SAVE_DIR}/golden_y.npy", y_golden.numpy().astype(np.float16))
    
    print(f"✅ Golden 数据已保存到 {SAVE_DIR}/")
    print(f"   x: {x.shape}, mat_a: {mat_a.shape}, mat_b: {mat_b.shape}")
    print(f"   y_golden: {y_golden.shape}, sum: {y_golden.sum().item():.4f}")

if __name__ == "__main__":
    main()
PYEOF

# 运行 golden 生成
python3 ${WORK_DIR}/scripts/gen_golden.py
```

### 3.3 运行精度验证

```bash
# 创建精度验证脚本
cat > ${WORK_DIR}/scripts/verify_accuracy.py << 'PYEOF'
"""
对比 NPU 算子输出与 PyTorch golden 的精度
"""
import numpy as np
import os

SAVE_DIR = os.environ.get("WORK_DIR", "/root/svd-operator-project") + "/reports"

def main():
    # 加载 golden
    y_golden = np.load(f"{SAVE_DIR}/golden_y.npy")
    
    # 加载 NPU 输出（需要算子运行后生成）
    npu_output_path = f"{SAVE_DIR}/npu_output_y.npy"
    if not os.path.exists(npu_output_path):
        print(f"⚠️ NPU 输出文件不存在: {npu_output_path}")
        print("   请先运行算子并保存输出")
        return
    
    y_npu = np.load(npu_output_path)
    
    # 计算误差
    abs_diff = np.abs(y_golden.astype(np.float32) - y_npu.astype(np.float32))
    rel_diff = abs_diff / (np.abs(y_golden.astype(np.float32)) + 1e-8)
    
    max_abs_err = np.max(abs_diff)
    max_rel_err = np.max(rel_diff)
    mean_abs_err = np.mean(abs_diff)
    mean_rel_err = np.mean(rel_diff)
    
    # 统计超过阈值的比例
    threshold = 0.001  # 0.1%
    error_ratio = np.sum(rel_diff > threshold) / rel_diff.size
    
    print("═" * 50)
    print("精度验证结果")
    print("═" * 50)
    print(f"Max Absolute Error: {max_abs_err:.6f}")
    print(f"Max Relative Error: {max_rel_err:.6f} ({max_rel_err*100:.4f}%)")
    print(f"Mean Absolute Error: {mean_abs_err:.6f}")
    print(f"Mean Relative Error: {mean_rel_err:.6f} ({mean_rel_err*100:.4f}%)")
    print(f"Error Ratio (>{threshold*100}%): {error_ratio*100:.4f}%")
    print("═" * 50)
    
    if error_ratio < 0.01:  # 误差超过阈值的比例 < 1%
        print("✅ 精度验证 PASS")
    else:
        print("❌ 精度验证 FAIL")
    
    # 保存验证报告
    with open(f"{SAVE_DIR}/D4-accuracy-report.txt", "w") as f:
        f.write(f"Max Absolute Error: {max_abs_err:.6f}\n")
        f.write(f"Max Relative Error: {max_rel_err:.6f}\n")
        f.write(f"Mean Absolute Error: {mean_abs_err:.6f}\n")
        f.write(f"Mean Relative Error: {mean_rel_err:.6f}\n")
        f.write(f"Error Ratio (>{threshold*100}%): {error_ratio*100:.4f}%\n")
    
    print(f"📸 D-4 采集完成: reports/D4-accuracy-report.txt")

if __name__ == "__main__":
    main()
PYEOF
```

### 3.4 截图采集 (D-3, D-4)

```bash
# D-3: 编译输出日志
bash ${WORK_DIR}/SvdFusedLinear/build.sh 2>&1 | tee ${WORK_DIR}/reports/D3-build-log.txt
echo "📸 D-3 采集完成: reports/D3-build-log.txt"

# D-4: 精度验证（需先运行算子）
python3 ${WORK_DIR}/scripts/verify_accuracy.py
```

---

## 4. Phase 2: msSanitizer 检测

### 4.1 memcheck 模式

```bash
cd ${WORK_DIR}/SvdFusedLinear

# 找到编译产物
BINARY_PATH=$(find . -name "*_bbit" -o -name "*.so" | head -1)
echo "检测目标: $BINARY_PATH"

# memcheck: 内存越界/非法访问检测
mssanitizer -t memcheck \
    --log-file=${WORK_DIR}/reports/D5-memcheck.log \
    -- $BINARY_PATH

echo "📸 memcheck 结果: reports/D5-memcheck.log"
```

### 4.2 racecheck 模式

```bash
# racecheck: 数据竞争检测
mssanitizer -t racecheck \
    --log-file=${WORK_DIR}/reports/D5-racecheck.log \
    -- $BINARY_PATH

echo "📸 racecheck 结果: reports/D5-racecheck.log"
```

### 4.3 initcheck 模式

```bash
# initcheck: 未初始化内存检测
mssanitizer -t initcheck \
    --log-file=${WORK_DIR}/reports/D5-initcheck.log \
    -- $BINARY_PATH

echo "📸 initcheck 结果: reports/D5-initcheck.log"
```

### 4.4 结果汇总

```bash
# 汇总三种模式的检测结果
cat > ${WORK_DIR}/reports/D5-sanitizer-summary.txt << EOF
msSanitizer 检测汇总
=====================
日期: $(date '+%Y-%m-%d %H:%M:%S')
目标: $BINARY_PATH

memcheck (内存错误):
$(grep -c "ERROR\|Warning" ${WORK_DIR}/reports/D5-memcheck.log 2>/dev/null || echo "0") 个问题

racecheck (数据竞争):
$(grep -c "ERROR\|Warning" ${WORK_DIR}/reports/D5-racecheck.log 2>/dev/null || echo "0") 个问题

initcheck (未初始化):
$(grep -c "ERROR\|Warning" ${WORK_DIR}/reports/D5-initcheck.log 2>/dev/null || echo "0") 个问题
EOF

cat ${WORK_DIR}/reports/D5-sanitizer-summary.txt
echo "📸 D-5 采集完成"
```

---

## 5. Phase 2: msOpST 系统化测试

### 5.1 生成测试用例定义

```bash
cd ${WORK_DIR}

# 创建测试用例目录
mkdir -p ${WORK_DIR}/msopst_testcase

# 生成测试用例定义
msopst create \
    -i ${WORK_DIR}/ops/svd_fused_linear.json \
    -out ${WORK_DIR}/msopst_testcase

# 查看生成的文件
ls -la ${WORK_DIR}/msopst_testcase/
```

### 5.2 执行多 Shape 测试

```bash
# 找到生成的测试配置
TC_FILE=$(find ${WORK_DIR}/msopst_testcase -name "*.json" | head -1)

# 运行 ST 测试
msopst run \
    -i "$TC_FILE" \
    -soc ${SOC_VERSION} \
    2>&1 | tee ${WORK_DIR}/reports/D6-msopst-run.log

echo "📸 D-6 采集完成: reports/D6-msopst-run.log"
```

### 5.3 自定义多 Shape 测试（手动扩展）

```bash
# 创建多 Shape 测试配置
cat > ${WORK_DIR}/msopst_testcase/multi_shape_test.json << 'EOF'
{
    "op": "SvdFusedLinear",
    "test_cases": [
        {"x": [4096, 1], "mat_a": [4, 4096], "mat_b": [4096, 4], "y": [4096, 1]},
        {"x": [4096, 1], "mat_a": [8, 4096], "mat_b": [4096, 8], "y": [4096, 1]},
        {"x": [4096, 1], "mat_a": [16, 4096], "mat_b": [4096, 16], "y": [4096, 1]},
        {"x": [4096, 1], "mat_a": [32, 4096], "mat_b": [4096, 32], "y": [4096, 1]},
        {"x": [4096, 1], "mat_a": [64, 4096], "mat_b": [4096, 64], "y": [4096, 1]},
        {"x": [4096, 4], "mat_a": [16, 4096], "mat_b": [4096, 16], "y": [4096, 4]},
        {"x": [4096, 1], "mat_a": [16, 5120], "mat_b": [5120, 16], "y": [5120, 1]},
        {"x": [11008, 1], "mat_a": [16, 4096], "mat_b": [4096, 16], "y": [4096, 1]}
    ]
}
EOF
```

---

## 6. Phase 2: msProf 性能采集

### 6.1 首次 Profiling

```bash
cd ${WORK_DIR}/SvdFusedLinear

# 创建 Profiling 输出目录
PROF_OUTPUT=${WORK_DIR}/reports/prof_data
rm -rf $PROF_OUTPUT
mkdir -p $PROF_OUTPUT

# 运行 msProf
msprof op \
    --output=$PROF_OUTPUT \
    --application=$BINARY_PATH \
    2>&1 | tee ${WORK_DIR}/reports/D7-msprof-stdout.log

echo "📸 Profiling 数据目录: $PROF_OUTPUT"
```

### 6.2 解读关键 CSV 文件

```bash
# 查找生成的 CSV 文件
find $PROF_OUTPUT -name "*.csv" -o -name "*.json" | head -20

# 关键文件说明:
# - OpBasicInfo.csv: 算子基本信息（耗时、Cycles）
# - PipeUtilization.csv: 流水线利用率（Cube%/Vec%/MTE Wait%）
# - ArithmeticUtilization.csv: 算力利用率
# - Memory.csv: GM 带宽

# 提取关键指标
echo "═══ OpBasicInfo ═══"
cat $PROF_OUTPUT/*/OpBasicInfo*.csv 2>/dev/null | head -10

echo "═══ PipeUtilization ═══"
cat $PROF_OUTPUT/*/PipeUtilization*.csv 2>/dev/null | head -10
```

### 6.3 性能数据汇总

```bash
# 创建性能数据汇总表
cat > ${WORK_DIR}/reports/D7-D10-perf-summary.md << 'EOF'
# msProf 性能数据汇总

## 配置
- Shape: x=[4096,1], mat_a=[64,4096], mat_b=[4096,64], y=[4096,1]
- dtype: fp16
- SoC: ${SOC_VERSION}

## 关键指标

| 指标 | 值 | 说明 |
|------|-----|------|
| 总延迟 (μs) | 待填充 | - |
| 总 Cycles | 待填充 | - |
| Cube 利用率 | 待填充 | 矩阵乘效率 |
| Vec 利用率 | 待填充 | 向量计算效率 |
| MTE2 Wait (读GM) | 待填充 | 数据加载等待 |
| MTE3 Wait (写GM) | 待填充 | 数据写回等待 |
| GM 读带宽 (GB/s) | 待填充 | - |
| GM 写带宽 (GB/s) | 待填充 | - |

## 瓶颈分析
（根据实际数据填充）

EOF

echo "📸 D-7~D-10 模板已创建: reports/D7-D10-perf-summary.md"
echo "⚠️ 请根据 Profiling 结果手动填充数据"
```

---

## 7. Phase 2: 性能调优

### 7.1 调整 Tiling 参数

```bash
# 修改 Kernel 中的 TILE_RANK 参数（示例）
# 原始: constexpr int32_t TILE_RANK = 16;
# 调整为: constexpr int32_t TILE_RANK = 32;

# 重新编译
cd ${WORK_DIR}/SvdFusedLinear
bash build.sh

# 重新 Profiling
PROF_OUTPUT_V2=${WORK_DIR}/reports/prof_data_v2
mkdir -p $PROF_OUTPUT_V2

msprof op \
    --output=$PROF_OUTPUT_V2 \
    --application=$BINARY_PATH
```

### 7.2 优化前后对比

```bash
# 创建对比表模板
cat > ${WORK_DIR}/reports/perf-optimization-compare.md << 'EOF'
# 性能优化对比

## 优化参数
- 优化前: TILE_RANK=16
- 优化后: TILE_RANK=32

## 对比结果

| 指标 | 优化前 | 优化后 | 变化 |
|------|--------|--------|------|
| 总延迟 (μs) | 待填充 | 待填充 | 待计算 |
| Cube 利用率 | 待填充 | 待填充 | 待计算 |
| MTE Wait | 待填充 | 待填充 | 待计算 |

EOF
```

---

## 8. Phase 2: msDebug & op_ut_run

### 8.1 msDebug 使用（如遇调试场景）

```bash
# 检查 debug_switch 状态
cat /proc/debug_switch 2>/dev/null || echo "debug_switch 不存在"

# 启动调试（交互式）
# msdebug -- $BINARY_PATH
# (msdebug) break svd_fused_linear
# (msdebug) run
# (msdebug) print xLocal
# (msdebug) quit

echo "📋 msDebug 为交互式调试器，参考上述命令手动操作"
```

### 8.2 op_ut_run UT 测试

```bash
# 检查 op_ut_run 可用性
OP_UT_RUN=$(which op_ut_run 2>/dev/null || find /usr/local/Ascend -name "op_ut_run" -type f 2>/dev/null | head -1)

if [ -n "$OP_UT_RUN" ]; then
    echo "✅ op_ut_run: $OP_UT_RUN"
    $OP_UT_RUN --help | head -10
    
    # 运行 UT（需要 UT 配置文件）
    # $OP_UT_RUN -i ut_config.json -o ${WORK_DIR}/reports/D12-ut-result/
else
    echo "⚠️ op_ut_run 未找到"
fi
```

---

## 9. Phase 3: 三方性能对比

### 9.1 准备三种实现

```bash
# 需要准备:
# 1. 原始大矩阵 Kernel: y = W · x (单次 MatMul)
# 2. 非融合 SVD: t = A·x 写 GM → y = B·t (两次独立 Kernel)
# 3. 融合 SVD: y = B·(A·x) (本项目实现)

# 创建对比脚本
cat > ${WORK_DIR}/benchmarks/bench_three_way.sh << 'BENCHEOF'
#!/bin/bash
# 三方性能对比脚本

WORK_DIR="${WORK_DIR:-/root/svd-operator-project}"
RESULT_DIR="$WORK_DIR/reports/bench_three_way"
mkdir -p $RESULT_DIR

echo "═══════════════════════════════════════════════"
echo " 三方性能对比: 原始 vs 非融合SVD vs 融合SVD"
echo "═══════════════════════════════════════════════"

# TODO: 替换为实际的三种实现路径
BINARY_ORIGINAL="$WORK_DIR/SvdFusedLinear_original/binary"
BINARY_UNFUSED="$WORK_DIR/SvdFusedLinear_unfused/binary"
BINARY_FUSED="$WORK_DIR/SvdFusedLinear/binary"

for impl in original unfused fused; do
    echo ""
    echo "─── 测试: $impl ───"
    
    PROF_DIR="$RESULT_DIR/prof_$impl"
    mkdir -p $PROF_DIR
    
    case $impl in
        original) BINARY=$BINARY_ORIGINAL ;;
        unfused)  BINARY=$BINARY_UNFUSED ;;
        fused)    BINARY=$BINARY_FUSED ;;
    esac
    
    if [ -f "$BINARY" ]; then
        msprof op --output=$PROF_DIR --application=$BINARY 2>&1 | tee $PROF_DIR/stdout.log
    else
        echo "⚠️ Binary 不存在: $BINARY"
    fi
done

echo ""
echo "📸 D-13 对比数据目录: $RESULT_DIR"
BENCHEOF

chmod +x ${WORK_DIR}/benchmarks/bench_three_way.sh
```

### 9.2 逐 Rank 性能采集

```bash
# 创建不同 rank 的性能采集脚本
cat > ${WORK_DIR}/benchmarks/bench_various_rank.sh << 'BENCHEOF'
#!/bin/bash
# 不同 rank 的性能对比

WORK_DIR="${WORK_DIR:-/root/svd-operator-project}"
RESULT_DIR="$WORK_DIR/reports/bench_various_rank"
mkdir -p $RESULT_DIR

RANKS="4 8 16 32 64 128"

echo "═══════════════════════════════════════════════"
echo " 不同 Rank 性能对比"
echo "═══════════════════════════════════════════════"

for rank in $RANKS; do
    echo ""
    echo "─── rank=$rank ───"
    
    # TODO: 需要支持动态 rank 参数的算子版本
    # 或为每个 rank 编译一个静态版本
    
    PROF_DIR="$RESULT_DIR/prof_rank_$rank"
    mkdir -p $PROF_DIR
    
    # Profiling
    # msprof op --output=$PROF_DIR --application=$BINARY_RANK_$rank
    
    echo "  (待实现: 动态 rank 支持)"
done

echo ""
echo "📸 不同 rank 数据目录: $RESULT_DIR"
BENCHEOF

chmod +x ${WORK_DIR}/benchmarks/bench_various_rank.sh
```

---

## 10. 数据汇总 & PPT 回填

### 10.1 数据汇总检查清单

```bash
# 检查所有 D-xx 数据是否已采集
cat > ${WORK_DIR}/reports/data-checklist.md << 'EOF'
# 数据采集检查清单

| 编号 | 数据内容 | 文件 | 状态 |
|------|---------|------|------|
| D-1 | msOpGen 工程结构 | D1-project-structure.txt | [ ] |
| D-2 | Kernel 代码片段 | D2-kernel-snippet.txt | [ ] |
| D-3 | 编译日志 | D3-build-log.txt | [ ] |
| D-4 | 精度验证报告 | D4-accuracy-report.txt | [ ] |
| D-5 | msSanitizer 结果 | D5-sanitizer-summary.txt | [ ] |
| D-6 | msOpST 测试结果 | D6-msopst-run.log | [ ] |
| D-7 | OpBasicInfo.csv | prof_data/ | [ ] |
| D-8 | PipeUtilization.csv | prof_data/ | [ ] |
| D-9 | ArithmeticUtilization.csv | prof_data/ | [ ] |
| D-10 | Memory.csv | prof_data/ | [ ] |
| D-11 | msDebug 截图 | (手动截图) | [ ] |
| D-12 | op_ut_run 结果 | D12-ut-result/ | [ ] |
| D-13 | 三方对比数据 | bench_three_way/ | [ ] |
| D-14 | 端到端推理数据 | (可选) | [ ] |

## 检查命令
```bash
ls -la ${WORK_DIR}/reports/
```
EOF

cat ${WORK_DIR}/reports/data-checklist.md
```

### 10.2 回填 PPT 大纲

```bash
echo "═══════════════════════════════════════════════"
echo " PPT 数据回填说明"
echo "═══════════════════════════════════════════════"
echo ""
echo "1. 打开 ppt/ppt-outline.md"
echo "2. 搜索所有 \"待采集\" / \"待填充\" / \"待验证\""
echo "3. 根据 reports/ 目录下的实际数据替换"
echo ""
echo "关键对应关系:"
echo "  Slide 5 (msOpGen)  ← D-1"
echo "  Slide 6 (Kernel)   ← D-2"
echo "  Slide 7 (编译)     ← D-3, D-4"
echo "  Slide 9 (Sanitizer)← D-5"
echo "  Slide 10 (msOpST)  ← D-6"
echo "  Slide 11 (msProf)  ← D-7 ~ D-10"
echo "  Slide 15 (三方对比)← D-13"
```

---

## 附录 A: 常见错误排查

### A.1 编译错误: cstdint 找不到

```bash
# 症状: fatal error: 'cstdint' file not found
# 解决: 在 Kernel 头部添加
#include <cstdint>
# 或使用 int32_t 的 typedef
```

### A.2 msSanitizer 无法检测

```bash
# 症状: mssanitizer 返回错误或无输出
# 原因: 二进制格式不兼容或需要驱动支持
# 解决: 确保使用 --debug 编译：
bash build.sh --debug
```

### A.3 msProf 无性能数据

```bash
# 症状: prof_data 目录为空
# 原因: 算子运行时间太短或未正确执行
# 解决: 增加循环次数或检查算子是否真正运行
```

### A.4 op_ut_run 找不到 absl 模块

```bash
# 症状: ModuleNotFoundError: No module named 'absl'
# 解决:
pip3 install absl-py
```

---

## 附录 B: 环境变量快速设置

```bash
# 一键设置所有变量（复制粘贴到终端）
export CANN_PATH="/usr/local/Ascend/ascend-toolkit/latest"
export SOC_VERSION="Ascend910B2"
export WORK_DIR="/root/svd-operator-project"
source ${CANN_PATH}/../set_env.sh 2>/dev/null || source ${CANN_PATH}/bin/setenv.bash
cd ${WORK_DIR}
echo "✅ 环境就绪: CANN=$CANN_PATH, SoC=$SOC_VERSION, WorkDir=$WORK_DIR"
```
