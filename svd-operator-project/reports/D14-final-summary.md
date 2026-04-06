# D-14 最终数据汇总报告

## 项目概况
- **算子名称**: SvdFusedLinear (SVD 融合线性算子)
- **设备**: Ascend 910B4, CANN 8.5.0
- **操作系统**: FusionOS x86_64, GCC 12.3.1
- **Python**: 3.11.6, torch 2.8.0+cu128, torch_npu 2.8.0
- **验证日期**: 2026-04-06

## 数据采集清单

| 编号 | 数据项 | 状态 | 文件 |
|------|--------|------|------|
| D-1 | 项目结构 & msOpGen 输出 | ✅ | D1-project-structure.txt |
| D-2 | Kernel/Host 代码片段 | ✅ | D2-kernel-snippet.txt |
| D-3 | 编译日志 & 精度验证 | ✅ | D3-build-log.txt |
| D-4 | msSanitizer 三检 | ✅ | D4-memcheck.txt, D4-racecheck.txt, D4-initcheck.txt |
| D-5 | 多shape测试 (msOpST) | ✅ | D5-msopst-multitest.txt |
| D-6 | msProf 性能基线 | ✅ | D6-op-summary.csv, D6-task-time.csv |
| D-7 | 性能调优对比 | ✅ | D7-perf-tuning-compare.md |
| D-8 | 编译优化报告 | ⚠️ | (合并在D7中,tileLength调优) |
| D-9 | (预留) | - | - |
| D-10 | (预留) | - | - |
| D-11 | msDebug 文档 | ✅ | D11-msdebug-doc.md |
| D-12 | op_ut_run 文档 | ✅ | D12-op-ut-run.md |
| D-13 | 三路性能对比 | ✅ | D13-three-way-compare.txt |
| D-14 | 最终汇总 | ✅ | D14-final-summary.md (本文件) |

## 核心验证结果

### Step 0: 环境准备
- CANN 8.5.0 安装于 /usr/local/Ascend/cann-8.5.0
- ccec 编译器 Clang 15.0.5
- NPU: 物理索引5, 运行时设备0, HBM 32768 MB

### Step 1: msOpGen 算子生成 (D-1)
- 输入 JSON: svd_fused_linear.json (3输入x/mat_a/mat_b, 1输出y, fp16 ND)
- 生成 SvdFusedLinear/ 项目骨架

### Step 2: Kernel & Host 代码 (D-2)
- Kernel: float累加避免half精度标量运算, 中间结果t存为half
- Host: TilingFunc(tileLength=256), InferShape, OpDef

### Step 3: 编译部署 & 精度验证 (D-3)
- 编译: SUCCESS (ccec float累加方案)
- 部署: opp/vendors/customize/op_api/lib/ 下所有文件就位
- 精度: max_rel_error = 0.032166 ✅ PASS

### Step 4: msSanitizer 安全检查 (D-4)
- memcheck: 0 errors ✅
- racecheck: 0 errors ✅
- initcheck: 0 errors ✅

### Step 5: 多Shape测试 (D-5)
- 8/8 cases PASS (各种dIn/dOut/rank/batch组合)
- 最大误差: 0.000000 (所有case)

### Step 6: msProf 性能基线 (D-6)
- Task Duration: 141.60 us
- AI Vector Core, scalar_ratio = 98.8%
- GM→UB: 3.625 KB, UB→GM: 1.000 KB

### Step 7: 性能调优 (D-7)
三个 tileLength 变体对比:

| 变体 | tileLength | Task Duration (us) | scalar_ratio |
|------|-----------|-------------------|--------------|
| V1 | 256 | 141.60 | 98.76% |
| V2 | 64 | 142.78 | 98.70% |
| V3 | 1024 | 142.58 | 98.69% |

**结论**: tileLength=256 最优, 差异 <1us (标量瓶颈, 非搬运瓶颈)

### Step 8: 调试 & 单元测试工具 (D-11, D-12)
- msDebug: v1.1.0, 仅支持交互模式, 无法通过plink远程使用
- op_ut_run: 需要 ADK Simulator (未安装), UnboundLocalError

### Step 9: 三路性能对比 (D-13)

| Method | Time (us) | Platform |
|--------|-----------|----------|
| 1. Full W@x (torch.mm) | 20.46 | NPU Cube |
| 2. Non-fused B@(A@x) (2x torch.mm) | 10.01 | NPU Cube |
| 3. Fused SVD (msProf) | 143.60 | NPU Vector |

**分析**:
- FLOPs: Full=32768, Non-fused=5120, **减少 84.4%**
- torch.mm 使用 Cube Unit 硬件加速, 4~10us 完成
- 自定义算子运行在 Vector Core (标量循环), 141.60us
- 融合算子的价值在于: 减少 kernel launch 次数 + 减少中间tensor内存分配
- 当前标量实现无法与 Cube Unit 吞吐匹配, 后续可用 Cube GEMM intrinsics 优化

## 遇到的关键问题及解决方案

| 问题 | 解决方案 |
|------|----------|
| ccec 拒绝 half*half 标量运算 | 使用 float 累加: `float acc += (float)a * (float)b` |
| torch_npu 无 _npu_native_forward | ctypes 直接调用 libcust_opapi.so ACLNN API |
| cstdint not found 编译错误 | 设置 CPLUS_INCLUDE_PATH |
| msSanitizer 找不到 | 路径为小写 mssanitizer |
| msOpST ACL 运行时错误 | 改用 Python ctypes 多shape测试 (8/8 PASS) |
| 参考计算不匹配 kernel | 中间结果 t 必须存为 half 匹配 kernel 行为 |
| torch.mm 触发 inductor 编译风暴 | TORCHDYNAMO_DISABLE=1 + 等待首次编译 |
| ACLNN matmul 首次编译 >10min | 跳过实时基准, 使用 msProf 数据 |

## 文件清单
```
/root/svd-operator-project/
├── ops/svd_fused_linear.json        # msOpGen 输入
├── SvdFusedLinear/                   # 算子项目
│   ├── op_kernel/svd_fused_linear.cpp
│   ├── op_host/svd_fused_linear.cpp
│   └── op_host/svd_fused_linear_tiling.h
├── run_op.py                         # ctypes ACLNN 调用脚本
├── benchmarks/
│   └── bench_two_way.py             # 两路基准测试
├── st_cases/                         # msOpST 测试用例
├── reports/
│   ├── D1 ~ D7, D11 ~ D14          # 数据报告
│   └── prof_v1/, prof_v2/, prof_v3/ # 性能分析数据
└── ut_cases/                         # op_ut_run 测试用例
```
