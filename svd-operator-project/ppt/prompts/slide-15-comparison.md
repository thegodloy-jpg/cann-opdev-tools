# Slide 15: 三路性能对比 — 提示词

## 场景
展示 "原始大矩阵 vs 非融合 SVD vs 融合 SVD" 的性能对比，是整个 PPT 的核心数据页。

---

## 给 Gemini 的提示词

### 用于生成 PicDoc 柱状图

```
你是一个学术 PPT 配图专家。请将以下性能对比数据转换为适合生成分组柱状图的结构化描述。

要求：
1. 推荐分组柱状图，X轴为方法名，Y轴为延迟(μs)
2. 最佳结果（最短延迟）加粗突出
3. 学术配色（蓝/紫/橙系）
4. 添加性能加速比标注

数据：
| 方法 | 耗时 (μs) | 硬件单元 | FLOPs | 说明 |
|------|--------:|---------|------:|------|
| 原始 W·x (torch.mm) | 20.5 | NPU Cube | 65,536 | 基线 |
| 非融合 SVD B·(A·x) | 10.0 | NPU Cube | 12,288 | SVD 有效: 2× 加速 |
| 融合 SVD (自定义算子) | 143.6 | NPU Vector | 12,288 | 标量循环实现 |

关键结论：
- SVD 分解减少 81% FLOPs（65,536 → 12,288）策略正确
- 非融合 torch.mm ×2 已实现 2× 加速 (20.5 → 10.0 μs)
- 融合算子反而慢 14×，根因：标量循环 vs Cube MMAD 的 37× 吞吐差

输出格式：
- 图表标题
- X轴/Y轴说明
- 每个柱子的颜色和标签
- 加速比标注位置
```

### Gemini 预期输出

```
Title: Three-Way Performance Comparison (dIn=64, dOut=128, rank=8, batch=4)

Chart Type: Grouped Bar Chart

X-Axis: Method
- "Full W·x (torch.mm)"
- "Non-Fused SVD (2×torch.mm)"
- "Fused SVD (Custom Op)"

Y-Axis: Latency (μs)

Bars:
| Method | Value | Color | Annotation |
|--------|-------|-------|------------|
| Full W·x | 20.5 μs | #4A90D9 (Blue) | baseline |
| Non-Fused SVD | 10.0 μs | #50C878 (Green) | ✓ 2× speedup |
| Fused SVD | 143.6 μs | #E74C3C (Red) | ⚠ 14× slower |

Annotations:
- Arrow from 20.5 to 10.0: "2× faster (SVD FLOPs reduction works!)"
- Arrow from 10.0 to 143.6: "14× slower (Scalar loop, Cube=0%)"
- Box: "Root Cause: 37× throughput gap (Cube MMAD vs Scalar)"

Key Insight Callout:
"SVD math is correct (81% FLOPs reduction) — but implementation must use Cube, not Vector Core"
```

---

## 给 NotebookLM 的完整页面描述

```
Slide 15: 性能决战 — 原始大矩阵 vs 非融合 SVD vs 融合 SVD

叙事核心: 三方对比，用数据揭示 "SVD 分解策略正确 vs 实现硬件选择错误" 的核心矛盾

内容:
- 测试配置：dIn=64, dOut=128, rank=8, batch=4, Ascend 910B4
- 三路对比表：
  | 方法 | 耗时(μs) | 硬件 | FLOPs |
  |------|------:|------|------:|
  | Full W·x (torch.mm) | 20.5 | Cube | 65,536 |
  | Non-Fused SVD B·(A·x) | 10.0 | Cube | 12,288 |
  | Fused SVD (Custom Op) | 143.6 | Vector | 12,288 |

- 关键结论：
  1. SVD 分解减少 81% FLOPs ✓
  2. 非融合 torch.mm×2 已达 2× 加速 ✓
  3. 融合算子慢 14× — 根因: scalar 98% / Cube 0%

- 性能优化路线表：
  | 方案 | 做法 | 预期 |
  |------|------|------|
  | A (推荐) | AscendC Matmul API | ~10 μs |
  | B | 向量 API | ~15 μs |
  | C | 直接用 torch.mm | 已达 10 μs |

配图需求: 三列柱状图，Non-Fused 柱子用绿色突出（当前最优）
```

---

## Python 代码生成（可选）

如果需要本地生成图表，使用以下提示词：

```
请生成 Python matplotlib 代码，绘制以下三路性能对比柱状图：

数据:
methods = ["Full W·x\n(torch.mm)", "Non-Fused SVD\n(2×torch.mm)", "Fused SVD\n(Custom Op)"]
latencies = [20.5, 10.0, 143.6]
colors = ["#4A90D9", "#50C878", "#E74C3C"]

要求:
1. 单列柱状图，Y轴为延迟(μs)，对数刻度
2. 每个柱子上方标注数值
3. 10.0μs 柱子用绿色 + "✓ Best" 标注
4. 143.6μs 柱子用红色 + "⚠ 14× slower" 标注
5. 添加参考线 y=10 虚线
6. 标题: "Three-Way Latency Comparison (Ascend 910B4)"
7. 保存为 comparison.png (300dpi) 和 comparison.svg
```
