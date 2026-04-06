# SVD 矩阵分解融合算子项目

> 以初学者视角，通过实现 SVD 矩阵分解融合算子（将大矩阵乘法拆为两次小矩阵乘法），完整展示 CANN 算子开发工具链的学习和应用过程。

## 项目概述

- **算子功能**: `y = B · (A · x)` — 将大矩阵 W 通过 SVD 分解为 B·A，用两次小矩阵乘替代一次大矩阵乘
- **目标硬件**: Ascend 910B2C
- **核心价值**:
  - 计算加速：O(d²) → O(r·d)，当 rank 远小于 d 时显著减少计算量
  - 融合优化：将 2 次独立 MatMul 融合为 1 个 Kernel，消除中间结果的 GM 读写

## 目录结构

```
svd-operator-project/
├── docs/                           ← 文档
│   ├── current-ppt-review.md       ← 现有 PPT 审视报告
│   └── project-requirements.md     ← 需求与诉求文档
├── ops/                            ← 算子代码
│   └── svd_fused_linear.json       ← 算子原型定义 (msOpGen 输入)
├── scripts/                        ← 自动化验证脚本（实操时填充）
├── benchmarks/                     ← 性能对比脚本（实操时填充）
├── reports/                        ← 实操报告（实操时填充）
└── ppt/                            ← PPT 输出
    └── ppt-outline.md              ← PPT 大纲（20 页）
```

## 快速导航

| 文档 | 用途 |
|------|------|
| [docs/current-ppt-review.md](docs/current-ppt-review.md) | 对现有 PPT 的逻辑审视：视角错位、数据真实性问题 |
| [docs/project-requirements.md](docs/project-requirements.md) | 完整需求文档：SVD 算子设计、数据采集计划、执行计划 |
| [ppt/ppt-outline.md](ppt/ppt-outline.md) | 新 PPT 大纲：20 页初学者分享叙事结构 |
| [ops/svd_fused_linear.json](ops/svd_fused_linear.json) | 算子原型 JSON（msOpGen 输入文件） |

## 下一步

1. 在 NPU 环境上执行 Phase 1（算子实现 + 编译 + 精度验证）
2. 执行 Phase 2（工具链全流程验证 + 数据采集）
3. 执行 Phase 3（性能对比实验）
4. 根据真实数据回填 PPT 大纲中的"待采集"字段
5. 撰写 PPT 内容文稿 + 生成 PPT 文件
