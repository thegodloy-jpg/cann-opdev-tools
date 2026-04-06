# Slide 3: SVD 矩阵分解原理 — 提示词

## 场景
简明解释 SVD 分解的数学原理和融合优化方向，是理论基础页。

---

## 给 Gemini 的提示词

### 用于生成 PicDoc 公式图 + 数据流图

```
你是一个学术 PPT 配图专家。请将以下 SVD 矩阵分解内容转换为两张并排的信息图描述。

内容：

**左图 - SVD 分解公式**
原始: y = W · x        W ∈ R^(d_out × d_in)     → 1 次大 MatMul
SVD:  W ≈ B · A        A ∈ R^(r × d_in), B ∈ R^(d_out × r)
分解: y = B · (A · x)                           → 2 次小 MatMul
当 r << d_in, d_out 时，计算量大幅降低！

**计算量对比**:
| 方式 | 计算量 (FLOPs) | 例子 (d=4096, r=64) |
|------|----------------|---------------------|
| 原始 W·x | d_out × d_in | 16,777,216 |
| SVD B·(A·x) | r×(d_in+d_out) | 524,288 (32× 减少) |

**右图 - 非融合 vs 融合数据流**
非融合（2 个独立 Kernel，中间结果落 GM）:
x → [Kernel1: A·x] → t (写GM) → [Kernel2: B·t] (读GM) → y
                       ↑ 多了一次 GM 写+读

融合（1 个 Kernel，中间结果留在 UB）:
x → [SvdFusedLinear: t=A·x(留UB) → y=B·t] → y
      ↑ 零次中间 GM 读写

输出格式：
- 两张图的标题、布局
- 公式使用 LaTeX 语法
- 数据流用箭头和方框表示
- 融合优势用绿色高亮
```

### Gemini 预期输出

```
=== 左图: SVD Matrix Decomposition ===

Title: "SVD Compression: Replace 1 Large MatMul with 2 Small MatMuls"

Visual Layout:
┌─────────────────────────────────────────┐
│  Original:  y = W · x                   │
│             W ∈ ℝ^(d_out × d_in)        │
│             → 1 Large MatMul            │
├─────────────────────────────────────────┤
│  SVD:       W ≈ B · A                   │
│             A ∈ ℝ^(r × d_in)            │
│             B ∈ ℝ^(d_out × r)           │
│             → y = B · (A · x)           │
│             → 2 Small MatMuls           │
└─────────────────────────────────────────┘

Comparison Table:
| Method | FLOPs (d=4096, r=64) | Savings |
|--------|---------------------|---------|
| Full W·x | 16,777,216 | baseline |
| SVD B·(A·x) | 524,288 | **32× less** |

Key Formula (center, large):
$$ \text{Speedup} = \frac{d}{2r} \quad \text{when } d_{in} = d_{out} = d $$

Color: Blue (#4A90D9) for formulas, Green (#50C878) for savings


=== 右图: Non-Fused vs Fused Data Flow ===

Title: "Fusion Benefit: Eliminate GM Read/Write for Intermediate t"

Non-Fused (2 Kernels):
┌───┐    ┌──────────┐    ┌─────┐    ┌──────────┐    ┌───┐
│ x │ → │ Kernel 1 │ → │ GM  │ → │ Kernel 2 │ → │ y │
└───┘    │ t = A·x  │    │ (t) │    │ y = B·t  │    └───┘
         └──────────┘    └─────┘    └──────────┘
                          ↑ WRITE     ↑ READ
                         (Extra GM access)

Fused (1 Kernel):
┌───┐    ┌────────────────────────┐    ┌───┐
│ x │ → │ SvdFusedLinear         │ → │ y │
└───┘    │ t = A·x (stay in UB)  │    └───┘
         │ y = B·t (from UB)     │
         └────────────────────────┘
                 ↑ t never touches GM

Highlight Box (Green):
"Fusion saves: 1 GM write + 1 GM read for intermediate tensor t"
```

---

## 给 NotebookLM 的完整页面描述

```
Slide 3: SVD 矩阵分解的思路 + 融合优化

叙事核心: 简明解释数学原理和优化方向

左侧内容:
- 原始: y = W · x, W 是 d_out × d_in 大矩阵
- SVD 分解: W ≈ B · A, A 是 r × d_in, B 是 d_out × r
- 计算: y = B · (A · x), 两个小矩阵乘法
- 当 r << d 时，FLOPs 降为 r×(d_in+d_out)
- 例：d=4096, r=64 时，32× 计算量减少

右侧内容:
- 非融合: 2 个 Kernel，中间结果 t 写 GM 再读 GM
- 融合: 1 个 Kernel，t 保留在 UB，不落 GM
- 融合省下: 1 次 GM 写 + 1 次 GM 读

公式高亮:
Speedup = d / (2r)，当 d_in = d_out = d

配图需求:
- 左图: 公式推导 + 计算量对比表
- 右图: 数据流对比图（箭头 + 方框）
```
