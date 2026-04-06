# PPT V2 提示词 — 使用指南

> **结构调整**: 先介绍工具 → 再讲 SVD 原理 → 最后展示实施过程

## 文件清单

| 文件 | 对应 Slide | 内容 |
|------|-----------|------|
| [all-slides-v2.md](all-slides-v2.md) | 全部 24 页 | NotebookLM 完整输入 |
| [slide-01-cover.md](slide-01-cover.md) | Slide 1 | 封面 |
| [slide-02-motivation.md](slide-02-motivation.md) | Slide 2 | 动机 |
| [slide-03-tools-overview.md](slide-03-tools-overview.md) | Slide 3 | 工具全景 |
| [slide-04-msopgen.md](slide-04-msopgen.md) | Slide 4 | msOpGen 介绍 |
| [slide-05-mssanitizer.md](slide-05-mssanitizer.md) | Slide 5 | msSanitizer 介绍 |
| [slide-06-msopst.md](slide-06-msopst.md) | Slide 6 | msOpST 介绍 |
| [slide-07-msprof.md](slide-07-msprof.md) | Slide 7 | msProf 介绍 |
| [slide-08-msdebug.md](slide-08-msdebug.md) | Slide 8 | msDebug 介绍 |
| [slide-09-oputrun-msleaks.md](slide-09-oputrun-msleaks.md) | Slide 9 | op_ut_run & msleaks 介绍 |
| [slide-10-svd-math.md](slide-10-svd-math.md) | Slide 10 | SVD 数学原理 |
| [slide-11-fusion-why.md](slide-11-fusion-why.md) | Slide 11 | 为什么要融合 |
| [slide-12-dataflow.md](slide-12-dataflow.md) | Slide 12 | 融合算子数据流设计 |
| [slide-13-step1-msopgen.md](slide-13-step1-msopgen.md) | Slide 13 | 实施: msOpGen 搭骨架 |
| [slide-14-step2-kernel.md](slide-14-step2-kernel.md) | Slide 14 | 实施: 编写 Kernel |
| [slide-15-step3-accuracy.md](slide-15-step3-accuracy.md) | Slide 15 | 实施: 精度验证 |
| [slide-16-step4-sanitizer.md](slide-16-step4-sanitizer.md) | Slide 16 | 实施: msSanitizer 检测 |
| [slide-17-step5-msopst.md](slide-17-step5-msopst.md) | Slide 17 | 实施: msOpST 测试 |
| [slide-18-step6-msprof.md](slide-18-step6-msprof.md) | Slide 18 | 实施: msProf 分析 |
| [slide-19-step7-comparison.md](slide-19-step7-comparison.md) | Slide 19 | 性能对比与根因 |
| [slide-20-pitfalls.md](slide-20-pitfalls.md) | Slide 20 | 踩坑记录 |
| [slide-21-optimization.md](slide-21-optimization.md) | Slide 21 | 优化方向 |
| [slide-22-tool-value.md](slide-22-tool-value.md) | Slide 22 | 工具链价值总结 |
| [slide-23-advice.md](slide-23-advice.md) | Slide 23 | 给初学者的建议 |
| [slide-24-thankyou.md](slide-24-thankyou.md) | Slide 24 | 结束页 |

## 使用方式

### NotebookLM (推荐)
将 `all-slides-v2.md` 完整粘贴到 Google NotebookLM，生成 PPT 框架。

### PicDoc 单页生成
将单个 `slide-XX-*.md` 粘贴到 PicDoc，生成该页的图表/示意图。

### Gemini 润色
将单个 slide 提示词 + 上下文粘贴到 Gemini，生成演讲稿。
