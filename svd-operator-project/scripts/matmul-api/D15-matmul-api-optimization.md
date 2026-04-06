# D-15 Matmul API 优化报告

## 概述
将 SvdFusedLinear kernel 从 AI Vector Core 标量循环实现迁移到 Cube Matmul API 实现。

## 优化前后对比

### 实现变更
| 项目 | 旧版 (Loop) | 新版 (Matmul API) |
|------|------------|------------------|
| 计算核心 | AI Vector Core | AI Core Cube Unit |
| 计算方式 | 逐元素标量循环 float 累加 | Matmul API 硬件矩阵乘 |
| scalar_ratio | 98.76% | N/A (Cube 计算) |
| 中间结果存储 | UB (Unified Buffer) | GM workspace (16MB系统 + 用户数据) |
| 多核支持 | 否 (单核) | 否 (SetBlockDim=1，可扩展) |

### 性能对比（所有方案均使用 Cube 核心）

**公平对比: Custom 融合算子 vs 2x torch.mm (同等计算量)**

| 场景 | dIn | dOut | rank | batch | Custom (us) | 2x torch.mm (us) | 比率 |
|------|----:|-----:|-----:|------:|------------:|-----------------:|-----:|
| 旧基线维度 | 64 | 128 | 8 | 4 | 18.7 | 10.1 | 1.86x |
| 正确性测试 | 64 | 128 | 16 | 16 | 15.4 | 10.6 | 1.45x |
| 小模型 | 256 | 512 | 32 | 32 | 14.5 | 10.8 | 1.34x |
| 中模型 | 512 | 1024 | 64 | 64 | 17.9 | 10.8 | 1.66x |
| 大模型 | 1024 | 2048 | 128 | 128 | 34.8 | 10.7 | 3.24x |
| XL模型 | 2048 | 4096 | 256 | 256 | 151.7 | 16.0 | 9.51x |
| XXL模型 | 4096 | 4096 | 512 | 512 | 777.2 | 36.4 | 21.33x |

**参考对比: Custom vs Full W@x (不同计算量)**

| 场景 | Custom (us) | Full W@x (us) | 比率 |
|------|------------:|--------------:|-----:|
| 旧基线 (64,128,8,4) | 18.7 | 17.8 | 1.05x |
| 小模型 (256,512,32,32) | 14.5 | 5.3 | 2.70x |
| 大模型 (1024,2048,128,128) | 34.8 | 7.5 | 4.64x |

### 旧版 Loop 内核 → 新版 Matmul API 提升

| 维度 (dIn=64,dOut=128,rank=8,batch=4) | 耗时 (us) |
|--------------------------------------|--------:|
| 旧版 Loop (msProf D6) | 143.6 |
| 新版 Matmul API | 18.7 |
| **提升倍数** | **7.7x** |

## 正确性验证
- 测试维度: dIn=64, dOut=128, rank=16, batch=16
- Max absolute error: **0.000000**
- Max relative error: **0.000000**
- 结果: **PASS** (与 CPU 参考计算 B@(A@x) 完全一致)

## 技术细节

### Workspace 架构 (关键 Bug 修复)
- Ascend 910B 的 workspace buffer 前 16MB 为系统保留区 (`RESERVED_WORKSPACE`)
- `GetSysWorkSpacePtr()` 返回 workspace 起始地址 (供 Matmul API 内部使用)
- `GetUserWorkspace(workspace)` 返回 `起始地址 + 16MB` (用户数据区)
- **Bug**: 旧代码直接将中间 tensor 写入 workspace 起始位置，覆盖了 Matmul API 系统数据
- **修复**: kernel 中使用 `GetUserWorkspace(workspace)` 偏移到用户区; host 中请求 `16MB + 用户数据` workspace

### 编译环境修复
- bisheng/ccec 编译器 (clang 15.0.5) 无法自动检测 GCC C++ 头文件路径
- 修复: `export CPLUS_INCLUDE_PATH=/usr/include/c++/12:/usr/include/c++/12/x86_64-FusionOS-linux:/usr/lib/gcc/x86_64-FusionOS-linux/12/include`

### Kernel 实现
```
mm1: t[rank,batch] = A[rank,dIn] × x[dIn,batch]     // 第一步矩阵乘
mm2: y[dOut,batch] = B[dOut,rank] × t[rank,batch]    // 第二步矩阵乘
```
- 使用 `REGIST_MATMUL_OBJ` 注册两个 Matmul 对象 (mm1, mm2)
- Tiling 由 host 端 `MatmulApiTiling` 自动计算
- 单核执行 (`SetBlockDim(1)`)

## 性能瓶颈分析

Custom 算子比 2x torch.mm 慢的原因:
1. **单核执行**: `SetBlockDim(1)` 仅使用一个 AI Core，torch.mm 自动多核分发
2. **Host 侧开销**: 每次调用需重新执行 `GetWorkspaceSize` (tiling 计算)
3. **16MB workspace 分配**: 每次调用分配/释放 16MB 系统保留区
4. **大维度线性增长**: 单核下计算量与维度成正比，无法并行

## 后续优化方向
1. **多核并行**: `SetBlockDim(N)` + 多核 tiling 分块 → 可能追平 torch.mm
2. **Workspace 预分配**: 避免每次 malloc/free 16MB
3. **Host tiling 缓存**: 同维度时复用 tiling 参数

## 文件清单
- `SvdFusedLinear/op_kernel/svd_fused_linear.cpp` — Matmul API kernel
- `SvdFusedLinear/op_host/svd_fused_linear.cpp` — Host tiling (含 16MB 修复)
- `SvdFusedLinear/op_host/svd_fused_linear_tiling.h` — Tiling 数据结构
- `bench_detailed.py` — 三方对比基准测试脚本
- `benchmark_matmul_api.py` — 简版基准测试
- `test_large_dims.py` — 正确性验证脚本
