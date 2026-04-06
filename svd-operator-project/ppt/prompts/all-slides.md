# 全部 Slides — NotebookLM 完整输入

> **用途**: 将此文件完整粘贴到 Google NotebookLM，自动生成 PPT 框架

---

## PPT 基本信息

- **标题**: 我的第一个 Ascend 算子 — 从零实现 SVD 矩阵分解融合线性层
- **副标题**: 一个初学者的 CANN 工具链探险
- **标签**: CANN · Ascend 910B4 · SVD 矩阵分解 · 算子开发 · 初学者分享
- **页数**: 20

---

## Slide 1: 封面

**标题**: 我的第一个 Ascend 算子
**副标题**: 从零实现 SVD 矩阵分解融合线性层 — 一个初学者的工具链探险
**标签**: CANN · Ascend 910B · SVD 矩阵分解 · 算子开发 · 初学者分享

---

## Slide 2: 我为什么要学算子开发？

**叙事核心**: 从实际痛点出发

**内容**:
- 在做 LLM 推理时，发现线性层的大矩阵乘法（如 4096×4096）占了很多延迟
- SVD 矩阵分解可以把一个大矩阵 W 拆成两个小矩阵 B·A，计算量大幅降低
- "能不能写一个融合算子，把两次小矩阵乘法融合在一个 Kernel 里？"
- 搜到了 CANN 算子开发工具链 → "虽然看起来很难，但有工具支撑应该可以试试"

---

## Slide 3: SVD 矩阵分解的思路 + 融合优化

**叙事核心**: 简明解释数学原理和优化方向

**左侧 - SVD 分解公式**:
- 原始: y = W · x, W ∈ R^(d_out × d_in) → 1 次大 MatMul
- SVD: W ≈ B · A, A ∈ R^(r × d_in), B ∈ R^(d_out × r)
- 分解: y = B · (A · x) → 2 次小 MatMul
- 当 r << d 时，计算量大幅降低！

**计算量对比**:
| 方式 | 计算量 (FLOPs) | 例子 (d=4096, r=64) |
|------|----------------|---------------------|
| 原始 W·x | d_out × d_in | 16,777,216 |
| SVD B·(A·x) | r×(d_in+d_out) | 524,288 (**32× 减少**) |

**右侧 - 融合 vs 非融合数据流**:
- 非融合: x → [Kernel1] → t (写GM) → [Kernel2] (读GM) → y
- 融合: x → [SvdFusedLinear: t留UB → y] → y (零次中间 GM 读写)

---

## Slide 4: CANN 工具链 — 我的武器库

**叙事核心**: 快速认识工具，不展开细节

| 工具 | 一句话功能 | 阶段 |
|------|-----------|------|
| msOpGen | JSON → 完整工程骨架 | 搭建项目 |
| msOpST | 自动化多 case 测试 | 验证正确性 |
| msSanitizer | NPU 内存/竞争检测 | 发现隐藏 Bug |
| msProf | 性能采集与分析 | 定位瓶颈 |
| msDebug | NPU 上断点调试 | 排查问题 |
| op_ut_run | UT 单元测试框架 | 最终验收 |
| msleaks | 内存泄漏检测 | 安全保证 |

**底部引导**: "接下来，我会在实操的每个阶段逐一展示这些工具怎么帮到我"

---

## Slide 5: 第一步 — 5 秒搭骨架 (msOpGen)

**叙事核心**: "我第一次用 msOpGen 的惊喜"

**左上 - JSON 定义**:
```json
[{
    "op": "SvdFusedLinear",
    "input_desc": [
        {"name": "x", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_a", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_b", "format": ["ND"], "type": ["float16"]}
    ],
    "output_desc": [
        {"name": "y", "format": ["ND"], "type": ["float16"]}
    ]
}]
```

**右上 - 一条命令**:
```bash
msopgen gen -i svd_fused_linear.json -f pytorch -c ai_core-Ascend910B2 -out ./SvdFusedLinear
```

**对比表**:
| 对比项 | 手动搭建 | msOpGen 生成 |
|--------|---------|-------------|
| 耗时 | ~30 分钟 | **< 5 秒** |

---

## Slide 6: 第二步 — 写 Kernel (Ascend C)

**叙事核心**: "第一次用 Ascend C 写矩阵乘法"

**核心代码逻辑**:
- Init(): 初始化 TPipe、队列、Buffer
- Process():
  - CopyIn: GM → UB (加载 x, A, B)
  - Compute: t = A·x (UB), y = B·t (UB) — 融合核心: t 保留在 UB！
  - CopyOut: UB → GM (写回 y)

**数据流图**:
GM → (MTE2) → UB → L0A/L0B → Cube (MatMul) → L0C → UB → (MTE3) → GM

---

## Slide 7: 第三步 — 编译上板 + 精度验证

**叙事核心**: "编译能过、精度能对，才算迈出了第一步"

**编译**: `bash build.sh` → SUCCESS

**精度验证结果** (vs CPU fp32 golden):
| Shape | max_rel_err | mean_rel_err | 结果 |
|-------|-------------|--------------|------|
| x[64,4] A[8,64] B[128,8] → y[128,4] | 3.22% | 0.06% | ✅ PASS |

> 阈值: max_rel_err < 5% 为 PASS

---

## Slide 8: 我的踩坑记录 ①

| 问题 | 现象 | 根因 | 解决 |
|------|------|------|------|
| P-1 | ccec 拒绝 half*half 标量运算 | AscendC half 不支持标量乘法 | float 累加 |
| P-2 | torch_npu 无 _npu_native_forward | PyTorch 2.8 接口变更 | ctypes 直调 ACLNN |
| P-3 | 编译报 cstdint not found | 头文件路径问题 | 设置 CPLUS_INCLUDE_PATH |
| P-4 | msSanitizer 找不到 | 命令拼写问题 | 小写 mssanitizer |
| P-5 | torch.mm 触发 inductor 编译风暴 | PyTorch 2.x 动态编译 | TORCHDYNAMO_DISABLE=1 |

---

## Slide 9: 第四步 — 有 Bug 吗？ (msSanitizer)

**叙事核心**: "跑通了不代表没 Bug，msSanitizer 是上线前的安全网"

**三种检测模式全部通过**:
| 检测模式 | 检出数 | 结果 |
|---------|--------|------|
| memcheck | **0 errors** | ✅ PASS |
| racecheck | **0 errors** | ✅ PASS |
| initcheck | **0 errors** | ✅ PASS |

---

## Slide 10: 第五步 — 系统化测试 (msOpST)

**叙事核心**: "一条命令覆盖多种 Shape"

**测试矩阵** (8/8 全部通过):
| Case | Shape | max_rel | 结果 |
|------|-------|---------|------|
| Case01_Small | x[16,2] A[4,16] B[32,4] | 0.000% | ✅ PASS |
| Case02_Square | x[32,4] A[8,32] B[32,8] | 0.000% | ✅ PASS |
| Case03_Original | x[64,4] A[8,64] B[128,8] | 0.000% | ✅ PASS |
| Case04_Wide | x[32,2] A[16,32] B[256,16] | 0.000% | ✅ PASS |
| Case05_Batch4 | x[64,4] A[4,64] B[64,4] | 0.000% | ✅ PASS |
| Case06_LargeBatch | x[32,16] A[8,32] B[64,8] | 0.000% | ✅ PASS |
| Case07_HighRank | x[128,4] A[32,128] B[64,32] | 0.000% | ✅ PASS |
| Case08_Tiny | x[16,4] A[4,16] B[16,4] | 0.000% | ✅ PASS |

---

## Slide 11: 第六步 — 它够快吗？ (msProf)

**叙事核心**: "算子跑通了，但我想知道瓶颈在哪"

**关键性能指标** (x=[64,4] A=[8,64] B=[128,8]):
| 指标 | 值 | 分析 |
|------|-----|------|
| 总延迟 | **143.6 μs** | Kernel 执行时间 |
| Task Type | AI_VECTOR_CORE | ⚠️ 未使用 Cube |
| aiv_scalar_ratio | **97.9%** | 标量循环主导 |
| cube_utilization | **0.0%** | ⚠️ Cube 完全未启用 |

**关键发现**: 算子运行在 Vector Core，标量计算占 98%，Cube 利用率为零！

---

## Slide 12: 性能优化 — 用数据驱动调优

**叙事核心**: "msProf 告诉我瓶颈在哪"

**tileLength 参数对比**:
| 指标 | V1 (256) | V2 (64) | V3 (1024) |
|------|:---:|:---:|:---:|
| Task Duration (μs) | **141.6** | 142.8 | 142.6 |

**结论**: tileLength 调参 < 1% 差异，瓶颈在计算指令本身

**优化方向**:
| 优化策略 | 预期效果 |
|----------|----------|
| AscendC Matmul API | ~10-50× 提升 |
| 向量 API | ~10-30× 提升 |

---

## Slide 13: 我的踩坑记录 ②

| 坑 | 现象 | 根因 | 教训 |
|-----|------|------|------|
| P-6 | 融合算子比原始慢 14× | Cube 利用率 0% | 必须用 Cube MatMul 指令 |
| P-7 | tileLength 调参无效 | 瓶颈在计算指令 | 先保证用对硬件单元 |
| P-8 | ACLNN 首次编译 >10min | CANN JIT 机制 | 用 msProf 数据 |

---

## Slide 14: 第七步 — UT 与最终验收

**UT 结果汇总**:
| 测试项 | 通过 | 失败 | 通过率 |
|--------|------|------|--------|
| 多 Shape 精度测试 | 8 | 0 | **100%** |
| msSanitizer 3 模式 | ✅ | - | - |
| op_ut_run | ⚠️ | - | 需 ADK Simulator |

---

## Slide 15: 性能决战 — 三路对比

**叙事核心**: 用数据揭示策略正确 vs 实现错误

| 方法 | 耗时 (μs) | 硬件 | FLOPs |
|------|--------:|------|------:|
| Full W·x (torch.mm) | 20.5 | Cube | 65,536 |
| Non-Fused SVD B·(A·x) | **10.0** | Cube | 12,288 |
| Fused SVD (Custom Op) | **143.6** | Vector | 12,288 |

**关键结论**:
- SVD 分解减少 81% FLOPs ✓
- 非融合 torch.mm×2 已达 2× 加速 ✓
- 融合算子慢 14× — 根因: scalar 98% / Cube 0%

---

## Slide 16: 替换到推理流程中

**注**: 当前 Kernel 未优化，待完成 Cube MatMul API 后补充

| 指标 | 原始推理 | 预期优化后 |
|------|---------|-----------|
| per-token 延迟 | baseline | ~10μs |

---

## Slide 17: 工具链帮了我什么

| 工具 | 帮了什么 | 如果没有 |
|------|---------|---------|
| msOpGen | 5 秒搭建工程 | 30+ 分钟手写 |
| msOpST | 8 case 自动测试 | 2 小时手写 |
| msSanitizer | 发现隐藏问题 | 上线后随机错误 |
| msProf | 定位瓶颈 | 靠猜优化 |

---

## Slide 18: 给初学者的建议

1. 先从简单算子入手（建议先跑通 AddCustom）
2. 工具链是你的朋友，不要跳过任何检测
3. 记录每一个坑
4. 先保精度再追速度
5. 用 msProf 数据说话

**踩坑清单回顾**:
| 坑 | 总结 |
|-----|------|
| P-1 | ccec 不支持 half*half → float 累加 |
| P-6 | 融合慢 14× → Cube 0% |

---

## Slide 19: SVD 算子的更多可能

- 动态秩选择
- 分层差异化压缩
- 量化 + SVD
- 联合分解

---

## Slide 20: Thank You

**标题**: Thank You
**副标题**: 我的第一个 Ascend 算子 — SVD 矩阵分解融合线性层
**底部**:
- CANN · Ascend 910B4 · SVD 矩阵分解 · 算子开发初学者分享
- 代码仓库链接
- 联系方式
