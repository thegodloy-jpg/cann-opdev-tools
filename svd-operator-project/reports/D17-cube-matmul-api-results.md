# D-17 Cube Matmul API 优化实施报告

## 概述
将 SvdFusedLinear kernel 从 AI Vector Core 标量循环实现迁移到 Cube Matmul API 实现，
利用 Ascend 910B 的 Cube Unit 硬件矩阵乘加速。

## 优化前后对比

### 实现变更
| 项目 | 旧版 (Loop/Vector Core) | 新版 (Matmul API/Cube) |
|------|------------------------|----------------------|
| 计算核心 | AI Vector Core | AI Core Cube Unit |
| 计算方式 | 逐元素标量循环 float 累加 | Matmul API 硬件矩阵乘 |
| scalar_ratio | 98.76% | N/A (使用 Cube 计算) |
| 中间结果存储 | UB (Unified Buffer) | GM workspace |
| Workspace | 无 | 16MB 系统保留 + 用户数据 |
| 多核支持 | 否 | 否 (SetBlockDim=1, 可扩展) |

### 旧版 → 新版提升 (同维度 dIn=64, dOut=128, rank=8, batch=4)

| 版本 | 耗时 (us) | 提升倍数 |
|------|--------:|--------:|
| 旧版 Loop (msProf D6) | 143.6 | 基准 |
| **新版 Matmul API** | **18.7** | **7.7x** |

### 公平对比: Custom 融合算子 vs 2x torch.mm (同等 FLOPs, 均 Cube 核心)

| 场景 | dIn | dOut | rank | batch | Custom (us) | 2x torch.mm (us) | Custom/2xMM |
|------|----:|-----:|-----:|------:|------------:|-----------------:|------------:|
| 旧基线维度 | 64 | 128 | 8 | 4 | 18.7 | 10.1 | 1.86x |
| 正确性测试 | 64 | 128 | 16 | 16 | 15.4 | 10.6 | 1.45x |
| 小模型 | 256 | 512 | 32 | 32 | 14.5 | 10.8 | 1.34x |
| 中模型 | 512 | 1024 | 64 | 64 | 17.9 | 10.8 | 1.66x |
| 大模型 | 1024 | 2048 | 128 | 128 | 34.8 | 10.7 | 3.24x |
| XL模型 | 2048 | 4096 | 256 | 256 | 151.7 | 16.0 | 9.51x |
| XXL模型 | 4096 | 4096 | 512 | 512 | 777.2 | 36.4 | 21.33x |

**说明**: Custom/2xMM > 1 表示自定义算子比 2 次 torch.mm 慢。

### 参考对比: Custom vs Full W@x (不同 FLOPs)

| 场景 | Custom (us) | Full W@x (us) | 比率 | FLOPs 节省 |
|------|------------:|--------------:|-----:|-----------:|
| 旧基线 (64,128,8,4) | 18.7 | 17.8 | 1.05x | 84.4% |
| 小模型 (256,512,32,32) | 14.5 | 5.3 | 2.70x | 75.0% |
| 大模型 (1024,2048,128,128) | 34.8 | 7.5 | 4.64x | 87.5% |

## 正确性验证
- 测试维度: dIn=64, dOut=128, rank=16, batch=16
- Max absolute error: **0.000000**
- Max relative error: **0.000000**
- 结果: **PASS** (与 CPU 参考计算 B@(A@x) 完全一致)

## 遇到的关键问题及解决

### 1. 编译环境: cstdint not found
- **原因**: bisheng/ccec 编译器 (clang 15.0.5) 无法自动检测 GCC C++ 头文件路径
- **修复**: `export CPLUS_INCLUDE_PATH=/usr/include/c++/12:/usr/include/c++/12/x86_64-FusionOS-linux:/usr/lib/gcc/x86_64-FusionOS-linux/12/include`

### 2. 运行时崩溃: MTE DDR address out of range
- **原因**: Ascend 910B workspace buffer 前 16MB 为 Matmul API 系统保留区 (`RESERVED_WORKSPACE`)
  - `GetSysWorkSpacePtr()` 返回 workspace 起始地址 (供 REGIST_MATMUL_OBJ 使用)
  - `GetUserWorkspace(workspace)` 返回 `起始地址 + 16MB` (用户数据区)
  - kernel 直接将中间 tensor 写入 workspace 起始位置, 覆盖了 Matmul API 系统数据
- **修复**:
  - Kernel: `tGm.SetGlobalBuffer((__gm__ half *)GetUserWorkspace(workspace), rank * batch)`
  - Host: `ws[0] = 16 * 1024 * 1024 + userDataSize`

## 性能瓶颈分析

Custom 算子比 2x torch.mm 慢的原因:
1. **单核执行**: `SetBlockDim(1)` 仅用一个 AI Core; torch.mm 自动多核分发
2. **Host 开销**: 每次调用需重新执行 `GetWorkspaceSize` (host 侧 tiling 计算)
3. **Workspace 分配**: 每次 malloc/free 16MB 系统保留区
4. **无并行分块**: 大维度下计算量线性增长, 无法利用多核

## 后续优化方向
1. **多核并行**: `SetBlockDim(N > 1)` + 多核 tiling 分块
2. **Workspace 预分配**: 避免每次重新分配 16MB
3. **Host tiling 缓存**: 同维度时复用 tiling 参数

## Kernel 实现概要
```
mm1: t[rank,batch] = A[rank,dIn] × x[dIn,batch]     // 第一步矩阵乘
mm2: y[dOut,batch] = B[dOut,rank] × t[rank,batch]    // 第二步矩阵乘

中间 tensor t 存储在 GetUserWorkspace(workspace) 指向的 GM 地址
使用 REGIST_MATMUL_OBJ 注册 mm1, mm2; 依次 SetTensorA/B → IterateAll → End
```

## 文件清单 (远程 /root/svd-operator-project/)
- `SvdFusedLinear/op_kernel/svd_fused_linear.cpp` — Matmul API kernel
- `SvdFusedLinear/op_host/svd_fused_linear.cpp` — Host tiling (含 16MB workspace 修复)
- `SvdFusedLinear/op_host/svd_fused_linear_tiling.h` — Tiling 数据结构
- `bench_detailed.py` — 三方详细对比基准测试
- `benchmark_matmul_api.py` — 简版基准测试
- `test_large_dims.py` — 正确性验证
- `reports/D15-matmul-api-optimization.md` — 远程报告副本
