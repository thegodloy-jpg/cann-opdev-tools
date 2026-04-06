# Slide 11: msProf 性能基线 — 提示词

## 场景
展示 msProf 采集的性能数据，揭示 "scalar 98% / Cube 0%" 的核心问题。

---

## 给 Gemini 的提示词

### 用于生成 PicDoc 性能指标表

```
你是一个学术 PPT 配图专家。请将以下 msProf 性能数据转换为一张带警示标注的指标表。

数据:
| 指标 | 值 | 分析 |
|------|-----|------|
| 总延迟 | 143.6 μs | Kernel 执行时间 |
| Task Type | AI_VECTOR_CORE | ⚠️ 未使用 Cube |
| aiv_scalar_ratio | 97.9% | 标量循环主导 |
| aiv_vec_ratio | 0.014% | 几乎零向量指令 |
| cube_utilization | 0.0% | ⚠️ Cube 完全未启用 |
| MTE2 (读GM) | 0.49% | 数据搬移极小 |
| MTE3 (写GM) | 0.10% | 数据搬移极小 |

要求:
1. 表格形式，关键问题行用红色/黄色警示
2. scalar_ratio 97.9% 和 cube_utilization 0% 需要特别突出
3. 添加底部总结: "关键发现: 算子运行在 Vector Core，标量计算占 98%，Cube 利用率为零"
4. 学术配色（蓝/红警示）

输出格式：
- 表格标题
- 每行的颜色标注规则
- 警示图标位置
- 总结文字
```

### Gemini 预期输出

```
Title: msProf Performance Baseline (x=[64,4] A=[8,64] B=[128,8])

Table Layout:
┌─────────────────┬────────────┬─────────────────────────┐
│ Metric          │ Value      │ Analysis                │
├─────────────────┼────────────┼─────────────────────────┤
│ Total Latency   │ 143.6 μs   │ Kernel execution time   │
├─────────────────┼────────────┼─────────────────────────┤
│ Task Type       │ AI_VECTOR  │ ⚠️ Not using Cube Unit │ ← Yellow
├─────────────────┼────────────┼─────────────────────────┤
│ aiv_scalar_ratio│ **97.9%**  │ Scalar loop dominant    │ ← RED
├─────────────────┼────────────┼─────────────────────────┤
│ aiv_vec_ratio   │ 0.014%     │ Almost zero vector ops  │ ← Yellow
├─────────────────┼────────────┼─────────────────────────┤
│ cube_utilization│ **0.0%**   │ ⚠️ Cube completely idle │ ← RED
├─────────────────┼────────────┼─────────────────────────┤
│ MTE2 (Read GM)  │ 0.49%      │ Minimal data transfer   │
├─────────────────┼────────────┼─────────────────────────┤
│ MTE3 (Write GM) │ 0.10%      │ Minimal data transfer   │
└─────────────────┴────────────┴─────────────────────────┘

Color Rules:
- Red (#E74C3C): aiv_scalar_ratio, cube_utilization
- Yellow (#F39C12): Task Type, aiv_vec_ratio
- Blue (#4A90D9): Others

Footer Summary (Bold, Red Box):
"🔴 Key Finding: Kernel runs on Vector Core with 98% scalar computation.
   Cube utilization is ZERO — this is the root cause of slow performance!"
```

---

## 给 NotebookLM 的完整页面描述

```
Slide 11: 它够快吗？ (msProf)

叙事核心: 算子跑通了，但我想知道它到底有多快、瓶颈在哪

内容:
- Profiling 命令: msprof op --output=./prof_svd --application=run_op.py
- 测试 shape: x=[64,4] A=[8,64] B=[128,8]

关键性能指标表:
| 指标 | 值 | 分析 |
|------|-----|------|
| 总延迟 | 143.6 μs | Kernel 执行时间 |
| Task Type | AI_VECTOR_CORE | ⚠️ 未使用 Cube |
| aiv_scalar_ratio | 97.9% | 标量循环主导 |
| aiv_vec_ratio | 0.014% | 几乎零向量指令 |
| cube_utilization | 0.0% | ⚠️ Cube 完全未启用 |
| MTE2 (读GM) | 0.49% | 数据搬移极小 |
| MTE3 (写GM) | 0.10% | 数据搬移极小 |

关键发现（红色高亮）:
"算子运行在 Vector Core，标量计算占 98%，Cube 利用率为零！这是性能瓶颈的根因"

配图需求:
- 指标表，关键问题行用红色警示
- scalar 98% 和 cube 0% 需要特别突出
```

---

## Python 代码生成（可选）

```
请生成 Python matplotlib 代码，绘制以下利用率堆叠条形图：

数据:
categories = ["Compute", "Memory"]
scalar = [97.9, 0]
vector = [0.014, 0]
cube = [0.0, 0]
mte = [0, 0.59]  # MTE2 + MTE3

要求:
1. 水平堆叠条形图
2. Scalar 用红色（警示）
3. Vector/Cube 用灰色（未利用）
4. 添加 "98% Scalar — Cube 0%" 标注
5. 标题: "Hardware Utilization Breakdown"
```
