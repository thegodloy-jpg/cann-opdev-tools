# D-16 AscendC Matmul API (Cube Unit) 优化方案

## 目标

将 SvdFusedLinear kernel 从 AI Vector Core 标量实现（143.60 us）改为 Cube Unit Matmul API 实现，目标性能 **5-15 us**。

---

## 1. AscendC Matmul API 架构

### 1.1 两层 API

| 层 | 位置 | 作用 |
|---|------|------|
| **Kernel 侧**: `Matmul<A,B,C>` 类 | `#include "lib/matmul_intf.h"` | 在 AI Core 上调用 Cube Unit 执行 MMAD |
| **Host 侧**: `MatmulTiling` 类 | `#include "lib/matmul_tiling.h"` | 计算 `TCubeTiling` 分片参数 |

### 1.2 Ascend 910B Cube 内存层次

| 层级 | 名称 | 大小 (per core) | 用途 |
|------|------|----------------|------|
| L2 | L2 Cache | ~24 MB (共享) | 缓存 GM 数据 |
| L1 | L1 Buffer | ~512 KB | Cube 输入暂存 |
| L0A | L0 Buffer A | ~64 KB | 左矩阵 Cube 输入 |
| L0B | L0 Buffer B | ~64 KB | 右矩阵 Cube 输入 |
| L0C | L0 Buffer C | ~128 KB | Cube 输出累加器 (fp32) |
| UB | Unified Buffer | ~192 KB | 通用缓冲区 |

Matmul API 自动管理 L1/L0A/L0B/L0C，用户只需提供 UB workspace 和 GM workspace。

---

## 2. 维度对齐约束

### 2.1 Cube MMAD 最小粒度

Ascend 910B Cube Unit 以 **16×16** 为最小计算单元（MMAD 指令）：
- M 维度: 需对齐到 16（否则内部 padding）
- K 维度: fp16 时需对齐到 16
- N 维度: 需对齐到 16

### 2.2 当前 Shape 的对齐情况

| 矩阵乘 | Shape (M×K × K×N → M×N) | 对齐情况 |
|---------|--------------------------|----------|
| A @ x | [8,64] × [64,4] → [8,4] | K=64 ✅, M=8 ❌→pad16, N=4 ❌→pad16 |
| B @ t | [128,8] × [8,4] → [128,4] | M=128 ✅, K=8 ❌→pad16, N=4 ❌→pad16 |

**padding 效率**：
- A @ x: 有效元素 8×4 / 实际计算 16×16 = **12.5%** 利用率
- B @ t: 有效元素 128×4 / 实际计算 128×16 = **25%** 利用率

尽管利用率不高，但 Cube 的绝对吞吐量远超标量（torch.mm 已验证 10.01 us）。

---

## 3. Kernel 侧代码方案

### 3.1 头文件

```cpp
#include "kernel_operator.h"
#include "lib/matmul_intf.h"  // AscendC Matmul 高阶 API
```

### 3.2 Matmul 对象声明

```cpp
using namespace AscendC;

// fp16 × fp16 → fp16（L0C 内部用 fp32 累加，Fixpipe 后输出 fp16）
typedef Matmul<half, half, half> MatmulObj;
```

### 3.3 完整 Kernel 代码

```cpp
#include "kernel_operator.h"
#include "lib/matmul_intf.h"

using namespace AscendC;
typedef Matmul<half, half, half> MatmulObj;

class KernelSvdFusedLinear {
public:
    __aicore__ inline KernelSvdFusedLinear() {}

    __aicore__ inline void Init(
        GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y,
        GM_ADDR workspace, GM_ADDR tilingGm)
    {
        GET_TILING_DATA(td, tilingGm);
        
        dIn   = td.dIn;
        dOut  = td.dOut;
        rank  = td.rank;
        batch = td.batch;
        
        // Global Memory 设置
        xGm.SetGlobalBuffer((__gm__ half*)x, dIn * batch);
        matAGm.SetGlobalBuffer((__gm__ half*)mat_a, rank * dIn);
        matBGm.SetGlobalBuffer((__gm__ half*)mat_b, dOut * rank);
        yGm.SetGlobalBuffer((__gm__ half*)y, dOut * batch);
        
        // 中间结果 t 使用 workspace（若需要落 GM）
        tGm.SetGlobalBuffer((__gm__ half*)workspace, rank * batch);
    }

    __aicore__ inline void Process() {
        // ========== Matmul 1: t = A @ x ==========
        // A: [rank, dIn], x: [dIn, batch] → t: [rank, batch]
        mm1.SetTensorA(matAGm);
        mm1.SetTensorB(xGm);
        mm1.IterateAll(matAGm, xGm);
        mm1.WaitIterateAll();
        
        // 获取中间结果 t，可能需要写到 GM/UB
        // 方案A: GetTensorC 直接链接到 mm2（最优，但需验证 API 支持）
        // 方案B: 先写到 tGm，再读入 mm2（保守方案）
        
        // ========== 方案 B：经由 GM 中转 ==========
        // mm1 结果写入 tGm
        auto tResult = mm1.GetTensorC();
        DataCopy(tGm, tResult, rank * batch);
        
        mm1.End();
        
        // ========== Matmul 2: y = B @ t ==========
        // B: [dOut, rank], t: [rank, batch] → y: [dOut, batch]
        mm2.SetTensorA(matBGm);
        mm2.SetTensorB(tGm);     // 从 GM 读回中间结果
        mm2.IterateAll(matBGm, tGm);
        mm2.WaitIterateAll();
        
        // 最终结果写入 yGm
        auto yResult = mm2.GetTensorC();
        DataCopy(yGm, yResult, dOut * batch);
        
        mm2.End();
    }

public:
    TPipe pipe;
    MatmulObj mm1;  // t = A @ x
    MatmulObj mm2;  // y = B @ t

private:
    GlobalTensor<half> xGm, matAGm, matBGm, yGm, tGm;
    uint32_t dIn, dOut, rank, batch;
};

// ========== Kernel 入口函数 ==========
extern "C" __global__ __aicore__ void svd_fused_linear(
    GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y,
    GM_ADDR workspace, GM_ADDR tiling)
{
    KernelSvdFusedLinear op;
    
    // 必须在 Init 前注册 Matmul 对象
    GET_TILING_DATA(td, tiling);
    REGIST_MATMUL_OBJ(&op.pipe, GetSysWorkSpacePtr(), op.mm1, &td.cubeTilingA);
    REGIST_MATMUL_OBJ(&op.pipe, GetSysWorkSpacePtr(), op.mm2, &td.cubeTilingB);
    
    op.Init(x, mat_a, mat_b, y, workspace, tiling);
    op.Process();
}
```

### 3.4 关键 API 说明

| 方法 | 用途 |
|------|------|
| `REGIST_MATMUL_OBJ(pipe, ws, mm, tiling)` | 将 Matmul 对象注册到 TPipe+workspace+TCubeTiling |
| `mm.SetTensorA(gm)` | 设置左矩阵 A（GlobalTensor） |
| `mm.SetTensorB(gm)` | 设置右矩阵 B |
| `mm.IterateAll(A, B)` | 自动分片并执行完整矩阵乘法（Cube MMAD） |
| `mm.WaitIterateAll()` | 等待计算完成 |
| `mm.GetTensorC()` | 获取结果矩阵 C |
| `mm.End()` | 释放资源 |

---

## 4. Host 侧 Tiling 代码方案

### 4.1 Tiling 数据结构

```cpp
// op_host/svd_fused_linear_tiling.h
#pragma once
#include "register/tilingdata_base.h"
#include "lib/matmul_tiling.h"   // TCubeTiling

BEGIN_TILING_DATA_DEF(SvdFusedLinearTilingData)
    TILING_DATA_FIELD_DEF(uint32_t, dIn);
    TILING_DATA_FIELD_DEF(uint32_t, dOut);
    TILING_DATA_FIELD_DEF(uint32_t, rank);
    TILING_DATA_FIELD_DEF(uint32_t, batch);
    // Cube tiling 参数
    TILING_DATA_FIELD_DEF_STRUCT(TCubeTiling, cubeTilingA);  // A@x
    TILING_DATA_FIELD_DEF_STRUCT(TCubeTiling, cubeTilingB);  // B@t
END_TILING_DATA_DEF;
```

### 4.2 TilingFunc 实现

```cpp
// op_host/svd_fused_linear.cpp
#include "svd_fused_linear_tiling.h"
#include "lib/matmul_tiling.h"
#include "register/op_def_registry.h"

static ge::graphStatus TilingFunc(gert::TilingContext* context) {
    SvdFusedLinearTilingData tiling;
    
    // 从输入 shape 获取维度
    auto xShape   = context->GetInputShape(0);  // x: [dIn, batch]
    auto aShape   = context->GetInputShape(1);  // mat_a: [rank, dIn]
    auto bShape   = context->GetInputShape(2);  // mat_b: [dOut, rank]
    
    uint32_t dIn   = xShape->GetDim(0);
    uint32_t batch = xShape->GetDim(1);
    uint32_t rank  = aShape->GetDim(0);
    uint32_t dOut  = bShape->GetDim(0);
    
    tiling.set_dIn(dIn);
    tiling.set_dOut(dOut);
    tiling.set_rank(rank);
    tiling.set_batch(batch);
    
    // ====== Matmul 1 Tiling: A[rank,dIn] × x[dIn,batch] → t[rank,batch] ======
    {
        AscendC::MatmulTiling mt;
        mt.SetAType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetBType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetCType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetShape(rank, batch, dIn);    // M=rank, N=batch, K=dIn
        mt.SetBufferSpace(-1, -1, -1);    // 自动确定缓冲区大小
        mt.SetDim(1);                     // 单核（矩阵太小不值得多核）
        
        TCubeTiling cubeTilA;
        mt.GetTiling(cubeTilA);
        tiling.set_cubeTilingA(cubeTilA);
    }
    
    // ====== Matmul 2 Tiling: B[dOut,rank] × t[rank,batch] → y[dOut,batch] ======
    {
        AscendC::MatmulTiling mt;
        mt.SetAType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetBType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetCType(AscendC::TPosition::GM, AscendC::CubeFormat::ND, 
                    AscendC::DataType::DT_FLOAT16);
        mt.SetShape(dOut, batch, rank);   // M=dOut, N=batch, K=rank
        mt.SetBufferSpace(-1, -1, -1);
        mt.SetDim(1);
        
        TCubeTiling cubeTilB;
        mt.GetTiling(cubeTilB);
        tiling.set_cubeTilingB(cubeTilB);
    }
    
    // ====== Workspace 计算 ======
    size_t ws1 = AscendC::MatmulGetTmpBufSize(tiling.cubeTilingA);
    size_t ws2 = AscendC::MatmulGetTmpBufSize(tiling.cubeTilingB);
    size_t wsSize = std::max(ws1, ws2);
    // 加上中间结果 t 的空间
    wsSize += rank * batch * sizeof(half);
    
    context->SetBlockDim(1);
    context->GetWorkspaceSizes().push_back(wsSize);
    
    tiling.SaveToBuffer(context->GetRawTilingData()->GetData(),
                        context->GetRawTilingData()->GetCapacity());
    context->GetRawTilingData()->SetDataSize(tiling.GetDataSize());
    
    return ge::GRAPH_SUCCESS;
}
```

---

## 5. 编译配置变更

### 5.1 Kernel 编译目标

当前 kernel 编译后运行在 `AI_VECTOR_CORE`，需要改为 `AI_CORE`（含 Cube Unit）：

```cmake
# CMakeLists.txt 或 build 脚本中
# 原来:
#   ascendc_kernel_compile(... --kernel-type=aiv ...)
# 改为:
ascendc_kernel_compile(... --kernel-type=aic ...)
```

或在 `op_kernel/` 的编译选项中确保目标为 AI Core。

### 5.2 链接依赖

```cmake
# 可能需要链接 matmul 相关库
target_link_libraries(${TARGET} matmul_tiling)
```

---

## 6. 性能预期

### 6.1 预期结果

| 方案 | 耗时 (us) | 提升倍数 | 说明 |
|------|-----------|---------|------|
| **当前标量实现** | **143.60** | 1× | baseline |
| Cube Matmul API (方案A) | ~5-15 | ~10-28× | 取决于 padding 开销和 API overhead |
| 非融合 torch.mm ×2 | 10.01 | 14× | 对照组 |

### 6.2 融合 vs 非融合的额外收益

Cube 融合方案相比非融合 torch.mm ×2 的潜在收益：

| 收益项 | 估算 |
|--------|------|
| 节省 1 次 kernel launch | ~2-5 us（ACLNN launch 开销） |
| 省去中间 tensor 内存分配 | ~0.5-1 us |
| 中间结果 t 留 UB/GM workspace | ~0.1 us (64 bytes) |
| **总潜力** | **~3-6 us** |

若 Cube 融合方案实现得当，预期可达 **~5-8 us**，比非融合 torch.mm ×2 的 10.01 us 快 **~1.5-2×**。

---

## 7. 潜在风险与对策

| 风险 | 详情 | 对策 |
|------|------|------|
| **NZ 格式转换开销** | Cube 内部使用 NZ (fractal) 格式，ND→NZ 转换有开销 | 小矩阵可能大部分时间在格式转换上；可尝试直接用 NZ 格式输入 |
| **两个 Matmul 对象共享资源** | L0A/L0B/L0C 是单份的，两个 mm 对象不能同时使用 | 顺序执行 mm1→mm2，mm1.End() 后再启动 mm2 |
| **中间结果 t 的传递** | GetTensorC 输出可能在 L0C（NZ格式），不能直接作 mm2 输入 | 经 Fixpipe 转为 UB，再写到 GM，mm2 从 GM 读取（保守方案） |
| **CANN 版本兼容** | Matmul API 在 CANN 8.5 可能有特定限制 | 查阅 CANN 8.5.0 API 文档确认支持的模板参数组合 |
| **编译耗时** | Matmul API 生成的代码更复杂，编译可能更慢 | 预期增加 1-3 分钟编译时间 |

---

## 8. 实施步骤

```
Step A: 修改 tiling.h，添加 TCubeTiling 字段
Step B: 修改 host 端 TilingFunc，计算两组 MatmulTiling
Step C: 重写 kernel，使用 Matmul<half,half,half> + REGIST_MATMUL_OBJ
Step D: 修改编译配置，目标改为 AI Core (aic)
Step E: 编译验证
Step F: 精度验证（对比 torch.mm 结果）
Step G: msProf 性能分析，确认 cube_utilization > 0
Step H: 与非融合 torch.mm ×2 做性能对比
```

---

## 9. 备选方案对比

| 方案 | 性能预期 | 开发复杂度 | 适用场景 |
|------|---------|-----------|---------|
| **A. Matmul API (Cube)** | ~5-15 us | **高** | 需要极致性能 + 学习 Cube 编程 |
| **B. AscendC Vector API** | ~10-30 us | 中 | 不想碰 Cube，用 Mul/ReduceSum |
| **C. 非融合 torch.mm** | ~10 us | **零** | 当前最优投入产出比 |

**推荐**：若目标是学习 Ascend Cube 编程 → 选 A；若目标是实际部署 → 选 C。
