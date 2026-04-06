# SVD 矩阵分解融合算子 — PPT 大纲 V2

> **结构调整**: 先介绍工具 → 再介绍 SVD 原理 → 最后展示具体实施过程

---

## 整体结构 (24 Slides)

```
第一部分: 开场 (Slide 1-2)
第二部分: CANN 工具链介绍 (Slide 3-9)  ← 先讲工具
第三部分: SVD 原理与融合思路 (Slide 10-12) ← 再讲原理
第四部分: 实施过程展示 (Slide 13-21)    ← 最后实操
第五部分: 总结与展望 (Slide 22-24)
```

---

## Slide 1: 封面

**标题**: 我的第一个 Ascend 算子
**副标题**: 从零实现 SVD 矩阵分解融合线性层 — 一个初学者的工具链探险
**标签**: CANN · Ascend 910B · SVD 矩阵分解 · 算子开发 · 初学者分享

---

## Slide 2: 我为什么要学算子开发？

**内容**:
- 在做 LLM 推理时，发现线性层的大矩阵乘法（如 4096×4096）占了很多延迟
- SVD 矩阵分解可以把一个大矩阵 W 拆成两个小矩阵 B·A
- "能不能写一个融合算子？"→ 搜到了 CANN 算子开发工具链
- 分享结构："先认识工具 → 理解原理 → 动手实践"

---

# 第二部分: CANN 工具链介绍

---

## Slide 3: CANN 工具链全景

**内容**: 7 个核心工具总览表

| 工具 | 全称 | 功能定位 | 开发阶段 |
|------|------|---------|---------|
| msOpGen | Operator Generator | JSON → 完整工程骨架 | 项目搭建 |
| msOpST | System Test | 多 Shape/多 dtype 自动化测试 | 功能验证 |
| msSanitizer | Sanitizer | NPU 内存/竞争/初始化检测 | 安全验证 |
| msProf | Profiler | 性能采集、瓶颈分析 | 性能优化 |
| msDebug | Debugger | NPU 断点调试、变量查看 | 问题排查 |
| op_ut_run | Unit Test | 单元测试框架 | 回归测试 |
| msleaks | Leaks Detector | 内存泄漏检测 | 安全验证 |

---

## Slide 4: 工具 ① msOpGen — 算子工程生成器

**功能**: 根据 JSON 算子定义自动生成完整工程目录

**核心命令**:
```bash
msopgen gen -i <算子定义.json> -f <框架> -c <芯片> -lan cpp -out <输出目录>
```

**关键参数**:
| 参数 | 说明 | 可选值 |
|------|------|--------|
| `-i` | 输入 JSON 文件 | 算子定义文件路径 |
| `-f` | 目标框架 | pytorch, tensorflow, onnx |
| `-c` | 目标芯片 | ai_core-Ascend910B2 等 |
| `-out` | 输出目录 | 工程输出路径 |

**价值**: 手动 30 分钟 → 自动 5 秒

---

## Slide 5: 工具 ② msSanitizer — NPU 安全检测器

**功能**: NPU 专用的运行时检测工具

**三种检测模式**:
| 模式 | 功能 | 命令 |
|------|------|------|
| memcheck | 内存越界、非法访问 | `mssanitizer -t memcheck -- <程序>` |
| racecheck | 数据竞争条件 | `mssanitizer -t racecheck -- <程序>` |
| initcheck | 未初始化变量使用 | `mssanitizer -t initcheck -- <程序>` |

**输出关键行**: `ERROR SUMMARY: 0 errors` → 全部通过

**价值**: 上线前的安全网，发现隐藏 Bug

---

## Slide 6: 工具 ③ msOpST — 系统测试框架

**功能**: 算子的系统级功能测试

**核心命令**:
```bash
msopst run -c <配置文件> -d <测试用例目录> --soc_version <芯片>
```

**配置示例**:
```ini
[case01]
input_shape = [(16, 2), (4, 16), (32, 4)]
output_shape = [(32, 2)]
input_dtype = [float16, float16, float16]
atol = 0.001
rtol = 0.05
```

**输出**: 精度报告 (max_abs_err, max_rel_err, PASS/FAIL)

**价值**: 一条命令覆盖多种 Shape、dtype 组合

---

## Slide 7: 工具 ④ msProf — 性能分析器

**功能**: NPU 性能采集与瓶颈分析

**核心命令**:
```bash
msprof op --output=<输出目录> --ai-core=on --application=<程序>
```

**关键指标**:
| 字段 | 含义 | 健康值 |
|------|------|--------|
| Task Duration | Kernel 执行时间 | 越小越好 |
| aiv_scalar_ratio | 标量指令占比 | <10% |
| cube_utilization | Cube 利用率 | >70% (MatMul) |

**价值**: 用数据定位瓶颈，不靠猜

---

## Slide 8: 工具 ⑤ msDebug — NPU 断点调试器

**功能**: 基于 LLDB 的 NPU 调试器

**核心命令**:
```bash
msdebug -- <程序>
```

**常用调试指令**:
| 命令 | 说明 |
|------|------|
| `break <函数名>` | 设置断点 |
| `run` | 运行程序 |
| `next` / `step` | 单步执行 |
| `print <变量>` | 打印变量值 |
| `backtrace` | 查看调用栈 |

**价值**: 精确定位运行时问题，替代 printf 大法

---

## Slide 9: 工具 ⑥⑦ op_ut_run & msleaks

**op_ut_run — 单元测试框架**:
```bash
op_ut_run --soc_version <芯片> --collect_ut <用例目录>
```
- 支持 Python 用例编写
- 自动化精度/性能测试
- 生成 HTML 测试报告

**msleaks — 内存泄漏检测**:
```bash
msleaks -- <程序>
```
- 监控 NPU 显存分配/释放
- 报告未释放的内存块

**价值**: 最终验收和安全保证

---

# 第三部分: SVD 原理与融合思路

---

## Slide 10: SVD 矩阵分解的数学原理

**原始**:
```
y = W · x        W ∈ R^(d_out × d_in)     → 1 次大 MatMul
```

**SVD 分解**:
```
W ≈ B · A        A ∈ R^(r × d_in), B ∈ R^(d_out × r)
y = B · (A · x)                            → 2 次小 MatMul
```

**计算量对比**:
| 方式 | FLOPs | 例子 (d=4096, r=64) |
|------|-------|------------------------|
| 原始 W·x | d_out × d_in | 16,777,216 |
| SVD B·(A·x) | r×(d_in+d_out) | 524,288 (**32× 减少**) |

**核心**: 当 r << d_in, d_out 时，计算量大幅降低！

---

## Slide 11: 为什么要做融合？

**非融合 (2 个独立 Kernel)**:
```
x ─→ [Kernel1: A·x] ─→ t (写GM) ─→ [Kernel2: B·t] (读GM) ─→ y
                          ↑ 多了一次 GM 写+读
```

**融合 (1 个 Kernel)**:
```
x ─→ [SvdFusedLinear: t=A·x(留UB) → y=B·t] ─→ y
       ↑ 零次中间 GM 读写
```

**融合收益**:
- 减少 Kernel launch 开销
- 省去中间 tensor 的 GM 读写
- 节省显存占用

---

## Slide 12: 融合算子的数据流设计

**Ascend C 数据流**:
```
GM ──MTE2──→ UB ──→ L0A/L0B ──→ Cube (MatMul) ──→ L0C ──→ UB ──MTE3──→ GM
```

**融合 Kernel 逻辑**:
```
Init()  → 初始化 TPipe、队列、Buffer
Process() → 逐 tile 循环:
  CopyIn: GM → UB (加载 x, A, B 的当前块)
  Compute:
    t = Mmad(A_tile, x_tile)      ← 投影到低秩空间
    y_tile = Mmad(B_tile, t)      ← 从低秩空间恢复
    // t 保留在 UB，不写回 GM！
  CopyOut: UB → GM (写回 y_tile)
```

---

# 第四部分: 实施过程展示

---

## Slide 13: Step 1 — 用 msOpGen 搭建工程

**JSON 定义**:
```json
[{
    "op": "SvdFusedLinear",
    "input_desc": [
        {"name": "x",     "type": ["float16"]},
        {"name": "mat_a", "type": ["float16"]},
        {"name": "mat_b", "type": ["float16"]}
    ],
    "output_desc": [{"name": "y", "type": ["float16"]}]
}]
```

**执行命令**:
```bash
msopgen gen -i svd_fused_linear.json -f pytorch -c ai_core-Ascend910B2 -out ./SvdFusedLinear
```

**结果**: < 5 秒生成完整工程目录

---

## Slide 14: Step 2 — 编写 Kernel 核心代码

**代码结构** (Ascend C):
```cpp
class SvdFusedLinear {
public:
    __aicore__ void Init(GM_ADDR x, GM_ADDR a, GM_ADDR b, GM_ADDR y);
    __aicore__ void Process();
private:
    __aicore__ void CopyIn(int32_t tile_idx);
    __aicore__ void Compute(int32_t tile_idx);
    __aicore__ void CopyOut(int32_t tile_idx);
};
```

**关键点**:
- 使用 TPipe 管理数据流
- tile 分块处理大矩阵
- 中间结果留在 UB 不写回 GM

---

## Slide 15: Step 3 — 编译与精度验证

**编译**:
```bash
bash build.sh
```

**精度验证结果**:

| Shape | max_rel_err | mean_rel_err | 结果 |
|-------|-------------|--------------|------|
| x[64,4] A[8,64] B[128,8] → y[128,4] | **3.22%** | 0.06% | ✅ PASS |

> 阈值: max_rel_err < 5% 为 PASS

---

## Slide 16: Step 4 — msSanitizer 安全检测

**执行三种检测**:
```bash
mssanitizer -t memcheck  -- ./svd_fused_bbit
mssanitizer -t racecheck -- ./svd_fused_bbit
mssanitizer -t initcheck -- ./svd_fused_bbit
```

**结果**:

| 检测模式 | 检出数 | 结果 |
|---------|--------|------|
| memcheck | **0 errors** | ✅ PASS |
| racecheck | **0 errors** | ✅ PASS |
| initcheck | **0 errors** | ✅ PASS |

---

## Slide 17: Step 5 — msOpST 多 Shape 测试

**测试结果** (8/8 全部通过):

| Case | Shape | 结果 |
|------|-------|------|
| Case01 | x[16,2] A[4,16] B[32,4] | ✅ |
| Case02 | x[32,4] A[8,32] B[32,8] | ✅ |
| Case03 | x[64,4] A[8,64] B[128,8] | ✅ |
| Case04 | x[32,2] A[16,32] B[256,16] | ✅ |
| Case05 | x[64,4] A[4,64] B[64,4] | ✅ |
| Case06 | x[32,16] A[8,32] B[64,8] | ✅ |
| Case07 | x[128,4] A[32,128] B[64,32] | ✅ |
| Case08 | x[16,4] A[4,16] B[16,4] | ✅ |

---

## Slide 18: Step 6 — msProf 性能分析

**关键指标** (x=[64,4] A=[8,64] B=[128,8]):

| 指标 | 值 | 分析 |
|------|-----|------|
| **总延迟** | **143.6 μs** | Kernel 执行时间 |
| **aiv_scalar_ratio** | **97.9%** | ⚠️ 标量循环主导 |
| cube_utilization | **0.0%** | ⚠️ Cube 完全未启用 |

**关键发现**: 算子运行在 Vector Core，标量计算占 98%，Cube 利用率为零！

---

## Slide 19: Step 7 — 性能对比与根因分析

**三方对比**:

| 方法 | 耗时 (μs) | 硬件单元 |
|------|--------:|---------|
| 原始 W·x (torch.mm) | **20.5** | NPU Cube |
| 非融合 SVD (2× torch.mm) | **10.0** | NPU Cube |
| 融合 SVD (自定义算子) | **143.6** | NPU Vector |

**根因**: 标量循环实现 vs Cube MMAD 的 37× 吞吐差

**结论**: SVD 分解策略正确 ✅，但融合 Kernel 实现有优化空间

---

## Slide 20: 我的踩坑记录

| 坑 | 现象 | 解决 |
|-----|------|------|
| P-1 | ccec 拒绝 `half * half` | 改用 float 累加 |
| P-2 | torch_npu 无 API | ctypes 直调 ACLNN |
| P-3 | cstdint not found | 设 CPLUS_INCLUDE_PATH |
| P-4 | msSanitizer 找不到 | 小写 mssanitizer |
| P-5 | inductor 编译风暴 | TORCHDYNAMO_DISABLE=1 |
| P-6 | 融合算子慢 14× | 需用 Cube MatMul API |
| P-7 | tileLength 无效 | 先保证用对硬件单元 |
| P-8 | JIT 编译 10min | 用 msProf 数据 |

---

## Slide 21: 优化方向

| 方案 | 做法 | 预期结果 |
|------|------|---------|
| A (推荐) | 使用 AscendC `Matmul` API 调 Cube | ~10 μs |
| B | 向量 API 替代标量循环 | ~15 μs |
| C (当前最优) | 直接用非融合 torch.mm | **已达 10.0 μs** |

> **教训**: 用标量循环实现矩阵乘法 = "有挖掘机不用，用铁锹一铲一铲挖土"

---

# 第五部分: 总结与展望

---

## Slide 22: 工具链帮了我什么

| 工具 | 在哪个阶段帮了我 | 如果没有这个工具 |
|------|----------------|----------------|
| msOpGen | 5 秒搭建工程 | 手写 30+ 分钟 |
| msSanitizer | 发现隐藏问题 | 上线后出随机错误 |
| msOpST | 8 case 自动测试 | 手写测试 2 小时 |
| msProf | 定位瓶颈 | 靠猜优化方向 |
| msDebug | 定位运行时问题 | printf 数小时 |

---

## Slide 23: 给初学者的建议

1. **先从简单算子入手** — 建议先跑通 AddCustom
2. **工具链是你的朋友** — 不要跳过任何一步检测
3. **记录每一个坑** — 以后你（和别人）会感谢自己
4. **先保精度再追速度** — 精度没对，优化无意义
5. **用 msProf 数据说话** — 不要凭感觉优化

---

## Slide 24: Thank You

**标题**: Thank You
**副标题**: 我的第一个 Ascend 算子 — SVD 矩阵分解融合线性层
**标签**: CANN · Ascend 910B · SVD 矩阵分解 · 算子开发初学者分享
