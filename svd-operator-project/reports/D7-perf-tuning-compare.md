# Step 7: 性能调优对比报告

## 测试配置
- Shape: x=[64,1], mat_a=[8,64], mat_b=[256,8], y=[256,1]
- dtype: fp16
- SoC: Ascend 910B4
- Freq: 1650 MHz
- Kernel 类型: AI_VECTOR_CORE (标量循环实现)

## tileLength 参数对比

| 指标 | V1 (tileLen=256) | V2 (tileLen=64) | V3 (tileLen=1024) |
|------|------------------|-----------------|-------------------|
| Task Duration (us) | 141.603 | 142.783 | 142.583 |
| aiv_time (us) | 141.068 | 142.221 | 142.028 |
| aiv_scalar_ratio | 98.76% | 98.70% | 98.69% |
| aiv_vec_ratio | 0.014% | 0.014% | 0.014% |
| aiv_mte2_ratio (读GM) | 0.49% | 0.48% | 0.48% |
| aiv_mte3_ratio (写GM) | 0.10% | 0.10% | 0.08% |
| GM→UB (KB) | 3.625 | 3.625 | 3.625 |
| UB→GM (KB) | 1.000 | 1.000 | 1.000 |
| aiv_ub_read_bw_scalar (GB/s) | 1.298 | N/A | N/A |
| aiv_ub_write_bw_scalar (GB/s) | 0.057 | N/A | N/A |

## 分析

### 1. tileLength 对性能影响极小
- 三种 tileLength (64/256/1024) 的性能差异在 ±1us 以内 (~0.8%)
- 原因: 当前 kernel 未使用 tileLength 做实际的计算分片, 计算由 dIn/dOut/rank/batch 决定
- tileLength 仅传入 kernel 但未在计算循环中使用

### 2. 性能瓶颈分析
- **标量计算占 98.7%**: kernel 使用 GetValue/SetValue 逐元素访问, 编译为标量指令
- **向量利用率 ≈ 0%**: 无矢量/矩阵指令使用
- **数据搬移仅占 ~0.6%**: 计算远大于数据搬运, 属于 Compute Bound
- **最佳 tileLength**: V1 (256) 略优, 约 141.6us

### 3. 优化建议
- 使用 AscendC 矢量 API (Mul/Add/ReduceSum) 替代标量循环 → 可大幅提升 vec_ratio
- 使用 Matmul 内建 API 调用 Cube 单元 → cube_ratio 可从 0% 提升
- 预期优化后性能可提升 10-100x

