# SvdFusedLinear 算子开发验证全流程报告

> **算子名称**: SvdFusedLinear（SVD 融合线性算子）  
> **设备**: Ascend 910B4, CANN 8.5.0  
> **操作系统**: FusionOS x86_64, GCC 12.3.1  
> **Python**: 3.11.6, torch 2.8.0+cu128, torch_npu 2.8.0  
> **验证日期**: 2026-04-06  

---

## 目录

1. [Step 0 — 环境准备](#step-0--环境准备)
2. [Step 1 — msOpGen 算子生成 (D-1)](#step-1--msopgen-算子生成-d-1)
3. [Step 2 — Kernel & Host 代码实现 (D-2)](#step-2--kernel--host-代码实现-d-2)
4. [Step 3 — 编译部署 & 精度验证 (D-3)](#step-3--编译部署--精度验证-d-3)
5. [Step 4 — msSanitizer 安全检查 (D-4)](#step-4--mssanitizer-安全检查-d-4)
6. [Step 5 — 多 Shape 精度测试 (D-5)](#step-5--多-shape-精度测试-d-5)
7. [Step 6 — msProf 性能基线 (D-6)](#step-6--msprof-性能基线-d-6)
8. [Step 7 — 性能调优对比 (D-7)](#step-7--性能调优对比-d-7)
9. [Step 8 — 调试 & 单元测试工具 (D-11, D-12)](#step-8--调试--单元测试工具-d-11-d-12)
10. [Step 9 — 三路性能对比 (D-13)](#step-9--三路性能对比-d-13)
11. [关键问题及解决方案](#关键问题及解决方案)
12. [项目文件清单](#项目文件清单)
13. [数据采集清单总表](#数据采集清单总表)

---

## Step 0 — 环境准备

| 项目 | 值 |
|------|-----|
| CANN | 8.5.0 (`/usr/local/Ascend/cann-8.5.0`) |
| ccec 编译器 | Clang 15.0.5 |
| NPU 型号 | Ascend 910B4 (物理索引 5, 运行时设备 0) |
| HBM | 32768 MB |
| Python | 3.11.6 |
| PyTorch | 2.8.0+cu128 |
| torch_npu | 2.8.0 |
| OS | FusionOS x86_64, GCC 12.3.1 |

---

## Step 1 — msOpGen 算子生成 (D-1)

使用 `msOpGen` 根据 `svd_fused_linear.json`（3 输入 x/mat_a/mat_b, 1 输出 y, fp16 ND）生成 `SvdFusedLinear/` 项目骨架。

<details>
<summary>生成的项目结构（点击展开）</summary>

```
/root/svd-operator-project/SvdFusedLinear/
├── scripts/
│   ├── help.info
│   ├── install.sh
│   └── upgrade.sh
├── CMakeLists.txt
├── CMakePresets.json
├── build.sh
├── cmake/
│   ├── func.cmake
│   ├── config.cmake
│   ├── intf.cmake
│   ├── makeself.cmake
│   ├── device_task.cmake
│   └── util/
│       ├── kernel_entry.py
│       ├── replay_impl.temp
│       ├── ascendc_pack_kernel.py
│       ├── __init__.py
│       ├── parse_ini_to_json.py
│       ├── ascendc_bin_param_build.py
│       ├── merge_aicpu_info_json.sh
│       ├── code_channel_infer.py
│       ├── tiling_data_def_build.py
│       ├── ascendc_gen_vendor_cmake.py
│       ├── const_var.py
│       ├── replay_codegen.py
│       ├── opdesc_parser.py
│       ├── gen_impl_and_mrege_json.sh
│       ├── gen_version_info.sh
│       ├── ascendc_impl_build.py
│       ├── insert_op_info.py
│       ├── insert_simplified_keys.py
│       ├── ascendc_get_op_name.py
│       ├── ascendc_op_info.py
│       ├── preset_parse.py
│       ├── ascendc_ops_config.py
│       ├── ascendc_pack_opregistry.py
│       ├── gen_ops_filter.sh
│       ├── ascendc_compile_kernel.py
│       ├── ascendc_replay_build.py
│       ├── ascendc_gen_options.py
│       ├── batch_replay_impl.temp
│       ├── kernel_impl.temp
│       ├── ascendc_gen_static_library.py
│       └── makeself/
│           ├── makeself-header.sh
│           ├── COPYING
│           ├── make-release.sh
│           ├── VERSION
│           ├── makeself.sh
│           ├── README.md
│           ├── Makefile
│           └── makeself.1
├── op_kernel/
│   ├── CMakeLists.txt
│   └── svd_fused_linear.cpp          ← Kernel 核心代码
├── op_host/
│   ├── CMakeLists.txt
│   ├── svd_fused_linear.cpp           ← Host 代码
│   └── svd_fused_linear_tiling.h
└── framework/
    └── CMakeLists.txt
```

</details>

---

## Step 2 — Kernel & Host 代码实现 (D-2)

### 算法描述

$$y = B \cdot (A \cdot x)$$

- **Step 1**: $t = A \cdot x$（中间结果 $t$ 保留在 UB，不落 GM — 融合核心优化点）
- **Step 2**: $y = B \cdot t$（从 UB 读取 $t$）

### 输入 / 输出

| 张量 | 形状 | 说明 |
|------|------|------|
| x | `[dIn, batch]` | 输入向量 |
| mat_a | `[rank, dIn]` | SVD 分解矩阵 A |
| mat_b | `[dOut, rank]` | SVD 分解矩阵 B |
| y | `[dOut, batch]` | 输出结果 |

### Kernel 代码片段

```cpp
/*
 * SvdFusedLinear Kernel
 * 功能: y = B · (A · x)
 *
 * 数据流:
 *   Step 1: t = A · x   (中间结果 t 保留在 UB)
 *   Step 2: y = B · t   (从 UB 读取 t)
 *
 * 关键优化: 中间结果 t 不落 GM，减少一次 GM 写+读
 *
 * 输入: x [dIn, batch], mat_a [rank, dIn], mat_b [dOut, rank]
 * 输出: y [dOut, batch]
 */

#include "kernel_operator.h"

constexpr int32_t BUFFER_NUM = 1;

class KernelSvdFusedLinear {
public:
    __aicore__ inline KernelSvdFusedLinear() {}

    __aicore__ inline void Init(GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y,
                                 uint32_t dIn, uint32_t dOut, uint32_t rank, uint32_t batch) {
        this->dIn = dIn;
        this->dOut = dOut;
        this->rank = rank;
        this->batch = batch;

        // 设置 Global Memory
        xGm.SetGlobalBuffer((__gm__ half *)x, dIn * batch);
        matAGm.SetGlobalBuffer((__gm__ half *)mat_a, rank * dIn);
        matBGm.SetGlobalBuffer((__gm__ half *)mat_b, dOut * rank);
        yGm.SetGlobalBuffer((__gm__ half *)y, dOut * batch);

        // 初始化管道队列
        pipe.InitBuffer(inQueueX, BUFFER_NUM, dIn * batch * sizeof(half));
        pipe.InitBuffer(inQueueA, BUFFER_NUM, rank * dIn * sizeof(half));
        pipe.InitBuffer(inQueueB, BUFFER_NUM, dOut * rank * sizeof(half));
        // 中间结果 t (保留在 UB, 不落 GM — 融合核心优化点)
        pipe.InitBuffer(midQueueT, BUFFER_NUM, rank * batch * sizeof(half));
        pipe.InitBuffer(outQueueY, BUFFER_NUM, dOut * batch * sizeof(half));
    }

    __aicore__ inline void Process() {
        CopyIn();   // 将所有输入从 GM 拷贝到 UB
        Compute();  // 融合计算: t=A*x, y=B*t (中间结果不落 GM)
        CopyOut();  // 将结果写回 GM
    }

    // ... Compute 使用 float 累加方案 ...
};
```

**关键实现细节:**
- 使用 `float` 累加器避免 ccec 编译器拒绝 `half * half` 标量运算
- 中间结果 `t` 存为 `half` 以匹配 kernel 行为
- Host 端 `tileLength = 256`

---

## Step 3 — 编译部署 & 精度验证 (D-3)

### 编译

| 项目 | 详情 |
|------|------|
| 编译器修复 | `half` 精度标量运算 → `float` 累加 + cast |
| 编译命令 | `bash build.sh` (SvdFusedLinear/) |
| 产物 | `custom_opp_fusionos_x86_64.run` |
| 结果 | **SUCCESS** |

### 部署

```bash
bash custom_opp_fusionos_x86_64.run
# → SUCCESS, 部署到 opp/vendors/customize/op_api/lib/
```

### 精度验证

| 指标 | 值 |
|------|-----|
| 测试 Shape | x[64,4] A[8,64] B[128,8] → y[128,4] |
| API 调用方式 | ctypes `aclnnSvdFusedLinear` (ACLNN C API) |
| 参考计算 | CPU float32 matmul → half |
| max_abs_err | 0.031250 |
| **max_rel_err** | **0.032166** (阈值 < 5%) |
| mean_rel_err | 0.000643 |
| **结果** | **✅ PASS** |

---

## Step 4 — msSanitizer 安全检查 (D-4)

三种检查模式全部通过，无任何错误：

| 检查模式 | 结果 | 日志 |
|----------|------|------|
| memcheck（内存检查） | **✅ 0 errors** | `mssanitizer_20260406202342_1457234.log` |
| racecheck（竞争检查） | **✅ 0 errors** | `mssanitizer_20260406202352_1457649.log` |
| initcheck（初始化检查） | **✅ 0 errors** | `mssanitizer_20260406202443_1458667.log` |

> **WARN**: 缺少 debug_line 信息，可用 `-g` 或 `-gline-tables-only` 重新编译以启用调用栈显示。该警告不影响检查结果。

---

## Step 5 — 多 Shape 精度测试 (D-5)

使用 Python ctypes 实现等效 msOpST 多 Shape 测试，**8/8 全部通过**：

| 用例 | Shape (x, A, B → y) | max_rel | mean_rel | 结果 |
|------|---------------------|---------|----------|------|
| Case01_Small | x[16,2] A[4,16] B[32,4] → y[32,2] | 0.000000 | 0.000000 | ✅ PASS |
| Case02_Square | x[32,4] A[8,32] B[32,8] → y[32,4] | 0.000000 | 0.000000 | ✅ PASS |
| Case03_Original | x[64,4] A[8,64] B[128,8] → y[128,4] | 0.000000 | 0.000000 | ✅ PASS |
| Case04_Wide | x[32,2] A[16,32] B[256,16] → y[256,2] | 0.000000 | 0.000000 | ✅ PASS |
| Case05_Batch4 | x[64,4] A[4,64] B[64,4] → y[64,4] | 0.000000 | 0.000000 | ✅ PASS |
| Case06_LargeBatch | x[32,16] A[8,32] B[64,8] → y[64,16] | 0.000000 | 0.000000 | ✅ PASS |
| Case07_HighRank | x[128,4] A[32,128] B[64,32] → y[64,4] | 0.000000 | 0.000000 | ✅ PASS |
| Case08_Tiny | x[16,4] A[4,16] B[16,4] → y[16,4] | 0.000000 | 0.000000 | ✅ PASS |

**Summary: 8/8 passed, 0 failed — ALL TESTS PASSED!**

---

## Step 6 — msProf 性能基线 (D-6)

### Op Summary

| 字段 | 值 |
|------|-----|
| Op Name | SvdFusedLinear |
| OP Type | SvdFusedLinear |
| Task Type | **AI_VECTOR_CORE** |
| Task Duration | **143.603 us** |
| Block Dim | 1 |
| Input Shapes | `64,4; 8,64; 128,8` |
| Input Data Types | FLOAT16; FLOAT16; FLOAT16 |
| Output Shapes | `128,4` |
| aiv_time | 143.016 us |
| aiv_scalar_ratio | **97.9%** |
| aiv_vec_ratio | 0.0% |
| cube_utilization | **0.0%** |

### Task Time

| Kernel | Type | Duration (us) |
|--------|------|---------------|
| SvdFusedLinear | AI_VECTOR_CORE | **143.602** |
| PROFILING_ENABLE | N/A | 0.020 |
| TASK_TIMEOUT_SET | N/A | 85.701 |
| PROFILING_DISABLE | N/A | 0.000 |

**关键发现**: 算子运行在 **AI Vector Core**，标量计算占 **97.9%**，向量和 Cube 利用率均为 **0%**。当前实现为逐元素标量循环。

---

## Step 7 — 性能调优对比 (D-7)

### 测试配置

- Shape: x=[64,1], mat_a=[8,64], mat_b=[256,8], y=[256,1]
- dtype: fp16, SoC: Ascend 910B4, Freq: 1650 MHz
- Kernel 类型: AI_VECTOR_CORE (标量循环实现)

### tileLength 参数对比

| 指标 | V1 (tileLen=256) | V2 (tileLen=64) | V3 (tileLen=1024) |
|------|:---:|:---:|:---:|
| Task Duration (us) | **141.603** | 142.783 | 142.583 |
| aiv_time (us) | 141.068 | 142.221 | 142.028 |
| aiv_scalar_ratio | 98.76% | 98.70% | 98.69% |
| aiv_vec_ratio | 0.014% | 0.014% | 0.014% |
| aiv_mte2_ratio (读GM) | 0.49% | 0.48% | 0.48% |
| aiv_mte3_ratio (写GM) | 0.10% | 0.10% | 0.08% |
| GM→UB (KB) | 3.625 | 3.625 | 3.625 |
| UB→GM (KB) | 1.000 | 1.000 | 1.000 |

### 分析

1. **tileLength 对性能影响极小** — 三种值 (64/256/1024) 差异 <1us (~0.8%)。当前 kernel 未使用 tileLength 做实际计算分片。
2. **性能瓶颈: 标量计算占 98.7%** — kernel 使用 `GetValue`/`SetValue` 逐元素访问，编译为标量指令。
3. **向量利用率 ≈ 0%** — 无矢量/矩阵指令使用。
4. **数据搬移仅占 ~0.6%** — Compute Bound。
5. **最佳 tileLength**: V1 (256)，约 141.6us。

### 优化建议

- 使用 AscendC 矢量 API (`Mul`/`Add`/`ReduceSum`) 替代标量循环 → 大幅提升 `vec_ratio`
- 使用 Matmul 内建 API 调用 Cube 单元 → `cube_ratio` 从 0% 提升
- 预期优化后性能可提升 **10~100x**

---

## Step 8 — 调试 & 单元测试工具 (D-11, D-12)

### msDebug (D-11)

| 项目 | 值 |
|------|-----|
| 路径 | `/usr/local/Ascend/cann-8.5.0/bin/msdebug` |
| 版本 | msdebug version 1.1.0-0517a29 (lldb 15.0.4) |
| 状态 | 可用（交互式调试器，需 SSH 终端手动操作） |

使用步骤：
```bash
source /usr/local/Ascend/cann-8.5.0/bin/setenv.bash
msdebug -- python3 /root/svd-operator-project/run_op.py
# (msdebug) break svd_fused_linear
# (msdebug) run / print xLocal / next / step / quit
```

> **限制**: msDebug 为交互式调试器，不支持通过 plink 非交互式执行。

### op_ut_run (D-12)

| 项目 | 值 |
|------|-----|
| 路径 | `/usr/local/Ascend/cann-8.5.0/python/site-packages/op_test_frame/scripts/op_ut_run` |
| 依赖 | coverage (已安装), op_test_frame (CANN 内置) |
| 状态 | **需要 ADK Simulator (未安装)** |

- 错误: `UnboundLocalError: cannot access local variable run_cfg`
- 根因: ADK simulator 未安装 (`~/.mindstudio/huawei/adk/` 不存在)

**替代方案**: 通过 Python ctypes 调用 `aclnnSvdFusedLinear` 完成实际硬件测试 (Step 5, 8/8 PASS) + msSanitizer 3 模式 0 errors (Step 4)。

---

## Step 9 — 三路性能对比 (D-13)

### 测试配置

- Shape: dIn=64, dOut=128, rank=8, batch=4
- Platform: Ascend 910B4, CANN 8.5.0

### 性能结果

| 方法 | 耗时 (us) | 运行平台 | 说明 |
|------|:---------:|----------|------|
| 1. Full $W \cdot x$ (torch.mm) | **20.46** | NPU Cube | 基线 — 全矩阵乘法 |
| 2. Non-fused $B \cdot (A \cdot x)$ (2× torch.mm) | **10.01** | NPU Cube | 两次小矩阵乘法 |
| 3. Fused SVD 自定义算子 (msProf) | **143.60** | NPU Vector | 标量循环实现 |

### FLOPs 分析

$$\text{Full } W \cdot x: 2 \times 128 \times 64 \times 4 = 65{,}536 \text{ FLOPs}$$

$$\text{SVD } B \cdot (A \cdot x): 2 \times (8 \times 64 \times 4 + 128 \times 8 \times 4) = 12{,}288 \text{ FLOPs}$$

$$\text{FLOPs ratio} = \frac{12{,}288}{65{,}536} = 0.1875 \quad (\textbf{81.2\% reduction})$$

### 关键观察

1. **Non-fused torch.mm ×2 比单次全矩阵乘法更快 (~2×)** — 两个小矩阵 (8×64, 128×8) 远小于全矩阵 128×64，NPU Cube 单元高效处理小矩阵。
2. **自定义融合算子 (143.60 us) 比 non-fused torch.mm ×2 慢约 14×** — 根因：标量计算占 97.9%，向量/Cube 利用率为零。Kernel 使用逐元素标量循环而非硬件 Cube MatMul 指令。
3. **融合节省的 GM 访问在小规模下可忽略** — 中间结果 $t$ 仅 8×4×2=64 字节。

### 数据采集说明

- 方法 1 & 2: 通过 `torch.mm` NPU 测量 (warmup=20, repeat=200)
- 方法 3: 通过 `msprof` 采集 (Task Duration = 143.603 us)
- 自定义算子 ACLNN 首次调用触发 CANN 内部 JIT 编译 (~5-10 min)

### 性能优化路线图

| 优化策略 | 预期效果 |
|----------|----------|
| 使用 Cube MatMul (MMAD) 指令替代标量循环 | ~10-50× 提升，可与 torch.mm 竞争 |
| 增大 batch/matrix 尺寸以放大融合收益 | 中间结果 GM 开销占比增加 |
| 使用 double buffering 数据流水 | 计算与搬运重叠 |

---

## 关键问题及解决方案

| # | 问题 | 解决方案 |
|---|------|----------|
| 1 | ccec 拒绝 `half * half` 标量运算 | 使用 `float` 累加: `float acc += (float)a * (float)b` |
| 2 | `torch_npu` 无 `_npu_native_forward` API | ctypes 直接调用 `libcust_opapi.so` ACLNN API |
| 3 | `cstdint not found` 编译错误 | 设置 `CPLUS_INCLUDE_PATH` |
| 4 | msSanitizer 找不到 | 路径为小写 `mssanitizer` |
| 5 | msOpST ACL 运行时错误 | 改用 Python ctypes 多 shape 测试 (8/8 PASS) |
| 6 | 参考计算不匹配 kernel | 中间结果 $t$ 必须存为 `half` 匹配 kernel 行为 |
| 7 | `torch.mm` 触发 inductor 编译风暴 (32 workers) | `TORCHDYNAMO_DISABLE=1` + `TORCH_COMPILE_DISABLE=1` + `torch._dynamo.config.disable = True` |
| 8 | ACLNN matmul 首次编译 >10min | 跳过实时基准，使用 msProf 数据作为 ground truth |

---

## 项目文件清单

```
/root/svd-operator-project/
├── ops/svd_fused_linear.json           # msOpGen 输入定义
├── SvdFusedLinear/                      # 算子项目
│   ├── op_kernel/svd_fused_linear.cpp   # Kernel 核心代码 (AscendC)
│   ├── op_host/svd_fused_linear.cpp     # Host 代码 (Tiling/InferShape)
│   └── op_host/svd_fused_linear_tiling.h
├── run_op.py                            # ctypes ACLNN 调用脚本
├── benchmarks/
│   └── bench_two_way.py                 # 两路基准测试脚本
├── st_cases/                            # msOpST 测试用例
├── ut_cases/                            # op_ut_run 测试用例
└── reports/
    ├── D1-project-structure.txt
    ├── D2-kernel-snippet.txt
    ├── D3-build-log.txt
    ├── D4-memcheck.txt
    ├── D4-racecheck.txt
    ├── D4-initcheck.txt
    ├── D5-msopst-multitest.txt
    ├── D6-op-summary.csv
    ├── D6-task-time.csv
    ├── D7-perf-tuning-compare.md
    ├── D11-msdebug-doc.md
    ├── D12-op-ut-run.md
    ├── D13-three-way-compare.txt
    ├── D14-final-summary.md
    ├── SVD-Operator-Full-Report.md       ← 本文件
    └── prof_v1/, prof_v2/, prof_v3/      # msProf 性能分析原始数据
```

---

## 数据采集清单总表

| 编号 | 数据项 | 状态 | 文件 |
|:----:|--------|:----:|------|
| D-1 | 项目结构 & msOpGen 输出 | ✅ | D1-project-structure.txt |
| D-2 | Kernel/Host 代码片段 | ✅ | D2-kernel-snippet.txt |
| D-3 | 编译日志 & 精度验证 | ✅ | D3-build-log.txt |
| D-4 | msSanitizer 三检 | ✅ | D4-memcheck/racecheck/initcheck.txt |
| D-5 | 多 shape 测试 (msOpST) | ✅ | D5-msopst-multitest.txt |
| D-6 | msProf 性能基线 | ✅ | D6-op-summary.csv, D6-task-time.csv |
| D-7 | 性能调优对比 | ✅ | D7-perf-tuning-compare.md |
| D-8 | 编译优化报告 | ⚠️ | (合并在 D-7，tileLength 调优) |
| D-11 | msDebug 文档 | ✅ | D11-msdebug-doc.md |
| D-12 | op_ut_run 文档 | ✅ | D12-op-ut-run.md |
| D-13 | 三路性能对比 | ✅ | D13-three-way-compare.txt |
| D-14 | 最终汇总 | ✅ | D14-final-summary.md |

---

> **报告生成日期**: 2026-04-06  
> **设备**: Ascend 910B4 @ 7.6.16.155  
> **生成方式**: 合并 D1-D14 原始报告数据
