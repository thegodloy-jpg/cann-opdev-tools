# Slide 7: msProf — 性能分析器

## 提示词

请生成一张 PPT 页面，详细介绍 CANN 工具 msProf，要求如下：

**标题**: 工具 ④ msProf — 性能分析器

**上方 — 功能介绍**:
- **是什么**: msProf 是 NPU 性能采集与分析工具，类似 CPU 上的 perf/VTune
- **能做什么**:
  - 采集 Kernel 执行时间、硬件各单元利用率
  - 分析 Cube / Vector / Scalar / MTE 各流水线占比
  - 生成 CSV/JSON 格式性能报告
  - 支持 Timeline 可视化导出
- **适用场景**: 算子功能正确后，定位性能瓶颈、指导优化方向

**中部 — 核心用法**:
```bash
# 基本用法
msprof op --output=<输出目录> --application=<程序>

# 详细分析（启用 AI Core 指标）
msprof op \
    --output=./prof_output \
    --ai-core=on \
    --ai-core-metrics=ArithmeticUtilization,Memory,PipeUtilization \
    --application="python3 run_op.py"
```

**底部 — 关键指标说明表**:

| 指标 | 含义 | 健康值 |
|------|------|--------|
| Task Duration | Kernel 执行时间 | 越小越好 |
| aiv_scalar_ratio | 标量指令占比 | < 10% |
| aiv_vec_ratio | 向量指令占比 | > 50% |
| cube_utilization | Cube 单元利用率 | > 70% (MatMul 算子) |
| mte2_ratio | GM → UB 数据搬移占比 | < 20% |
| mte3_ratio | UB → GM 数据搬移占比 | < 20% |

**诊断口诀** (底部高亮框):
- scalar > 80% → 换向量/Cube 指令
- cube = 0% → 没用 MatMul API
- mte > 50% → 增大 tile 减搬移次数

**视觉要求**:
- 上中下三段式布局
- 关键指标表用颜色编码：绿(健康)、红(异常)
- 底部口诀用醒目的彩色框
