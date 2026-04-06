# SVD 融合算子 PPT — 自动化生成提示词

> **用途**: 将 `ppt-outline.md` 中的 20 页 PPT 转换为可用于 PicDoc / NotebookLM / Gemini 自动生成的提示词

## 工作流

```
1. 选择要生成的 Slide 编号
2. 复制对应的 prompts/slide-XX.md 内容
3. 粘贴到 Gemini → 生成 PicDoc 输入 → 生成图表
4. 或直接粘贴到 NotebookLM 生成 PPT 框架
```

## 文件清单

| 文件 | 对应 Slide | 图表类型 |
|------|-----------|---------|
| slide-01-cover.md | Slide 1 封面 | 标题页 |
| slide-02-motivation.md | Slide 2 动机 | 流程图 |
| slide-03-svd-math.md | Slide 3 SVD 原理 | 公式图 + 数据流 |
| slide-04-tools.md | Slide 4 工具链 | 表格 |
| slide-05-msopgen.md | Slide 5 msOpGen | 代码截图 + 对比表 |
| slide-06-kernel.md | Slide 6 Kernel 实现 | 架构图 |
| slide-07-build.md | Slide 7 编译精度 | 结果表 |
| slide-08-pitfalls.md | Slide 8 踩坑① | 卡片式 |
| slide-09-sanitizer.md | Slide 9 msSanitizer | 检测结果表 |
| slide-10-msopst.md | Slide 10 msOpST | 多 case 表 |
| slide-11-msprof.md | Slide 11 msProf | 性能指标表 |
| slide-12-tuning.md | Slide 12 性能调优 | 对比表 + 方向 |
| slide-13-pitfalls2.md | Slide 13 踩坑② | 卡片式 |
| slide-14-ut.md | Slide 14 UT 验收 | 结果汇总表 |
| slide-15-comparison.md | Slide 15 三路对比 | 柱状图 |
| slide-16-e2e.md | Slide 16 端到端 | 表格 (待补) |
| slide-17-value.md | Slide 17 工具价值 | 对比表 |
| slide-18-advice.md | Slide 18 建议 | 列表 + 踩坑回顾 |
| slide-19-future.md | Slide 19 展望 | 列表 |
| slide-20-thanks.md | Slide 20 致谢 | 标题页 |
| all-slides.md | 全部 Slides | 完整 PPT 输入 |

## 使用示例

### 生成单页图表

```
1. 打开 slide-15-comparison.md
2. 复制 "给 Gemini 的提示词" 部分
3. 粘贴到 Gemini
4. Gemini 输出 PicDoc 可用的结构化描述
5. 粘贴到 PicDoc 生成柱状图
```

### 生成整个 PPT 框架

```
1. 打开 all-slides.md
2. 复制全部内容
3. 粘贴到 Google NotebookLM
4. NotebookLM 自动生成 PPT 框架
5. 导出并微调
```
