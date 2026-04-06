# 全部 Slides V2 — NotebookLM 完整输入

> **用途**: 将此文件完整粘贴到 Google NotebookLM，自动生成 PPT 框架
> **结构**: 先介绍工具 → 再讲 SVD 原理 → 最后展示实施过程
> **页数**: 24

---

## PPT 基本信息

- **标题**: 我的第一个 Ascend 算子 — 从零实现 SVD 矩阵分解融合线性层
- **副标题**: 一个初学者的 CANN 工具链探险
- **标签**: CANN · Ascend 910B4 · SVD 矩阵分解 · 算子开发 · 初学者分享
- **页数**: 24
- **结构**: 开场(2) → 工具介绍(7) → SVD 原理(3) → 实施展示(9) → 总结(3)

---

# 第一部分: 开场

---

## Slide 1: 封面

请生成一张 PPT 封面页。背景采用深蓝色科技风格渐变，代表华为昇腾生态。

**标题**: 我的第一个 Ascend 算子
**副标题**: 从零实现 SVD 矩阵分解融合线性层 — 一个初学者的工具链探险
**底部标签**: CANN · Ascend 910B · SVD 矩阵分解 · 算子开发 · 初学者分享

色调：深蓝 (#003366) + 白色 + 科技蓝 (#00AAFF)，可加入简约的芯片/矩阵元素作为背景装饰。

---

## Slide 2: 我为什么要学算子开发？

请生成一张 PPT 页面，主题是"学习算子开发的动机"。

**标题**: 我为什么要学算子开发？

**内容要点**:
1. 在做 LLM 推理时，发现线性层的大矩阵乘法（如 4096×4096）占了很多延迟
2. SVD 矩阵分解可以把一个大矩阵 W 拆成两个小矩阵 B·A，计算量大幅降低
3. "能不能写一个融合算子，把两次小矩阵乘法融合在一个 Kernel 里？"
4. 搜到了 CANN 算子开发工具链 → "虽然看起来很难，但有工具支撑应该可以试试"

左侧放 LLM 推理流程示意图，高亮"线性层"为性能瓶颈。右侧用箭头递进：发现问题 → 想到方案 → 找到工具。底部注明结构："先认识工具 → 理解原理 → 动手实践"。

---

# 第二部分: CANN 工具链介绍

---

## Slide 3: CANN 工具链全景

请生成一张 PPT 页面，展示 CANN 算子开发工具链全景。

**标题**: CANN 工具链 — 我的武器库

**表格**:

| 工具 | 全称 | 功能定位 | 开发阶段 |
|------|------|---------|---------|
| msOpGen | Operator Generator | JSON → 完整工程骨架 | 项目搭建 |
| msOpST | System Test | 多 Shape/多 dtype 自动化测试 | 功能验证 |
| msSanitizer | Sanitizer | NPU 内存/竞争/初始化检测 | 安全验证 |
| msProf | Profiler | 性能采集、瓶颈分析 | 性能优化 |
| msDebug | Debugger | NPU 断点调试、变量查看 | 问题排查 |
| op_ut_run | Unit Test | 单元测试框架 | 回归测试 |
| msleaks | Leaks Detector | 内存泄漏检测 | 安全验证 |

"开发阶段"列用不同颜色标签区分：搭建(蓝)、验证(绿)、优化(橙)、排查(红)。底部有一条时间线展示各工具的典型使用顺序。

---

## Slide 4: 工具 ① msOpGen — 算子工程生成器

请生成一张 PPT 页面，介绍 msOpGen。左右分栏布局。

**标题**: 工具 ① msOpGen — 算子工程生成器

**左侧功能介绍**:
- 是什么：CANN Toolkit 提供的算子工程脚手架工具
- 能做什么：根据 JSON 算子定义自动生成完整工程目录
- 支持 PyTorch / TensorFlow / ONNX 框架适配
- 支持 AI Core / AI CPU / AI Vector Core 编程范式
- 生成 CMake 构建系统、安装脚本、测试框架

**右侧核心用法**:
```bash
msopgen gen \
    -i svd_fused_linear.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./SvdFusedLinear
```

**参数说明**: -i (JSON定义), -f (框架), -c (芯片), -lan (语言), -out (输出目录)

**底部亮点**: 手动搭建 30 分钟 → msOpGen 自动生成 **< 5 秒**

---

## Slide 5: 工具 ② msSanitizer — NPU 安全检测器

请生成一张 PPT 页面，介绍 msSanitizer。用三个平行卡片展示三种模式。

**标题**: 工具 ② msSanitizer — NPU 安全检测器

**功能**: NPU 专用的运行时安全检测工具，在算子运行中自动检测内存错误、数据竞争和未初始化变量。

**三种检测模式**:

| 模式 | 检测内容 | 命令 |
|------|---------|------|
| **memcheck** | 内存越界读写、非法地址访问、缓冲区溢出 | `mssanitizer -t memcheck -- <程序>` |
| **racecheck** | 多核/多线程数据竞争、共享资源冲突 | `mssanitizer -t racecheck -- <程序>` |
| **initcheck** | 使用未初始化的变量、未赋值就读取 | `mssanitizer -t initcheck -- <程序>` |

检测通过输出：`ERROR SUMMARY: 0 errors`。三种模式用红/黄/蓝三色卡片。底部："上线前的安全网 — 发现隐藏 Bug"。

---

## Slide 6: 工具 ③ msOpST — 系统测试框架

请生成一张 PPT 页面，介绍 msOpST。左右分栏。

**标题**: 工具 ③ msOpST — 系统测试框架

**左侧功能**:
- 支持多 Shape、多 dtype 组合测试
- 自动生成 CPU golden 数据作为精度基准
- 输出 max_abs_err、max_rel_err 精度报告
- 一条命令覆盖所有测试场景

**右侧用法**:
```bash
msopst run -c test_config.ini -d st_cases/ --soc_version Ascend910B4
```

配置文件示例 (.ini)：指定 input_shape、output_shape、input_dtype、atol、rtol。

输出：表格展示每个 Case 的 Shape、精度误差、PASS/FAIL。

---

## Slide 7: 工具 ④ msProf — 性能分析器

请生成一张 PPT 页面，介绍 msProf。上中下三段式布局。

**标题**: 工具 ④ msProf — 性能分析器

**功能**: 类似 CPU 的 perf/VTune，采集 Kernel 执行时间和硬件利用率。

**核心用法**:
```bash
msprof op --output=./prof_output --ai-core=on --application="python3 run_op.py"
```

**关键指标**:
| 指标 | 含义 | 健康值 |
|------|------|--------|
| Task Duration | Kernel 执行时间 | 越小越好 |
| aiv_scalar_ratio | 标量指令占比 | < 10% |
| cube_utilization | Cube 利用率 | > 70% (MatMul) |

**诊断口诀**: scalar > 80% → 换指令; cube = 0% → 没用 MatMul API; mte > 50% → 增大 tile。

---

## Slide 8: 工具 ⑤ msDebug — NPU 断点调试器

请生成一张 PPT 页面，介绍 msDebug。左右分栏。

**标题**: 工具 ⑤ msDebug — NPU 断点调试器

**左侧功能**:
- 基于 LLDB 架构的 NPU 调试器
- 支持 Ascend C Kernel 断点调试
- 查看 LocalTensor / GlobalTensor 内容
- 单步执行、变量监视、调用栈查看

**右侧用法** (终端风格):
```bash
msdebug -- python3 run_op.py
(msdebug) break svd_fused_linear
(msdebug) run
(msdebug) print xLocal
(msdebug) next
(msdebug) backtrace
```

常用命令表：break, run, next/step, print, frame variable, backtrace。注意需 `-g` 编译。

---

## Slide 9: 工具 ⑥⑦ op_ut_run & msleaks

请生成一张 PPT 页面，左右对称介绍两个工具。

**标题**: 工具 ⑥⑦ op_ut_run & msleaks

**左半 — op_ut_run**:
- 单元测试框架，Python 编写用例
- `op_ut_run --soc_version Ascend910B4 --collect_ut <目录>`
- 生成 HTML 测试报告
- 依赖 ADK Simulator 或真实 NPU

**右半 — msleaks**:
- 内存泄漏检测
- `msleaks -- python3 run_op.py`
- 输出：泄漏块数 / No memory leaks detected

底部总结："最终验收和安全保证"。

---

# 第三部分: SVD 原理与融合思路

---

## Slide 10: SVD 矩阵分解的数学原理

请生成一张 PPT 页面，讲解 SVD 数学原理。教学风格，适合初学者。

**标题**: SVD 矩阵分解 — 用小矩阵替代大矩阵

**公式**:
- 原始：y = W · x, W ∈ R^(d_out × d_in) → 1 次大 MatMul
- SVD：W ≈ B · A, A ∈ R^(r × d_in), B ∈ R^(d_out × r)
- 分解：y = B · (A · x) → 2 次小 MatMul
- 条件：r << min(d_in, d_out)

**计算量对比**:
| 方式 | FLOPs (d=4096, r=64) |
|------|----------------------|
| 原始 W·x | 16,777,216 |
| SVD B·(A·x) | 524,288 (**32× 减少**) |

底部示意图：大矩阵 W ≈ 两个窄矩阵 B × A。"32× 减少" 用高亮色。

---

## Slide 11: 为什么要做融合？

请生成一张 PPT 页面，上下对比展示非融合 vs 融合。

**标题**: 为什么要做融合？— 减少 GM 读写开销

**上方 (红色/问题)** — 非融合：
x → [Kernel1: A·x] → t 写GM → [Kernel2: B·t] 读GM → y
问题：多了 GM 写+读 + 两次 Kernel launch

**下方 (绿色/方案)** — 融合：
x → [SvdFusedLinear: t留UB → y] → y
优点：t 留在 UB，零次 GM 读写

对比表：GM 中间读写 (2次 vs 0次)、Kernel launch (2次 vs 1次)、中间显存 (需要 vs 不需要)。

---

## Slide 12: 融合算子的数据流设计

请生成一张 PPT 页面，展示 Ascend AI Core 数据通路。芯片架构图风格。

**标题**: 融合算子数据流 — Ascend C 架构视角

**架构图**：GM ←MTE2/MTE3→ UB → L0A/L0B → Cube(MatMul) → L0C → UB

**Kernel 逻辑**:
- CopyIn: GM → UB (加载 x, A, B)
- Compute: t = Mmad(A, x) → y = Mmad(B, t), t 留在 UB
- CopyOut: UB → GM (写回 y)

各层分颜色：GM 灰色、UB 蓝色、Cube 橙色。关键路径 t 留 UB 用虚线高亮。

---

# 第四部分: 实施过程展示

---

## Slide 13: Step 1 — 用 msOpGen 搭建工程

请生成一张 PPT 页面，展示 msOpGen 实操。

**标题**: Step 1 — 用 msOpGen 搭建工程骨架

**左上 — JSON 定义**:
```json
[{"op": "SvdFusedLinear", "input_desc": [
    {"name": "x", "type": ["float16"]},
    {"name": "mat_a", "type": ["float16"]},
    {"name": "mat_b", "type": ["float16"]}
], "output_desc": [{"name": "y", "type": ["float16"]}]}]
```

**右上 — 命令**:
```bash
msopgen gen -i svd_fused_linear.json -f pytorch -c ai_core-Ascend910B2 -out ./SvdFusedLinear
```

**下方 — 生成目录树**: CMakeLists.txt, build.sh, op_kernel/, op_host/, framework/, scripts/

**对比**: 手动 30 分钟 → msOpGen < 5 秒。

---

## Slide 14: Step 2 — 编写 Kernel 核心代码

请生成一张 PPT 页面，展示 Kernel 代码结构。左侧代码+右侧设计卡片。

**标题**: Step 2 — 编写 Kernel 核心代码 (Ascend C)

**代码结构**:
```cpp
class SvdFusedLinear {
    __aicore__ void Init(...);
    __aicore__ void Process();
    __aicore__ void CopyIn(idx);
    __aicore__ void Compute(idx);
    __aicore__ void CopyOut(idx);
};
```

**4 个设计要点**: TPipe 数据流管理、Tile 分块策略、中间结果留 UB、half→float 精度处理。

---

## Slide 15: Step 3 — 编译与精度验证

请生成一张 PPT 页面。

**标题**: Step 3 — 编译上板 + 精度验证

**编译**: `bash build.sh`

**结果**:
| Shape | max_rel_err | mean_rel_err | 结果 |
|-------|-------------|--------------|------|
| x[64,4] A[8,64] B[128,8] → y[128,4] | **3.22%** | 0.06% | ✅ PASS |

阈值：max_rel_err < 5%。绿色高亮 PASS。

---

## Slide 16: Step 4 — msSanitizer 安全检测

请生成一张 PPT 页面。命令用终端风格，结果表全绿。

**标题**: Step 4 — msSanitizer 安全检测

**命令**:
```bash
mssanitizer -t memcheck  -- ./svd_fused_bbit
mssanitizer -t racecheck -- ./svd_fused_bbit
mssanitizer -t initcheck -- ./svd_fused_bbit
```

**结果**:
| 模式 | 错误数 | 结果 |
|------|--------|------|
| memcheck | 0 errors | ✅ PASS |
| racecheck | 0 errors | ✅ PASS |
| initcheck | 0 errors | ✅ PASS |

注意：WARN 缺少 debug_line 不影响结果。

---

## Slide 17: Step 5 — msOpST 多 Shape 测试

请生成一张 PPT 页面。表格为核心，展示 8/8 全通过。

**标题**: Step 5 — msOpST 多 Shape 测试 (8/8 PASS)

| Case | Shape | 结果 |
|------|-------|------|
| Case01_Small | x[16,2] A[4,16] B[32,4] | ✅ |
| Case02_Square | x[32,4] A[8,32] B[32,8] | ✅ |
| Case03_Original | x[64,4] A[8,64] B[128,8] | ✅ |
| Case04_Wide | x[32,2] A[16,32] B[256,16] | ✅ |
| Case05_Batch4 | x[64,4] A[4,64] B[64,4] | ✅ |
| Case06_LargeBatch | x[32,16] A[8,32] B[64,8] | ✅ |
| Case07_HighRank | x[128,4] A[32,128] B[64,32] | ✅ |
| Case08_Tiny | x[16,4] A[4,16] B[16,4] | ✅ |

底部大字号："8/8 = 100% PASS"。

---

## Slide 18: Step 6 — msProf 性能分析

请生成一张 PPT 页面。指标表异常项红色高亮。

**标题**: Step 6 — msProf 性能分析

**命令**: `msprof op --output=./prof_svd --application=./svd_fused_bbit`

**结果** (x=[64,4] A=[8,64] B=[128,8]):
| 指标 | 值 | 健康值 | 状态 |
|------|-----|--------|------|
| Task Duration | 143.6 μs | 越小越好 | ⚠️ |
| aiv_scalar_ratio | 97.9% | < 10% | 🔴 |
| cube_utilization | 0.0% | > 70% | 🔴 |

**关键发现 (红色警告框)**: 标量计算占 97.9%，Cube 利用率 0%，根因：标量循环实现矩阵乘法。

---

## Slide 19: Step 7 — 性能对比与根因分析

请生成一张 PPT 页面。柱状图为视觉焦点。

**标题**: 性能决战 — 三方对比与根因分析

**对比表**:
| 方法 | 耗时 (μs) | 硬件单元 |
|------|--------:|---------|
| 原始 W·x (torch.mm) | 20.5 | NPU Cube |
| 非融合 SVD (2× torch.mm) | 10.0 | NPU Cube |
| 融合 SVD (自定义算子) | 143.6 | NPU Vector |

**柱状图**: 三根柱 20.5 / 10.0 / 143.6μs，标注"14× 慢"和"2× 快"。

**结论**: SVD 策略正确 ✅ (减少 81% FLOPs) → 融合 Kernel 实现需优化 (标量 vs Cube 37× 吞吐差)。

---

## Slide 20: 踩坑记录

请生成一张 PPT 页面，展示 8 个踩坑记录。紧凑卡片表。

**标题**: 踩坑记录 — 出错不可怕，记录下来帮你少走弯路

| 坑 | 现象 | 解决 |
|-----|------|------|
| P-1 | ccec 拒绝 half*half | float 累加 |
| P-2 | torch_npu 无 API | ctypes 直调 ACLNN |
| P-3 | cstdint not found | 设 CPLUS_INCLUDE_PATH |
| P-4 | msSanitizer 找不到 | 小写 mssanitizer |
| P-5 | inductor 编译风暴 | TORCHDYNAMO_DISABLE=1 |
| P-6 | 融合算子慢 14× | 需用 Cube MatMul API |
| P-7 | tileLength 无效 | 先用对硬件单元 |
| P-8 | JIT 编译 10min | 用 msProf 数据 |

底部教训 (黄框)："先保证用对硬件单元，再谈其他优化"。

---

## Slide 21: 优化方向

请生成一张 PPT 页面。三条路线 + 水平柱状图。

**标题**: 优化方向 — 从标量循环到 Cube 加速

| 方案 | 做法 | 预期 | 推荐 |
|------|------|------|------|
| A | AscendC Matmul API → Cube | ~10 μs | ✅ 推荐 |
| B | 向量 API 替代标量 | ~15 μs | 次选 |
| C | 非融合 torch.mm ×2 | 10.0 μs | 当前最优 |

水平柱状图对比：143.6 / ~15 / ~10 / 10.0 μs。

名言框："有挖掘机不用，用铁锹一铲一铲挖土"。

---

# 第五部分: 总结与展望

---

## Slide 22: 工具链帮了我什么

请生成一张 PPT 页面。价值对比表 + 底部时间线。

**标题**: 工具链帮了我什么

| 工具 | 帮了我 | 如果没有 |
|------|--------|---------|
| msOpGen | 5 秒搭建工程 | 手写 30+ 分钟 |
| msSanitizer | 发现隐藏问题 | 上线后随机错误 |
| msOpST | 8 case 自动测试 | 手写 2 小时 |
| msProf | 精确定位瓶颈 | 靠猜优化 |
| msDebug | 定位运行时问题 | printf 数小时 |

底部时间线：msOpGen → Kernel → build → msSanitizer → msOpST → msProf → 优化 → 验收。

---

## Slide 23: 给初学者的建议

请生成一张 PPT 页面。5 条建议用编号彩色卡片。温暖鼓励的教学风格。

**标题**: 给初学者的建议

1. **先从简单算子入手** — 先跑通 AddCustom
2. **工具链是你的朋友** — 不跳过任何检测
3. **记录每一个坑** — P-1 到 P-8 就是例子
4. **先保精度再追速度** — 精度没对，优化无意义
5. **用 msProf 数据说话** — 不凭感觉优化

---

## Slide 24: Thank You

请生成一张 PPT 结束页，与封面风格一致。

**标题**: Thank You
**副标题**: 我的第一个 Ascend 算子 — SVD 矩阵分解融合线性层
**标签**: CANN · Ascend 910B · SVD 矩阵分解 · 算子开发初学者分享
**底部**: 代码仓库链接 [预留] / 联系方式 [预留]
