# SVD 矩阵分解融合算子项目 — 需求与诉求文档

> **项目定位**: 以初学者视角，通过实现 SVD 矩阵分解融合算子（将大矩阵乘法拆为两次小矩阵乘法），完整展示 CANN 算子开发工具链的学习和应用过程
> **输出形式**: PPT 分享 + 实操文档 + 性能对比报告
> **创建日期**: 2026-04-06

---

## 一、核心诉求

### 1.1 三个诉求层次

```
诉求 ①: 初学者学习分享
         ↓ 载体
诉求 ②: SVD 矩阵分解融合算子实现 → 工具链全流程展示（真实数据）
         ↓ 证明价值
诉求 ③: 算子替换后的推理性能对比 → 证明算子开发的实际意义
```

### 1.2 诉求分解

| 编号 | 诉求 | 详细描述 | 交付物 |
|------|------|---------|--------|
| R-1 | **初学者视角叙事** | 以"我"的第一人称，讲述从零学习算子开发的完整过程，包括踩坑、困惑、解决 | PPT 叙事线 |
| R-2 | **工具讲解嵌入实操** | 每个工具不单独讲参数手册，而是在实操中自然展示：遇到问题→使用工具→得到结果 | PPT 各阶段 |
| R-3 | **真实数据构建表格/图片** | 所有性能数据、测试结果、工具输出必须来自真实实操，不允许估算或虚构 | 数据表格、截图 |
| R-4 | **SVD 矩阵分解算子** | 将大矩阵 W 通过 SVD 分解为 B·A，用 `y = B·(A·x)` 替代 `y = W·x`，并融合为 1 个 Kernel | 算子代码 |
| R-5 | **算子替换性能对比** | 将自定义算子替换到推理流程中，对比替换前后的延迟、吞吐、显存等指标 | 对比报告 |

---

## 二、SVD 矩阵分解算子技术设计

### 2.1 为什么选 SVD 矩阵分解？

| 维度 | SVD 矩阵分解作为实战项目的适合度 |
|------|-------------------------------|
| **业务相关性** | 大模型推理时线性层权重矩阵很大，通过 SVD 将 W 分解为 B·A（低秩近似），用两次小矩阵乘替代一次大矩阵乘，是实际的推理加速和模型压缩手段 |
| **复杂度适中** | 比 AddCustom（加法）复杂，比 FlashAttention（融合注意力）简单，适合初学者进阶 |
| **涉及 Cube 计算** | 核心是矩阵乘法，能展示 NPU 的 Cube Unit，比纯 Vector 的 AddCustom 更有代表性 |
| **融合优化空间** | 非融合版本需要 2 次独立 MatMul（中间结果写回 GM），融合版本在 1 个 Kernel 中完成两次 MatMul（中间结果保留在 UB），减少 GM 读写 |
| **真实痛点** | 当 rank r 远小于 d_in/d_out 时，分解后计算量从 O(d_out·d_in) 降到 O(r·(d_in+d_out))，显著加速 |
| **数据真实性** | 矩阵乘法的性能数据（Cube 利用率、带宽）在 NPU 上容易获得真实可复现的结果 |

### 2.2 算子数学定义

#### 原始计算 vs SVD 分解计算

```
原始线性层:     y = W · x        W ∈ R^{d_out × d_in}  → 1 次大 MatMul
SVD 分解:       W ≈ B · A        A ∈ R^{r × d_in}, B ∈ R^{d_out × r}, r << min(d_in, d_out)
分解后计算:     y = B · (A · x)                         → 2 次小 MatMul
```

**核心思路**: 一次大矩阵乘法换成两次小矩阵乘法。

#### 计算量对比

**浮点运算量 (FLOPs)**:
- 原始 $y = W \cdot x$: FLOPs = $2 \times d_{out} \times d_{in} \times batch$
- SVD $y = B \cdot (A \cdot x)$: FLOPs = $2 \times r \times (d_{in} + d_{out}) \times batch$

**理论加速比公式**:

$$\text{加速比} = \frac{d_{out} \times d_{in}}{r \times (d_{in} + d_{out})}$$

当 $d_{in} = d_{out} = d$ 时:

$$\text{加速比} = \frac{d}{2r}$$

**盈亏平衡点**: $r < \frac{d_{out} \times d_{in}}{d_{in} + d_{out}}$，即 $d_{in}=d_{out}=d$ 时 $r < d/2$。
超过此 rank，SVD 计算量反而更大。

**具体数值** ($d=4096$):

| rank $r$ | 原始 FLOPs | SVD FLOPs | 理论加速比 | 参数量占比 |
|---------|-----------|----------|----------|----------|
| 16 | 16,777,216 | 131,072 | **128x** | 0.78% |
| 32 | 16,777,216 | 262,144 | **64x** | 1.56% |
| 64 | 16,777,216 | 524,288 | **32x** | 3.13% |
| 128 | 16,777,216 | 1,048,576 | **16x** | 6.25% |
| 256 | 16,777,216 | 2,097,152 | **8x** | 12.5% |
| 512 | 16,777,216 | 4,194,304 | **4x** | 25% |
| 1024 | 16,777,216 | 8,388,608 | **2x** | 50% |
| 2048 | 16,777,216 | 16,777,216 | **1x** ⚠️ | 100% |

#### 实测 ≠ 理论的关键因素

| 因素 | 影响方向 | 说明 |
|------|---------|------|
| Kernel 启动开销 | 非融合版劣势 | 2 次 Kernel 启动 > 1 次，rank 小时占比大 |
| GM 中间读写 | 非融合版劣势 | 中间结果 t 要写 GM 再读回，融合版不需要 |
| Cube 利用率 | SVD 可能劣势 | rank 太小时矩阵乘 tile 撑不满 Cube |
| 内存带宽瓶颈 | SVD 可能劣势 | rank 小时变 memory-bound，理论加速打折 |
| 精度损失 | SVD 固有代价 | 截断奇异值带来近似误差，需评估可接受 rank 范围 |

#### 非融合实现（2 个独立 Kernel）

```
Kernel 1: t = A · x          ← MatMul (r × d_in) × (d_in × batch)   → Cube
                              ← t 写回 GM（中间结果落地）
Kernel 2: y = B · t          ← MatMul (d_out × r) × (r × batch)     → Cube
                              ← 从 GM 重新读取 t
         ↑
     2 次 Kernel 启动开销 + 中间结果 t 的 GM 写+读（2r×batch 字节）
```

#### 融合实现（1 个 Kernel）

```
SvdFusedLinear(x, A, B):
    // Step 1: 低秩投影
    t = A · x                        ← Cube，t 保留在 UB/L0C 中
    // Step 2: 低秩恢复
    y = B · t                        ← Cube，直接从 UB/L0C 读取 t
    return y
         ↑
     1 次 Kernel 启动 + 中间结果 t 不落 GM（0 次中间 GM 读写）
```

**关键优化点**: 将 2 次 MatMul 融合为 1 个 Kernel，中间结果 `t = A·x` 保留在片上缓存（UB/L0），不写回 GM。

### 2.3 算子规格

```yaml
算子名称:   SvdFusedLinear
功能:       y = B · (A · x)  — SVD 分解后的两次矩阵乘融合
输入:
  x:      [d_in, batch]        — 输入特征 (fp16)
  mat_a:  [rank, d_in]         — SVD 分解的 A 矩阵 (fp16)
  mat_b:  [d_out, rank]        — SVD 分解的 B 矩阵 (fp16)
输出:
  y:      [d_out, batch]       — 输出 (fp16)
典型配置:
  batch=1, d_in=4096, d_out=4096, rank=64 (对标 LLaMA-7B 线性层 SVD 压缩)
目标硬件:   Ascend 910B2C
并行策略:   按 d_out 维度分 Block
Tiling:     沿 d_in 维度分块加载 A，沿 d_out 维度分块加载 B
```

### 2.4 算子 JSON 定义（msOpGen 输入）

```json
[{
    "op": "SvdFusedLinear",
    "language": "cpp",
    "input_desc": [
        {"name": "x",     "param_type": "required", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_a", "param_type": "required", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_b", "param_type": "required", "format": ["ND"], "type": ["float16"]}
    ],
    "output_desc": [
        {"name": "y", "param_type": "required", "format": ["ND"], "type": ["float16"]}
    ]
}]
```

---

## 三、PPT 新叙事结构设计

### 3.1 叙事弧线

```
开场: "我为什么要学算子开发？"
  ↓
背景: "LLM 推理中线性层的大矩阵乘法瓶颈在哪？"
  ↓
工具全景: "CANN 提供了哪些武器？"（快速总览，不详细展开）
  ↓
实战主线 ─── 7 个阶段，每个阶段：
  │  ① 我遇到的问题/目标
  │  ② 我使用了哪个工具
  │  ③ 我看到了什么结果（真实数据/截图）
  │  ④ 我学到了什么
  ↓
对比证明: "融合算子 vs 非融合实现"的量化对比
  ↓
结尾: "学习总结 + 工具价值复盘"
```

### 3.2 PPT Slide 规划（20 页）

#### 模块一：开场与背景（4 页）

| Slide | 标题 | 内容要点 | 数据要求 |
|-------|------|---------|---------|
| 1 | 封面 | "我的第一个 Ascend 算子 — SVD 矩阵分解融合线性层" | 无 |
| 2 | 我为什么要学算子开发？ | 个人动机 + LLM 推理中大矩阵乘法的开销 + "能不能拆成两个小矩阵乘法来加速？" | 一张动机图 |
| 3 | SVD 矩阵分解的思路 | 数学原理简图：W≈B·A → y=B·(A·x) + 计算量对比 + 非融合 vs 融合的 GM 读写开销图 | 公式图、数据流图 |
| 4 | CANN 工具链武器库（快速总览） | 7 大工具的一句话功能 + "接下来我会在实战中逐一使用它们" | 工具图标表，不展开细节 |

#### 模块二：实战主线（12 页）

| Slide | 标题 | 阶段 | 工具 | 核心数据/表格需求 |
|-------|------|------|------|-----------------|
| 5 | 第一步：5 秒搭骨架 | 工程创建 | msOpGen | ① 命令截图 ② 生成的工程树 ③ 手动 vs 自动对比表 |
| 6 | 第二步：写我的第一个 Kernel | 代码开发 | (手写) | ① 核心代码片段 ② Ascend C 数据流图（GM→UB→Cube→UB→GM）③ 并行策略图 |
| 7 | 第三步：编译上板！ | 编译+精度验证 | 编译链 | ① 编译命令+输出截图 ② 精度对比表（vs PyTorch fp32 golden） ③ 踩坑记录（如 cstdint 报错） |
| 8 | 我的踩坑记录 ① | 编译/运行问题 | (排错) | ① 错误日志截图 ② 根因分析 ③ 修复命令 ④ "如果你也遇到了…" |
| 9 | 第四步：有 Bug 吗？ | 异常检测 | msSanitizer | ① 三种模式运行截图 ② 检出结果表 ③ 如果检出问题：根因+修复+前后对比 |
| 10 | 第五步：系统化测试 | ST 测试 | msOpST | ① 测试配置 ② 多 Shape 测试结果表 ③ 全部 PASS 的截图 |
| 11 | 第六步：它够快吗？ | 性能采集 | msProf | ① Profiling 命令 ② 关键 CSV 数据表（耗时/Cube%/Vec%/MTE Wait%）③ "MTE3 Wait 偏高 → 需要优化" |
| 12 | 性能优化实战 | Tiling 调优 | msProf | ① 优化前后对比表 ② 柱状图或折线图 ③ Roofline 位移图 |
| 13 | 我的踩坑记录 ② | 调优/调试问题 | msDebug | ① 调试截图 ② 变量打印 ③ 问题定位过程 |
| 14 | 第七步：UT 与最终验收 | UT 测试 | op_ut_run | ① UT 配置 ② 测试结果 ③ 验收 checklist |
| 15 | 融合 vs 非融合 vs 原始大矩阵：性能三方对决 | 性能对比 | msProf | ① 三方延迟/吞吐/显存对比表 ② 不同 rank 下的性能曲线 ③ 不同 d_in 下的性能曲线 ④ rank 越小加速比越大的拐点分析 |
| 16 | 替换到推理流程中 | 端到端对比 | (推理框架) | ① 替换前后的推理延迟对比 ② per-token latency ③ 首 token 延迟 ④ 吞吐对比 |

#### 模块三：总结（4 页）

| Slide | 标题 | 内容要点 |
|-------|------|---------|
| 17 | 工具链让我学到了什么 | 每个工具在哪个环节帮了我 + "如果没有这些工具" 的反事实叙事 |
| 18 | 我的经验与建议 | 给其他初学者的 5 条建议 + 踩坑清单 |
| 19 | SVD 算子的更多可能 | 动态秩选择、分层差异化压缩、量化+SVD 双重压缩等进阶方向 |
| 20 | Thank You + 参考资源 | 参考文档链接 + 联系方式 |

---

## 四、真实数据采集计划

### 4.1 需要采集的数据清单

| 数据编号 | 数据来源 | 数据内容 | 用于 Slide |
|---------|---------|---------|-----------|
| D-1 | msOpGen | 工程生成截图 + 目录树输出 | 5 |
| D-2 | Ascend C | Kernel 核心代码段 | 6 |
| D-3 | 编译 | build.sh 输出 + 错误截图（如有） | 7, 8 |
| D-4 | 运行 | 精度验证日志 (error ratio) | 7 |
| D-5 | msSanitizer | memcheck/racecheck/initcheck 三种模式输出日志 | 9 |
| D-6 | msOpST | 多 Shape 测试结果表（至少 8 个 case） | 10 |
| D-7 | msProf | OpBasicInfo.csv（耗时、Cycles） | 11, 12, 15 |
| D-8 | msProf | PipeUtilization.csv（Cube%/Vec%/MTE Wait%） | 11, 12, 15 |
| D-9 | msProf | ArithmeticUtilization.csv（算力利用率） | 12, 15 |
| D-10 | msProf | Memory.csv（GM 带宽） | 11, 15 |
| D-11 | msDebug | 调试过程截图（设断点、打印变量） | 13 |
| D-12 | op_ut_run | UT 测试结果 | 14 |
| D-13 | 对比实验 | 融合 kernel vs 非融合（3 步分离）的 msProf 数据 | 15 |
| D-14 | 推理框架 | 替换前后的端到端推理性能（latency/throughput） | 16 |

### 4.2 性能对比维度设计

#### 对比一：三方性能对比

> 在 NPU 上分别实现：(a) 原始大矩阵 W·x，(b) 非融合 SVD（2 个独立 MatMul），(c) 融合 SVD（1 个 Kernel），用 msProf 采集对比。

| 维度 | 原始 W·x (基准) | 非融合 SVD（2 步） | 融合 SVD（1 Kernel） |
|------|----------------|-----------------|--------------------|
| **总延迟** | baseline | 2 次 Kernel 启动 | 1 次 Kernel 启动 |
| **计算量** | O(d_out·d_in) | O(r·(d_in+d_out)) | 同左 |
| **GM 中间读写** | 0 | 1 次 t 写+读 (2r·batch 字节) | 0 |
| **Cube 利用率** | 测量 | 分 2 次启动 | 连续执行 |
| **Kernel 调用次数** | 1 次 | 2 次 | 1 次 |

#### 对比二：不同 Rank 下的性能

| rank | 非融合延迟 | 融合延迟 | 加速比 | 说明 |
|------|-----------|---------|--------|------|
| 4 | 测量 | 测量 | 测量 | r 很小，SVD 开销占比小 |
| 8 | 测量 | 测量 | 测量 | |
| 16 | 测量 | 测量 | 测量 | 典型配置 |
| 32 | 测量 | 测量 | 测量 | |
| 64 | 测量 | 测量 | 测量 | r 较大，接近全参微调 |

#### 对比三：端到端推理替换对比

| 指标 | 原始推理（大矩阵） | SVD 非融合替换 | SVD 融合算子替换 | 说明 |
|------|------------------|-------------|---------------|------|
| 首 token 延迟 | baseline | 测量 | 测量 | 压缩后能否保持速度 |
| per-token 延迟 | baseline | 测量 | 测量 | decode 阶段 |
| 总吞吐量 | baseline | 测量 | 测量 | tokens/s |
| 峰值显存 | baseline | 测量 | 测量 | 权重参数量减少 |
| 模型精度 | baseline | 测量 | 测量 | SVD 近似带来的精度损失 |

---

## 五、项目执行计划

### 5.1 阶段划分

```
Phase 1: 算子设计与实现
├── 1.1 编写 svd_fused_linear.json（算子原型）
├── 1.2 msOpGen 生成工程
├── 1.3 实现原始大矩阵 Kernel（W·x，用于基准对比）
├── 1.4 实现 Ascend C Kernel（融合版：y=B·(A·x) 1 个 Kernel）
├── 1.5 实现 Ascend C Kernel（非融合版：2 个独立 MatMul）
└── 1.6 编译 + 精度验证（vs PyTorch golden）

Phase 2: 工具链全流程验证
├── 2.1 msSanitizer 三种模式检测
├── 2.2 msOpST 多 Shape/Rank 测试
├── 2.3 msProf 性能采集（融合版 + 非融合版）
├── 2.4 msDebug 调试（记录过程）
└── 2.5 op_ut_run UT 测试

Phase 3: 性能对比与分析
├── 3.1 三方对比：原始大矩阵 vs 非融合 SVD vs 融合 SVD
├── 3.2 不同 Rank 下的加速比曲线（拐点分析）
├── 3.3 不同矩阵规模 (d_in, d_out) 下的对比
├── 3.4 端到端推理替换对比
└── 3.5 Roofline 分析

Phase 4: PPT 制作
├── 4.1 整理真实数据 → 表格/图表
├── 4.2 整理截图（命令行、工具输出、调试过程）
├── 4.3 撰写 PPT 内容文稿
├── 4.4 生成 PPT 文件
└── 4.5 评审与修订
```

### 5.2 交付物清单

| 交付物 | 文件位置 | 状态 |
|--------|---------|------|
| 现有 PPT 审视报告 | `docs/current-ppt-review.md` | ✅ 已完成 |
| 项目需求文档 | `docs/project-requirements.md` | ✅ 本文档 |
| 算子原型 JSON | `ops/svd_fused_linear.json` | 📋 待实现 |
| 原始大矩阵 Kernel | `ops/original_linear.cpp` | 📋 待实现 |
| 融合 Kernel 代码 | `ops/svd_fused_linear.cpp` | 📋 待实现 |
| 非融合对比代码 | `ops/svd_unfused_linear.cpp` | 📋 待实现 |
| 验证脚本集 | `scripts/01-create.sh` ~ `scripts/07-ut.sh` | 📋 待实现 |
| 三方性能对比脚本 | `benchmarks/bench_three_way.sh` | 📋 待实现 |
| 性能数据采集表 | `reports/perf-data.md` | 📋 待采集 |
| 踩坑记录 | `reports/troubleshooting.md` | 📋 待记录 |
| PPT 大纲 | `ppt/ppt-outline.md` | 📋 待撰写 |
| PPT 内容稿 | `ppt/ppt-content.md` | 📋 待撰写 |
| PPT 文件 | `ppt/svd-operator-sharing.pptx` | 📋 待生成 |

---

## 六、关键差异化设计

### 6.1 与现有 PPT 的核心差异

| 维度 | 旧 PPT | 新 PPT |
|------|--------|--------|
| 叙事视角 | 第三方验证 | **第一人称学习之旅** |
| 项目主题 | FlashAttention | **SVD 矩阵分解融合线性层** |
| 数据来源 | 部分估算 | **100% 真实实操** |
| 工具讲解 | 参数手册式展开 | **融入实操上下文** |
| 踩坑记录 | 轻描淡写 | **独立章节，真实记录** |
| 性能对比 | 算子内部优化 | **三方对比（原始/非融合/融合）+ 端到端替换** |
| 受众定位 | 工具评审者 | **同行初学者** |

### 6.2 SVD 矩阵分解 vs FlashAttention 的难度对比

| 维度 | SVD 矩阵分解融合 | FlashAttention |
|------|----------------|----------------|
| 核心计算 | 2 次 MatMul (Cube) | MatMul + Softmax + Mask (Cube + Vector) |
| 编程复杂度 | ★★★☆☆ | ★★★★★ |
| Tiling 设计 | 沿 d_in 分块 (1D) | 沿 Seq×Seq 分块 (2D) + online softmax |
| 并行策略 | 按 d_out 分 Block | 按 Head 分 Block |
| 融合难度 | 中等（2 次 MatMul 串联融合） | 高（MatMul+Softmax+Mask 融合） |
| 初学者友好度 | ★★★★☆ | ★★☆☆☆ |
| 真实应用场景 | LLM 推理压缩加速 | LLM 注意力计算加速 |

---

## 七、附录

### 7.1 目录结构说明

```
svd-operator-project/
├── docs/                           ← 文档层
│   ├── current-ppt-review.md       ← 现有 PPT 审视报告
│   └── project-requirements.md     ← 本文档（需求与诉求）
├── ops/                            ← 算子代码层
│   ├── svd_fused_linear.json       ← 算子原型定义
│   ├── original_linear.cpp         ← 原始大矩阵 Kernel（基准对比）
│   ├── svd_fused_linear.cpp        ← 融合 Kernel：y=B·(A·x) 一个 Kernel
│   └── svd_unfused_linear.cpp      ← 非融合对比：2 个独立 MatMul
├── scripts/                        ← 自动化脚本层
│   ├── 01-msopgen-create.sh        ← Phase 1: 工程创建
│   ├── 02-build-run.sh             ← Phase 1: 编译运行
│   ├── 03-mssanitizer.sh           ← Phase 2: 异常检测
│   ├── 04-msopst-test.sh           ← Phase 2: ST 测试
│   ├── 05-msprof-perf.sh           ← Phase 2: 性能采集
│   ├── 06-msdebug.sh               ← Phase 2: 调试
│   └── 07-op-ut-run.sh             ← Phase 2: UT 测试
├── benchmarks/                     ← 性能对比层
│   ├── bench_three_way.sh          ← 三方对比：原始 vs 非融合 SVD vs 融合 SVD
│   ├── bench_various_rank.sh       ← 不同 Rank 性能曲线
│   └── bench_e2e_inference.sh      ← 端到端推理对比
├── reports/                        ← 报告层
│   ├── perf-data.md                ← 性能数据汇总
│   ├── troubleshooting.md          ← 踩坑记录
│   └── final-report.md             ← 最终报告
└── ppt/                            ← PPT 输出层
    ├── ppt-outline.md              ← PPT 大纲
    ├── ppt-content.md              ← PPT 内容文稿
    └── generate_ppt.py             ← PPT 生成脚本
```

### 7.2 参考资源

- CANN 算子开发指南: https://www.hiascend.com/document/detail/zh/CANNCommunityEdition/900beta1/devaids/optool/atlasopdev_16_0002.html
- SVD 低秩近似: 经典线性代数方法，用于矩阵压缩和推理加速
- SVD 低秩近似参考: Hu et al., "LoRA: Low-Rank Adaptation of Large Language Models", ICLR 2022（本项目借鉴其低秩分解思路，但用于模型压缩而非微调）
- 现有项目参考: `cann-opdev-tools/` (AddCustom 端到端流程)
- Ascend C 编程指南: CANN Toolkit 随附文档
