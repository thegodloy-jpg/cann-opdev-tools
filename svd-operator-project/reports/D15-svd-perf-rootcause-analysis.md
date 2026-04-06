# D-15 SVD 融合算子性能差距根因分析

## 背景

Step 9 三路性能对比显示：

| 方法 | 耗时 (us) | 硬件单元 |
|------|-----------|----------|
| Full W@x (torch.mm) | 20.46 | NPU Cube Unit |
| Non-fused B@(A@x) (torch.mm ×2) | 10.01 | NPU Cube Unit |
| Fused SVD (自定义算子) | 143.60 | NPU Vector Core (标量) |

SVD 分解减少了 81.2% 的 FLOPs（65,536 → 12,288），但自定义融合算子反而比原始矩阵乘法慢了 **14 倍**。

---

## 根因 1：标量实现 vs Cube 硬件加速器（根本原因）

### 硬件架构差异

Ascend 910B 拥有两类计算单元：

- **Cube Unit (矩阵乘加器)**：专用矩阵乘法加速器，单周期可完成 16×16 矩阵乘加（MMAD），吞吐量极高
- **AI Vector Core**：通用向量/标量计算单元，可做逐元素运算，但矩阵乘法效率远低于 Cube

### profiling 数据佐证

来自 D6-op-summary.csv：

| 指标 | 值 |
|------|-----|
| Task Type | AI_VECTOR_CORE |
| aiv_scalar_ratio | **97.9%** |
| aiv_vec_ratio | 0.014% |
| cube_utilization | **0.000%** |

自定义 kernel 98% 的时间花在标量指令上，Cube Unit 完全未使用。

### Kernel 代码问题

D2-kernel-snippet.txt 中的 Compute() 实现：

```cpp
// 嵌套 for 循环 + 逐元素 GetValue/SetValue
for (r = 0; r < rank; r++)
    for (b = 0; b < batch; b++) {
        float acc = 0;
        for (k = 0; k < dIn; k++)
            acc += (float)aLocal.GetValue(r * dIn + k)
                 * (float)xLocal.GetValue(k * batch + b);
        tLocal.SetValue(r * batch + b, (half)acc);
    }
```

三个致命问题：
1. **逐元素 GetValue/SetValue**：每次只处理 1 个元素，无法利用 SIMD 向量指令
2. **float 累加**：ccec 不支持 half*half 标量运算，被迫提升为 float，增加标量指令数
3. **零矩阵指令使用**：未调用 AscendC 的 Matmul API，Cube Unit 完全闲置

**类比：有挖掘机不用，用铁锹一铲一铲挖土。**

---

## 根因 2：FLOPs 减少 ≠ 性能提升

FLOPs 只衡量数学运算量，实际性能取决于：

```
实际耗时 = FLOPs / 硬件吞吐量 (FLOPS)
```

| 方法 | FLOPs | 硬件吞吐量 | 实际耗时 |
|------|-------|-----------|---------|
| torch.mm (Cube) | 65,536 | 极高 (Cube MMAD) | 20.46 us |
| 非融合 B@(A@x) (Cube) | 12,288 | 极高 (Cube MMAD) | 10.01 us |
| 融合算子 (标量) | 12,288 | 极低 (逐元素标量) | 143.60 us |

关键对比：非融合方案 B@(A@x) 同样使用 SVD 分解后的 12,288 FLOPs，且都走 Cube Unit，确实实现了 **2× 加速**（20.46→10.01 us）。这证明：

- **SVD 分解减少 FLOPs 的数学策略是正确的**
- **但必须在相同的硬件加速器上执行才能体现优势**

---

## 根因 3：融合收益在当前 shape 下可忽略

### 数据搬移极小

来自 D7-perf-tuning-compare.md：

| 指标 | 值 |
|------|-----|
| GM→UB 数据量 | 3.625 KB |
| UB→GM 数据量 | 1.000 KB |
| 数据搬移占比 | ~0.6% |

融合省下的中间结果 t 的 GM 读写开销：
```
t 大小 = rank × batch × sizeof(half) = 8 × 4 × 2 = 64 bytes
```

64 bytes 的 GM 访问在 NPU 上耗时 < 0.1 us，相比 143 us 的标量计算开销**完全可以忽略**。

### 融合的真正价值

融合在以下场景下才有实际收益：
- **大 shape**：中间结果 t 很大，GM 访问延迟显著
- **多次调用**：节省 kernel launch 次数和内存分配开销
- **显存受限**：避免分配中间 tensor 的显存

---

## 根因 4：tileLength 调参无法解决根本问题

来自 D7 的三组 tileLength 对比：

| tileLength | Task Duration (us) | 差异 |
|-----------|-------------------|------|
| 64 | 142.78 | - |
| 256 | 141.60 | 最优 |
| 1024 | 142.58 | - |

差异 < 1 us（< 0.8%），进一步证实：
- 瓶颈不在数据搬运/分片策略
- 瓶颈在计算指令本身（标量循环）

---

## 量化分析

### 吞吐量对比估算

```
torch.mm Cube 吞吐量 ≈ 65536 FLOPs / 20.46 us ≈ 3.2 GFLOPS (per kernel)
自定义标量吞吐量 ≈ 12288 FLOPs / 143.60 us ≈ 0.086 GFLOPS (per kernel)
```

Cube 对标量的吞吐量优势：3.2 / 0.086 ≈ **37×**

即使 SVD 将 FLOPs 压缩到原来的 18.8%，37× 的吞吐量劣势仍然导致：
```
0.188 × 37 ≈ 7.0× 慢 (理论)
实测: 143.60 / 20.46 ≈ 7.0× 慢 (与理论一致)
```

---

## 影响因素总结

| 因素 | 影响程度 | 说明 |
|------|---------|------|
| 标量循环 vs Cube MMAD | **根本原因 (37× 吞吐差)** | 计算单元的架构级差异 |
| 零向量指令利用率 | **重要** | vec_ratio = 0.014% |
| float 累加额外开销 | 中等 | 标量运算量翻倍 |
| 融合收益在小 shape 下可忽略 | 次要 | 省 64 bytes GM 访问 |
| tileLength 调参 | 无效 | < 0.8% 差异 |

---

## 解决方案

### 方案 A：使用 AscendC Matmul 内建 API（推荐）

将 kernel 内的矩阵乘法改为调用 Cube Unit：

```cpp
// 替代逐元素循环
AscendC::Matmul<half, half, half> mm;
mm.SetLocalWorkspace(workspace);
mm.Init(tilingData);
mm.Iterate(aLocal, xLocal, tLocal);  // t = A @ x (Cube MMAD)
mm.Iterate(bLocal, tLocal, yLocal);  // y = B @ t (Cube MMAD)
```

预期性能：与 torch.mm 相当（~10 us），同时享受融合的 kernel launch 优化。

### 方案 B：使用 AscendC 向量 API（中间方案）

用 Mul/Add/ReduceSum 替代标量 GetValue/SetValue：
- 预期 vec_ratio 从 0.014% 提升至 >80%
- 预期性能提升 10-30×（至 ~5-15 us）

### 方案 C：直接使用非融合 torch.mm（当前最优实践）

```python
t = torch.mm(A, x)  # Cube
y = torch.mm(B, t)  # Cube
```
- 无需自定义算子，已达 10.01 us
- 在 shape 较小时，这是投入产出比最高的方案

---

## 结论

SVD 分解减少 FLOPs 的数学策略**完全正确**（非融合 Cube 方案已证明 2× 加速），但用 Vector Core 标量循环实现矩阵乘法，完全浪费了 Ascend 910B 的 Cube 硬件加速能力。性能差距的根因是**计算单元的架构级差异**（Cube MMAD vs 标量循环），而非算法本身。

推荐路径：方案 A（Cube Matmul API）> 方案 B（向量 API）> 方案 C（直接用 torch.mm）。
