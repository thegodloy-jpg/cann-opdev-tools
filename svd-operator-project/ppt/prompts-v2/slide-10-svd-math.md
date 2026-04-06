# Slide 10: SVD 矩阵分解的数学原理

## 提示词

请生成一张 PPT 页面，讲解 SVD 矩阵分解的数学原理，要求如下：

**标题**: SVD 矩阵分解 — 用小矩阵替代大矩阵

**上方 — 公式推导** (使用数学排版):

原始线性层：
$$y = W \cdot x \quad W \in \mathbb{R}^{d_{out} \times d_{in}} \quad \text{→ 1 次大 MatMul}$$

SVD 低秩近似：
$$W \approx B \cdot A \quad A \in \mathbb{R}^{r \times d_{in}},\; B \in \mathbb{R}^{d_{out} \times r}$$

分解后计算：
$$y = B \cdot (A \cdot x) \quad \text{→ 2 次小 MatMul}$$

核心条件：当 $r \ll \min(d_{in}, d_{out})$ 时，计算量大幅降低

**中部 — 计算量对比表**:

| 方式 | 计算公式 | FLOPs (d=4096, r=64) |
|------|---------|----------------------|
| 原始 $W \cdot x$ | $d_{out} \times d_{in}$ | 16,777,216 |
| SVD $B \cdot (A \cdot x)$ | $r \times (d_{in} + d_{out})$ | 524,288 (**32× 减少**) |

**底部 — 直观示意图**:
- 左边：一个大矩阵 W (用大色块表示)
- 中间：≈ 号
- 右边：两个细长矩阵 B 和 A 相乘 (用两个窄色块表示)
- 标注 r 远小于 d

**视觉要求**:
- 公式用大字号、清晰的数学排版
- 对比表中 "32× 减少" 用红色/橙色高亮
- 底部矩阵示意图用色块表示维度大小的差异
- 整体教学风格，适合初学者理解
