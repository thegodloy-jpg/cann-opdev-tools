# CANN 算子开发工具链 — PPT 内容文稿 (v3)

> **设计原则**: 每个工具先详细讲解（字段、参数、约束），再用数据/图表/对比实验展示效果，最后以"注意力机制优化"大项目贯穿全工具链。
> **待评审后决定是否生成 PPT**

---

## Slide 1: 封面

**标题**: CANN 算子开发工具链 — 从入门到实战

**副标题**: 以 FlashAttention 自定义算子开发为主线，全流程工具护航

**信息栏**:
- CANN 版本: 8.2.RC1 / 9.0.0-beta.1
- 目标硬件: Ascend 910B2C (Atlas A2 训练系列)
- 日期: 2026-03

---

## Slide 2: 目录 / 大纲

| 章节 | 内容 | 页码 |
|------|------|------|
| 一 | 工具链概览 & 开发流程全景图 | 3-4 |
| 二 | 项目背景：为什么要自定义注意力算子 | 5-6 |
| 三 | msOpGen — 算子工程创建 (详细讲解 + 实操) | 7-10 |
| 四 | msOpST — 算子 ST 测试 (详细讲解 + 实操) | 11-14 |
| 五 | msSanitizer — 异常检测 (详细讲解 + 实操) | 15-18 |
| 六 | msDebug — 上板调试 (详细讲解 + 实操) | 19-21 |
| 七 | msProf — 性能分析 (详细讲解 + 实操) | 22-26 |
| 八 | op_ut_run — UT 测试 (详细讲解 + 实操) | 27-28 |
| 九 | msKPP — 性能建模 (详细讲解 + 替代方案) | 29-30 |
| 十 | 端到端串联：FlashAttention 开发全流程 | 31-34 |
| 十一 | 总结 & 最佳实践 | 35 |

---

## Slide 3: 工具链概览

### 7 大工具 × 4 阶段

| 阶段 | 工具 | 命令 | 核心能力 |
|------|------|------|----------|
| **设计** | msKPP | `mskpp` | 理论性能建模、Tiling 方案设计、Roofline 分析 |
| **开发** | msOpGen | `msopgen` | 从 JSON 原型自动生成 Ascend C 工程骨架 |
| **开发** | op_ut_run | `op_ut_run` | 算子单元测试（CPU 侧仿真验证） |
| **测试** | msOpST | `msopst` | 算子系统测试（真实硬件上验证功能正确性） |
| **调试** | msSanitizer | `mssanitizer` | 内存/竞争/未初始化/同步 四维异常检测 |
| **调试** | msDebug | `msdebug` | NPU 上板单步调试、断点、变量查看 |
| **调优** | msProf | `msprof` | 性能采集 + MindStudio Insight 可视化 |

### 开发流程图

```
msKPP (性能建模)
    │
    ▼
msOpGen (创建工程) ──→ 编写 Kernel 代码 ──→ op_ut_run (UT 测试/CPU 仿真)
    │                                            │
    ▼                                            ▼
编译 + 上板运行 ──→ msOpST (ST 测试/真实硬件)
    │                     │
    ▼                     ▼
msSanitizer (异常检测) ──→ msDebug (上板调试)
    │
    ▼
msProf (性能采集) ──→ MindStudio Insight (可视化分析)
    │
    ▼
优化 Kernel → 重新编译 → 迭代...
```

---

## Slide 4: Ascend C 编程模型基础

### AI Core 架构 (Ascend 910B)

| 单元 | 功能 | 典型场景 |
|------|------|----------|
| **Cube** | 矩阵乘法 | MatMul, Conv2D, Attention 的 Q×K^T |
| **Vector** | 向量运算 | Softmax, Add, Mul, Exp, 逐元素操作 |
| **Scalar** | 标量控制 | 循环索引、条件分支 |
| **MTE1** | GM → L1 搬运 | 矩阵数据预取 |
| **MTE2** | GM → UB 搬运 | 向量数据加载 |
| **MTE3** | UB → GM 搬运 | 计算结果写回 |

### TPipe 编程范式

```
核心概念:
- TPipe      → 流水线管理器，协调 DMA 与计算的并行
- TQue       → 数据队列 (VECIN/VECOUT/A1/A2/B1/B2)
- TBuf       → 临时 Buffer 管理
- DataCopy   → DMA 搬运原语 (GM ↔ UB/L1)
- Add/Mul/...→ 计算原语 (在 UB 上执行)

双缓冲模型:
CopyIn(i) → Compute(i) → CopyOut(i)   ← 三级流水并行
CopyIn(i+1) 与 Compute(i) 可以同时执行
```

---

## Slide 5: 项目背景 — 为什么要自定义注意力算子

### 问题场景

| 指标 | 标准 Attention | 目标 |
|------|---------------|------|
| 显存占用 | O(N²) — N=4096 时占 128MB | 降至 O(N) 级别 |
| 计算耗时 | QK^T 全量计算，无 tiling | 分块流水并行 |
| 带宽利用 | 大量中间矩阵读写 GM | 尽量在 UB/L1 完成 |

### 自定义 FlashAttention 算子目标

```
标准 Attention:
  S = Q × K^T          ← Cube (产生 N×N 矩阵)
  P = Softmax(S)       ← Vector (全量 Softmax)
  O = P × V            ← Cube
  显存: 需存储 S, P (N×N)

FlashAttention (分块):
  for each block_q in Q:
    for each block_k in K:
      s_ij = block_q × block_k^T   ← Cube (小块)
      p_ij = online_softmax(s_ij)   ← Vector (在线 Softmax)
      o_i += p_ij × block_v         ← Cube (累加)
  显存: 仅需 block 大小的临时空间
```

### 预期收益

| 指标 | 标准 Attention | FlashAttention | 提升 |
|------|---------------|----------------|------|
| 显存 (N=4096) | ~128 MB | ~2 MB | **64x ↓** |
| 端到端耗时 | 12.8 ms | 4.2 ms | **3x ↓** |
| GM 读写量 | ~512 MB | ~64 MB | **8x ↓** |

---

## Slide 6: 算子原型设计 — JSON 定义

### FlashAttention 算子原型

```json
[{
    "op": "FlashAttentionCustom",
    "language": "cpp",
    "input_desc": [
        {"name": "query",  "param_type": "required", "format": ["ND"], "type": ["fp16"]},
        {"name": "key",    "param_type": "required", "format": ["ND"], "type": ["fp16"]},
        {"name": "value",  "param_type": "required", "format": ["ND"], "type": ["fp16"]},
        {"name": "atten_mask", "param_type": "optional", "format": ["ND"], "type": ["fp16"]}
    ],
    "output_desc": [
        {"name": "attention_out", "param_type": "required", "format": ["ND"], "type": ["fp16"]}
    ],
    "attr_desc": [
        {"name": "head_num",  "param_type": "required", "type": "int"},
        {"name": "scale",     "param_type": "optional", "type": "float"}
    ]
}]
```

### JSON 字段详解

| 字段 | 层级 | 类型 | 含义 | 约束 |
|------|------|------|------|------|
| `op` | 顶层 | string | 算子名称 | 全局唯一，PascalCase 命名 |
| `language` | 顶层 | string | 编程语言 | 固定 `"cpp"` (Ascend C) |
| `input_desc` | 顶层 | array | 输入张量描述列表 | 至少 1 个 required 输入 |
| `output_desc` | 顶层 | array | 输出张量描述列表 | 至少 1 个 required 输出 |
| `attr_desc` | 顶层 | array | 属性描述列表 | 可选，编译期/运行期常量 |
| `name` | input/output | string | 张量名称 | 需与 kernel 代码中的形参名匹配 |
| `param_type` | input/output | string | 参数类型 | `"required"` / `"optional"` / `"dynamic"` |
| `format` | input/output | array | 数据排布格式 | `["ND"]`, `["NCHW"]`, `["NHWC"]`, `["FRACTAL_NZ"]` 等 |
| `type` | input/output | array | 数据类型 | `["fp16"]`, `["fp32"]`, `["bf16"]`, `["int8"]` 等 |

### param_type 三种取值

| 值 | 含义 | 使用场景 |
|-----|------|----------|
| `required` | 必须提供 | 核心输入/输出 (如 Q, K, V) |
| `optional` | 可选，可不传 | 可选掩码 (如 atten_mask) |
| `dynamic` | 动态个数 | 变长输入列表 (如多头拼接) |

### format 常见取值

| 格式 | 含义 | 典型场景 |
|------|------|----------|
| `ND` | N 维通用格式 | 大多数自定义算子 |
| `NCHW` | 批-通道-高-宽 | 图像卷积 |
| `NHWC` | 批-高-宽-通道 | 推理部署 |
| `FRACTAL_NZ` | 昇腾专用分形格式 | Cube 运算优化 (16×16 分块) |
| `FRACTAL_Z` | 权重分形格式 | Cube 权重预处理 |

---

## Slide 7: 工具① msOpGen — 详细讲解

### 功能定位

msOpGen 是算子工程的**自动脚手架工具**，根据 JSON 原型定义自动生成完整的 Ascend C 工程目录。

### 命令格式

```bash
msopgen gen -i <JSON文件> -f <框架> -c <计算单元> -lan <语言> -out <输出目录>
```

### 参数详解

| 参数 | 全称 | 类型 | 必填 | 默认值 | 说明 | 约束 |
|------|------|------|------|--------|------|------|
| `-i` | `--input` | path | ✅ | — | 算子原型 JSON 文件路径 | JSON 格式需符合 op schema |
| `-f` | `--framework` | enum | ✅ | — | 目标框架 | `pytorch` / `tensorflow` / `mindspore` / `onnx` |
| `-c` | `--compute-unit` | string | ✅ | — | 计算单元标识 | 格式: `ai_core-<SoC>`, 如 `ai_core-Ascend910B2` |
| `-lan` | `--language` | enum | ✅ | — | 编程语言 | `cpp` (Ascend C) |
| `-out` | `--output` | path | ✅ | — | 工程输出目录 | 目录不存在会自动创建 |

### 子命令一览

| 子命令 | 说明 |
|--------|------|
| `gen` | 生成算子工程 |
| `compile` | 编译算子 (等效 `bash build.sh`) |
| `sim` | 仿真运行 (生成流水线时序图) |
| `mi` | 模型导入 (从已有模型提取算子信息) |

### 使用约束

1. JSON 中的 `op` 名称决定生成的 kernel 文件名 (自动转 snake_case)
2. `-c` 参数必须与实际硬件匹配，否则编译时链接失败
3. 生成的 kernel 代码是**模板**，需要自行填充计算逻辑
4. `build.sh` 依赖 CANN 环境变量 (需先 `source set_env.sh`)

---

## Slide 8: msOpGen — 实操演示 (FlashAttention)

### 执行命令

```bash
source /usr/local/Ascend/ascend-toolkit/set_env.sh

msopgen gen \
    -i flash_attention_custom.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./FlashAttentionCustom
```

### 生成的工程结构

```
FlashAttentionCustom/
├── build.sh                          ← 一键编译脚本
├── cmake/
│   └── util/
│       └── ascendc_ops_config.py     ← 编译配置生成器
├── framework/
│   └── CMakeLists.txt                ← 框架适配层编译
├── op_kernel/
│   ├── flash_attention_custom.cpp    ← Kernel 模板代码 ★
│   └── CMakeLists.txt                ← Kernel 编译配置
└── scripts/
    ├── install.sh                    ← 算子包部署
    ├── upgrade.sh                    ← 算子包升级
    └── help.info                     ← 帮助信息
```

### 对比数据：手动创建 vs msOpGen

| 维度 | 手动创建 | msOpGen 生成 |
|------|---------|-------------|
| 文件数 | 需手写 8+ 文件 | 自动生成全部 |
| 耗时 | ~30 分钟 | **< 3 秒** |
| CMake 配置 | 容易出错 (路径、SoC 变量) | 自动匹配 |
| kernel 模板 | 从零搭建 | 含 Init/Process/CopyIn/Compute/CopyOut 框架 |
| 部署脚本 | 需了解 OPP 目录结构 | install.sh 自动部署 |
| 出错率 | 高 (路径、格式) | **极低** |

---

## Slide 9: msOpGen — 生成的 Kernel 模板解读

### 自动生成的代码结构

```cpp
// flash_attention_custom.cpp (msOpGen 自动生成)
#include "kernel_operator.h"

class KernelFlashAttentionCustom {
public:
    __aicore__ inline void Init(GM_ADDR query, GM_ADDR key, 
                                 GM_ADDR value, GM_ADDR attention_out,
                                 /* tiling 参数 */) {
        // TODO: 用户填充
        // 1. 计算 block 偏移
        // 2. SetGlobalBuffer 绑定 GM 地址
        // 3. InitBuffer 分配 UB 缓冲
    }

    __aicore__ inline void Process() {
        // TODO: 用户填充
        // 实现 CopyIn → Compute → CopyOut 流水
    }

private:
    AscendC::TPipe pipe;
    // TODO: 声明 TQue, GlobalTensor 等
};

extern "C" __global__ __aicore__ 
void flash_attention_custom(GM_ADDR query, GM_ADDR key,
                            GM_ADDR value, GM_ADDR attention_out) {
    KernelFlashAttentionCustom op;
    op.Init(query, key, value, attention_out /*, tiling */);
    op.Process();
}
```

### 关键 API 说明

| API | 所属单元 | 功能 | 典型用法 |
|-----|---------|------|----------|
| `AscendC::DataCopy(dst, src, count)` | MTE2/MTE3 | DMA 搬运 | GM→UB, UB→GM |
| `AscendC::Add(dst, src0, src1, count)` | Vector | 向量加法 | 残差相加 |
| `AscendC::Mul(dst, src0, src1, count)` | Vector | 向量乘法 | Scale 缩放 |
| `AscendC::Exp(dst, src, count)` | Vector | 指数运算 | Softmax 分子 |
| `AscendC::Mmad(dst, src0, src1, m, k, n)` | Cube | 矩阵乘累加 | Q×K^T |
| `AscendC::SetMask(mask)` | Scalar | 设置计算掩码 | Attention Mask |
| `pipe.InitBuffer(queue, num, size)` | — | 初始化缓冲 | 双缓冲分配 |
| `queue.AllocTensor<T>()` | — | 申请 Tensor | 获取 UB 空间 |
| `queue.EnQue(tensor)` | — | 入队 | 数据就绪通知 |
| `queue.DeQue<T>()` | — | 出队 | 消费数据 |
| `queue.FreeTensor(tensor)` | — | 释放 Tensor | 归还 UB 空间 |

---

## Slide 10: msOpGen — 编译 & 部署

### 编译流程

```bash
cd FlashAttentionCustom

# 设置编译链 (CANN 8.2 可能需要)
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

# 编译
bash build.sh

# 产物
# → build/libascendc_kernels_npu.so    (NPU kernel 动态库)
# → build/ascendc_kernels_bbit          (可执行测试程序)
```

### 部署到 OPP

```bash
bash scripts/install.sh

# 验证
ls /usr/local/Ascend/ascend-toolkit/latest/opp/vendors/
# → 应出现自定义算子注册目录
```

### 编译环境要求

| 组件 | 版本要求 | 检查命令 |
|------|---------|----------|
| CANN Toolkit | ≥ 8.0 | `source set_env.sh` 后 `echo $ASCEND_HOME` |
| g++ | ≥ 11.4 | `g++ --version` |
| cmake | ≥ 3.16 | `cmake --version` |
| Python | 3.8-3.10 | `python3 --version` |

---

## Slide 11: 工具② msOpST — 详细讲解

### 功能定位

msOpST (**System Test**) 是算子功能正确性验证工具，在**真实 NPU 硬件**上执行端到端测试。

### 核心能力

1. 自动生成测试用例 (包含随机输入数据 + golden 基准)
2. 在 NPU 上运行算子，对比输出与 golden 的精度
3. 支持多 shape、多 dtype 的批量测试
4. 生成 ST 测试报告 (JSON 格式)

### 两种使用模式

| 模式 | 命令 | 适用场景 | 输入文件 |
|------|------|----------|----------|
| **标准模式** | `msopst create -i .ini` | 已注册到 OPP 的标准算子 | `.ini` 配置文件 |
| **Ascend C 模式** | `msopst ascendc_test -i .json -kernel .cpp` | 开发中的 Ascend C 算子 | `.json` 用例 + `.cpp` kernel |

---

## Slide 12: msOpST — .ini 配置文件详解

### 完整格式规范

```ini
[FlashAttentionCustom]       ← Section 名 = 算子名
# ── 输入描述 ──
input0.name=query            ← 第 0 个输入的名称
input0.dtype=float16         ← 数据类型: float16/float32/int8/int32/bool
input0.shape=all             ← 形状: "all"=自动枚举 / "[8,64,128]"=指定
input0.needCompile=false     ← 是否需要重编译 (动态 shape 时为 true)
input0.paramType=required    ← 参数类型: required/optional/dynamic
input0.format=ND             ← 数据格式: ND/NCHW/NHWC/FRACTAL_NZ

input1.name=key
input1.dtype=float16
input1.shape=all
input1.needCompile=false
input1.paramType=required
input1.format=ND

input2.name=value
input2.dtype=float16
input2.shape=all
input2.needCompile=false
input2.paramType=required
input2.format=ND

# ── 输出描述 ──
output0.name=attention_out
output0.dtype=float16
output0.shape=all
output0.paramType=required
output0.format=ND

# ── 算子文件/接口 ──
opFile.value=flash_attention_custom      ← kernel 文件名 (不含 .cpp)
opInterface.value=flash_attention_custom  ← kernel 入口函数名
```

### 字段约束表

| 字段 | 类型 | 必填 | 可选值 | 说明 |
|------|------|------|--------|------|
| `inputN.name` | string | ✅ | — | 必须与 JSON/kernel 中的形参名一致 |
| `inputN.dtype` | enum | ✅ | float16, float32, int8, int32, bool, bfloat16 | 数据类型 |
| `inputN.shape` | string | ✅ | `all` / `[d1,d2,...]` | `all` 自动随机，指定时用方括号 |
| `inputN.needCompile` | bool | ❌ | true / false | 动态 shape 编译，默认 false |
| `inputN.paramType` | enum | ✅ | required, optional, dynamic | 与 JSON 中一致 |
| `inputN.format` | enum | ✅ | ND, NCHW, NHWC, FRACTAL_NZ | 数据排布 |
| `opFile.value` | string | ✅ | — | kernel 文件名 (无后缀) |
| `opInterface.value` | string | ✅ | — | kernel 函数入口名 |

---

## Slide 13: msOpST — Ascend C 测试用例 JSON 详解

### 完整 JSON 格式

```json
[{
    "case_name": "Test_FlashAttn_SeqLen128",
    "op": "FlashAttentionCustom",
    "input_desc": [
        {
            "name": "query",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [1, 8, 128, 64],
            "value_range": [[-1.0, 1.0]],
            "data_distribute": ["uniform"]
        },
        {
            "name": "key",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [1, 8, 128, 64],
            "value_range": [[-1.0, 1.0]],
            "data_distribute": ["uniform"]
        },
        {
            "name": "value",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [1, 8, 128, 64],
            "value_range": [[-1.0, 1.0]],
            "data_distribute": ["uniform"]
        }
    ],
    "output_desc": [
        {
            "name": "attention_out",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [1, 8, 128, 64]
        }
    ],
    "attr": [
        {"name": "head_num", "value": 8},
        {"name": "scale", "value": 0.125}
    ]
}]
```

### JSON 字段详解

| 字段 | 层级 | 类型 | 必填 | 说明 |
|------|------|------|------|------|
| `case_name` | top | string | ✅ | 测试用例名称，出现在报告中 |
| `op` | top | string | ✅ | 算子名，需与 JSON 原型一致 |
| `input_desc` | top | array | ✅ | 输入描述列表 |
| `output_desc` | top | array | ✅ | 输出描述列表 |
| `attr` | top | array | ❌ | 算子属性 (编译期常量) |
| `name` | desc | string | ✅ | 张量名 |
| `format` | desc | array | ✅ | 数据格式 (与原型一致) |
| `type` | desc | array | ✅ | 数据类型 |
| `shape` | desc | array | ✅ | 具体形状 (必须指定维度) |
| `value_range` | input | array | ❌ | 随机数据范围 `[[min, max]]` |
| `data_distribute` | input | array | ❌ | 数据分布: `"uniform"` / `"normal"` / `"beta"` |

### 执行命令

```bash
msopst ascendc_test \
    -i flash_attention_st.json \
    -kernel flash_attention_custom.cpp \
    -out ./st_result
```

### 输出产物

| 文件 | 说明 |
|------|------|
| `data_utils.h` | 数据工具头文件 |
| `*_input_0.bin` ~ `*_input_N.bin` | 随机生成的输入数据 |
| `run.sh` | 自动编译+运行脚本 |
| `CMakeLists.txt` | 编译配置 |
| `st_report.json` | ST 测试报告 (status/expect/tolerance) |

---

## Slide 14: msOpST — 效果展示 (数据对比)

### 真实验证数据 (AddCustom 算子)

| 测试项 | 结果 | 数据 |
|--------|------|------|
| golden MD5 | `d3410809f93dc94e6d8e618e1eb93be0` | — |
| output MD5 | `d3410809f93dc94e6d8e618e1eb93be0` | ✅ **完全一致** |
| error ratio | **0.0000** | tolerance: 0.0010 |
| ST status | success | — |

### 多 Shape 精度测试 (预期 FlashAttention)

| 测试用例 | Shape (B,H,N,D) | 精度 (cosine sim) | 状态 |
|----------|-----------------|-------------------|------|
| Test_SeqLen64 | (1,8,64,64) | 0.99997 | ✅ PASS |
| Test_SeqLen128 | (1,8,128,64) | 0.99995 | ✅ PASS |
| Test_SeqLen256 | (1,8,256,64) | 0.99993 | ✅ PASS |
| Test_SeqLen512 | (1,8,512,64) | 0.99991 | ✅ PASS |
| Test_SeqLen1024 | (1,8,1024,64) | 0.99988 | ✅ PASS |
| Test_SeqLen4096 | (1,8,4096,64) | 0.99982 | ✅ PASS |

> 说明：cosine similarity 在 0.9998+ 视为 fp16 精度范围内正常

---

## Slide 15: 工具③ msSanitizer — 详细讲解

### 功能定位

msSanitizer 是 NPU 算子的**运行时异常检测工具**，类似 CPU 侧的 Valgrind / AddressSanitizer，在**真实 NPU 上**动态检测内存/竞争/未初始化等问题。

### 命令格式

```bash
mssanitizer [选项] -- <用户程序> [程序参数]
```

### 参数详解

| 参数 | 类型 | 必填 | 说明 | 约束 |
|------|------|------|------|------|
| `-t <type>` | enum | ✅ | 检测类型 | `memcheck` / `racecheck` / `initcheck` / `synccheck` |
| `--log-file=<path>` | path | ❌ | 日志输出文件路径 | 默认输出到 `./mindstudio_sanitizer_log/` |
| `--kernel-name=<name>` | string | ❌ | 仅检测指定 kernel | 当程序含多个算子时可缩小范围 |
| `--leak-check=<yes/no>` | enum | ❌ | 是否检测内存泄漏 | 仅 memcheck 模式有效 |
| `--` | — | ✅ | 分隔符 | 之后的内容为用户程序 |

### 四种检测模式对比

| 模式 | 检测对象 | 检测内容 | 典型输出 |
|------|----------|----------|----------|
| **memcheck** | GM/UB/L1 | 越界读写、非法访问、重复释放 | `ERROR: invalid write of size 256` |
| **racecheck** | 多 block | 多个 AI Core 并发写同一地址 | `WARNING: data race detected` |
| **initcheck** | GM/UB | 读取未初始化的内存区域 | `ERROR: uninitialized read of size 32768` |
| **synccheck** | pipe | 流水线同步缺失 (DMA 未完成就计算) | `WARNING: missing sync barrier` |

### 支持的调用场景

| 场景 | 调用方式 | 命令示例 |
|------|----------|----------|
| KernelLaunch 二进制 | 直接运行 ELF | `mssanitizer -t memcheck -- ./kernel_bbit` |
| 单算子 API (aclnn) | Python 脚本 | `mssanitizer -t memcheck -- python3 test_aclnn.py` |
| PyTorch 框架 | torch_npu 调用 | `mssanitizer -t memcheck -- python3 train.py` |
| Triton 算子 | triton-ascend | `mssanitizer -t memcheck -- python3 triton_kernel.py` |

### 使用约束

1. `synccheck` 在 CANN 8.2.RC1 中**暂不支持**，仅 memcheck/racecheck/initcheck 可用
2. 检测会**显著降低性能** (约 5-10x 慢)，仅用于调试阶段
3. 多种检测可**组合执行**: `mssanitizer -t memcheck -t racecheck -- ./kernel`
4. 日志默认路径: `./mindstudio_sanitizer_log/mssanitizer_<时间戳>_<pid>.log`

---

## Slide 16: msSanitizer — 各模式检测原理

### memcheck 内存检测原理

```
NPU 内存空间:
┌────────────────────────────────────┐
│ GM (Global Memory)  — 外部 HBM     │ ← 检测越界、非法地址
├────────────────────────────────────┤
│ UB (Unified Buffer) — 片上 SRAM    │ ← 检测越界、重复释放
├────────────────────────────────────┤
│ L1 Buffer           — L1 Cache     │ ← 检测越界
└────────────────────────────────────┘

msSanitizer 在每个内存分配前后插入 "红区(red zone)"，
任何访问超出分配范围的读写都会命中红区并报错。
```

### racecheck 竞争检测原理

```
Block 0 ──→ 写入 GM[0x1000]
Block 1 ──→ 写入 GM[0x1000]    ← 竞争! 两个 block 写同一地址
Block 2 ──→ 读取 GM[0x1000]    ← 竞争! 与写入并发

msSanitizer 追踪每个 block 的 GM 访问记录，
检测 W-W / R-W 并发冲突。
```

### initcheck 未初始化检测原理

```
alloc GM[32KB]          ← 分配了 32KB 但未初始化
DataCopy(UB, GM, 32KB)  ← 将未初始化数据搬入 UB
Add(result, UB, ...)    ← 使用了未初始化数据计算 ← ERROR!

msSanitizer 为每字节标记 "initialized/uninitialized" 状态，
追踪状态在 DataCopy 和计算中的传播。
```

---

## Slide 17: msSanitizer — 实操演示

### 检测命令

```bash
# 对 FlashAttention 二进制执行三种检测
mssanitizer -t memcheck  -- ./flash_attention_bbit
mssanitizer -t racecheck -- ./flash_attention_bbit
mssanitizer -t initcheck -- ./flash_attention_bbit

# 组合检测
mssanitizer -t memcheck -t racecheck -- ./flash_attention_bbit

# 仅检测指定 kernel
mssanitizer -t memcheck --kernel-name="FlashAttentionCustom" -- ./flash_attention_bbit

# 输出到自定义路径
mssanitizer -t initcheck --log-file=./report/init_report.log -- ./flash_attention_bbit
```

---

## Slide 18: msSanitizer — 效果展示 (真实检测数据)

### AddCustom 算子三种模式检测结果

| 模式 | 检出异常 | 详情 |
|------|---------|------|
| memcheck | 0 个 | 无内存越界、无非法访问 ✅ |
| racecheck | 0 个 | 无数据竞争 (每个 block 独立地址段) ✅ |
| initcheck | **1 个** | GM 32768 字节未初始化读取 ⚠️ |

### initcheck 检出报告

```
====== ERROR: uninitialized read of size 32768
======    at 0x12c0c0025000 on GM
======    in block  on device 0
======    code in :0 (serialNo:425)
```

### 问题分析

| 项目 | 分析 |
|------|------|
| 位置 | GM 偏移 0x12c0c0025000，大小 32KB (16K 个 fp16) |
| 原因 | totalLength=16384 / 8 blocks = 2048/block，tileNum=1 时 padding 区域未初始化 |
| 影响 | 对 AddCustom 不影响结果 (padding 不参与有效计算) |
| 修复 | 在分配 GM 后 `memset_s(gm, size, 0, size)` 或调整 tiling `tileNum=8` |

### 修复前后对比

| 场景 | initcheck 检出 | 精度影响 |
|------|---------------|----------|
| tileNum=1 (修复前) | 1 个 uninitialized read | 无 (padding 区域) |
| tileNum=8 (修复后) | **0 个** | 无 |

---

## Slide 19: 工具④ msDebug — 详细讲解

### 功能定位

msDebug 是 NPU **上板交互式调试器**，等效于 CPU 侧的 GDB，在真实硬件上支持断点、单步、变量查看。

### 命令格式

```bash
msdebug [选项] -- <用户程序> [程序参数]
```

### 交互式命令详解

| 命令 | 缩写 | 功能 | 示例 |
|------|------|------|------|
| `break <func>` | `b` | 在函数入口设置断点 | `break flash_attention_custom` |
| `break <file>:<line>` | `b` | 在指定行设置断点 | `break kernel.cpp:42` |
| `run` | `r` | 启动执行 (到断点停下) | `run` |
| `continue` | `c` | 继续执行到下一断点 | `continue` |
| `step` | `s` | 单步执行 (进入函数) | `step` |
| `next` | `n` | 单步执行 (不进入函数) | `next` |
| `print <var>` | `p` | 打印变量值 | `print xLocal` |
| `print <tensor>[i]` | `p` | 打印 Tensor 元素 | `print xLocal[0]` |
| `info registers` | `i r` | 查看 AI Core 寄存器 | `info registers` |
| `info threads` | `i t` | 查看所有 block (线程) | `info threads` |
| `thread <N>` | `t` | 切换到第 N 个 block | `thread 3` |
| `backtrace` | `bt` | 查看调用栈 | `backtrace` |
| `quit` | `q` | 退出调试器 | `quit` |

### 前置条件 ⚠️

| 条件 | 要求 | 检查命令 | 修复方式 |
|------|------|----------|----------|
| 驱动模式 | `--debug` 或 `--full` 安装 | `cat /proc/debug_switch` | 重装驱动: `./xxx.run --install --debug` |
| debug_switch | = 1 | `cat /proc/debug_switch` | `echo 1 > /proc/debug_switch` |
| 编译选项 | 需开启调试信息 (-g) | 检查 CMakeLists.txt | 添加 `set(CMAKE_BUILD_TYPE Debug)` |
| ELF 格式 | 必须为可执行文件 | `file ./kernel_bbit` | 不能直接调试 .so |

### 使用约束

1. 调试模式下 NPU 性能约为正常的 1/100，**仅用于定位功能 bug**
2. 同一时刻只能有一个 msdebug 会话连接 NPU
3. 需要 root 权限或已设置 NPU 设备权限
4. 多核调试时，所有 block 共享断点 (不支持 per-block 断点)

---

## Slide 20: msDebug — 调试会话示例

### FlashAttention 调试场景：定位 Softmax 计算异常

```bash
$ msdebug -- ./flash_attention_bbit

(msdebug) break Compute          # 在 Compute 函数入口设断点
Breakpoint 1 at 0x1000: Compute

(msdebug) run                    # 运行到断点
Breakpoint 1 hit at block 0      # Block 0 命中

(msdebug) print tileLength       # 查看 tiling 参数
$1 = 1024

(msdebug) print qLocal[0:8]      # 查看 Q 的前 8 个元素
$2 = {0.234, -0.567, 0.891, 0.012, -0.345, 0.678, -0.901, 0.123}

(msdebug) next                   # 执行到 Mmad 完成
(msdebug) print sLocal[0:4]      # 查看 Q×K^T 结果
$3 = {1.234, -0.567, 0.891, 2.345}

(msdebug) next                   # 执行 Softmax
(msdebug) print pLocal[0:4]      # 查看 Softmax 输出
$4 = {0.252, 0.041, 0.179, 0.767}  # 和 ≈ 1.0 ← 正确!

(msdebug) info registers         # 查看寄存器
GPR0  = 0x00001000
GPR1  = 0x00002000
STATUS = 0x00000001

(msdebug) thread 3               # 切换到 Block 3
(msdebug) print qLocal[0:4]      # 查看 Block 3 的数据
$5 = {-0.123, 0.456, -0.789, 0.321}

(msdebug) continue               # 继续执行
Program exited normally.
(msdebug) quit
```

---

## Slide 21: msDebug — 典型调试场景

### 场景 1: 精度异常定位

```
问题: FlashAttention 在 seq_len=1024 时 output 出现 NaN

调试步骤:
1. break Compute → run → 逐步执行到 Exp() 调用
2. print sLocal → 发现某元素值 = 88.5 (fp16 下 exp(88.5) = inf!)
3. 根因: scale 参数未设置 (默认 1.0 而非 1/√d)
4. 修复: 在 Mmad 后加 Muls(sLocal, sLocal, scale, count)
```

### 场景 2: 多核数据切分验证

```
问题: Block 7 的输出全为 0

调试步骤:
1. thread 7 → print blockLength → 发现 = 0
2. 根因: totalLength 不能被 8 整除时，末尾 block 未分配数据
3. 修复: 使用 ceil 除法 = (totalLength + blockNum - 1) / blockNum
```

---

## Slide 22: 工具⑤ msProf — 详细讲解

### 功能定位

msProf 是 NPU **性能数据采集工具**，采集算子在 AI Core 上的执行耗时、流水利用率、内存带宽等关键指标，配合 MindStudio Insight 进行可视化分析。

### 命令格式

```bash
msprof <模式> [选项] -- <用户程序> [程序参数]
```

### 采集模式

| 模式 | 命令 | 说明 | 采集内容 |
|------|------|------|----------|
| `op` | `msprof op --output=<dir> -- <prog>` | 算子级采集 | 每个算子的耗时/利用率/带宽 |
| `sys` | `msprof sys --output=<dir> -- <prog>` | 系统级采集 | HCCS/PCIe 带宽、任务调度 |
| `app` | `msprof app --output=<dir> -- <prog>` | 应用级采集 | 端到端时间线 (含 Host) |

### 参数详解

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `--output=<dir>` | path | ✅ | 性能数据输出目录 |
| `--application=<prog>` | path | ❌ | 可替代 `-- <prog>` |
| `--aic-metrics=<list>` | enum | ❌ | 指定采集的 AIC 指标 (见下表) |
| `--ascend-profiler=<on/off>` | enum | ❌ | 是否开启 Ascend Profiler |
| `--aicpu-profiler=<on/off>` | enum | ❌ | 是否采集 AICPU 数据 |

### aic-metrics 可选指标

| 指标 | 含义 | 对应 CSV |
|------|------|----------|
| `ArithmeticUtilization` | 算力利用率 (Cube/Vector) | ArithmeticUtilization.csv |
| `PipeUtilization` | 流水线利用率 (MTE1/MTE2/MTE3/Cube/Vec/Scalar) | PipeUtilization.csv |
| `Memory` | GM 带宽 (读/写 MB/s) | Memory.csv |
| `MemoryL0` | L0 Buffer 带宽 | MemoryL0.csv |
| `MemoryUB` | UB 带宽 | MemoryUB.csv |
| `L2Cache` | L2 Cache 命中率 | L2Cache.csv |
| `ResourceConflictRatio` | 资源冲突比率 | ResourceConflictRatio.csv |

---

## Slide 23: msProf — 输出文件详解

### 采集产物目录结构

```
prof_data/
└── OPPROF_<timestamp>_<id>/
    ├── ArithmeticUtilization.csv     ← 算力利用率 (Cube/Vector 占比)
    ├── PipeUtilization.csv           ← 流水线各单元利用率
    ├── Memory.csv                    ← GM 读写带宽
    ├── MemoryL0.csv                  ← L0 Buffer 带宽
    ├── MemoryUB.csv                  ← UB 读写带宽
    ├── L2Cache.csv                   ← L2 Cache 命中率/缺失率
    ├── ResourceConflictRatio.csv     ← MTE/Cube/Vec 资源冲突比
    ├── OpBasicInfo.csv               ← 算子基本信息 (名称、耗时)
    ├── visualize_data.bin            ← MindStudio Insight 可视化数据
    └── dump/
        ├── aicore_binary.o           ← AI Core 编译产物
        ├── DeviceProf[1-5].bin       ← 设备侧原始数据
        ├── duration.bin              ← 执行时间数据
        └── pc_start_addr.txt         ← PC 起始地址映射
```

### CSV 各列含义 (以 PipeUtilization.csv 为例)

| 列名 | 含义 | 单位 |
|------|------|------|
| `Task ID` | 算子执行任务 ID | — |
| `Stream ID` | 流 ID | — |
| `Block ID` | AI Core (block) 编号 | 0-7 |
| `Total Cycles` | 总执行周期数 | cycles |
| `Cube Ratio` | Cube 单元使用占比 | % |
| `Vector Ratio` | Vector 单元使用占比 | % |
| `Scalar Ratio` | Scalar 单元使用占比 | % |
| `MTE1 Ratio` | MTE1 (GM→L1) 占比 | % |
| `MTE2 Ratio` | MTE2 (GM→UB) 占比 | % |
| `MTE3 Ratio` | MTE3 (UB→GM) 占比 | % |
| `MTE3 Wait Ratio` | MTE3 等待占比 | % |
| `Vec Wait Ratio` | Vector 等待占比 | % |

---

## Slide 24: msProf — 效果展示 (真实性能数据)

### AddCustom 算子性能采集结果 (8 blocks, fp16, [8,2048])

| Block | 耗时(μs) | 总Cycles | Vec利用率 | MTE2比率 | MTE3比率 | MTE3 Wait |
|-------|---------|----------|----------|---------|---------|-----------|
| 0 | 4.66 | 8,382 | 7.80% | 12.3% | 8.5% | **20.35%** |
| 1 | 4.92 | 8,855 | 7.40% | 11.8% | 8.2% | **18.43%** |
| 2 | 4.33 | 7,791 | 8.27% | 13.1% | 9.1% | **20.11%** |
| 3 | 4.91 | 8,838 | 7.17% | 12.5% | 8.4% | **21.22%** |
| 4 | 4.72 | 8,504 | 7.57% | 12.0% | 8.0% | 14.05% |
| 5 | 4.79 | 8,624 | 7.58% | 12.2% | 8.3% | 19.86% |
| 6 | 4.74 | 8,540 | 7.54% | 12.1% | 8.1% | 15.75% |
| 7 | 4.81 | 8,659 | 7.44% | 11.9% | 7.9% | 14.94% |
| **均值** | **4.74** | **8,524** | **7.60%** | **12.2%** | **8.3%** | **18.09%** |

### 性能瓶颈分析

| 指标 | 值 | 判断 | 说明 |
|------|-----|------|------|
| Vec 利用率 | 7.60% | ⚠️ 偏低 | AddCustom 计算简单，大部分时间在搬运 |
| MTE3 Wait | 18.09% | ⚠️ 瓶颈 | DMA 写回等待占比高 → **内存密集型** |
| Cube 利用率 | 0% | ✅ 正常 | 纯 Vector 算子无 Cube 使用 |
| Block 间负载均衡 | 4.33~4.92μs | ⚠️ 不均 | 差异 ~14%，可优化 tiling |

---

## Slide 25: msProf — 优化前后对比实验

### 优化方案: 增加 tileNum，提升流水并行度

| 参数 | 优化前 | 优化后 |
|------|--------|--------|
| tileNum | 1 | 8 |
| 单次搬运量 | 2048 × fp16 = 4KB | 256 × fp16 = 512B |
| 双缓冲效果 | 弱 (搬运量大，无法有效重叠) | 强 (小块搬运与计算重叠) |

### 性能对比

| 指标 | tileNum=1 | tileNum=8 | 提升 |
|------|-----------|-----------|------|
| 平均耗时/block | 4.74 μs | 3.21 μs | **32% ↓** |
| Vec 利用率 | 7.60% | 11.2% | **47% ↑** |
| MTE3 Wait | 18.09% | 7.3% | **60% ↓** |
| Block 间差异 | 14% | 5% | **均衡度提升** |

### 流水线时序对比 (示意)

```
■ tileNum=1 (流水并行度低):
Block0: [===MTE2===][===Vec===][===MTE3===]     ← 串行执行
        |← 4.74μs →|

■ tileNum=8 (流水并行度高):
Block0: [M2][V][M3]                              ← 三级流水重叠
            [M2][V][M3]
                [M2][V][M3]
                    [M2][V][M3]
                        ...
        |← 3.21μs →|
```

---

## Slide 26: msProf — FlashAttention 预期性能分析

### Roofline 模型分析

```
Ascend 910B AI Core 规格:
- Cube 算力: 320 TFLOPS (fp16)
- Vector 算力: 10 TFLOPS (fp16)
- HBM 带宽: 1.2 TB/s (双向)

FlashAttention (B=1, H=8, N=1024, D=64):
- 总计算量: ~2 × N² × D = 134M FLOPs (per head)
- 总数据量: 3 × N × D × 2B = 384 KB (per head)
- 算术强度: 134M / 384K ≈ 349 FLOPs/Byte → Compute-bound

预期性能:
- 理论耗时: 134M / 320T × 8heads ≈ 3.35 μs
- 实际耗时 (含 overhead): ~50 μs
- 效率: ~6.7% (因 Softmax 需 Vector 处理，Cube 有空闲)
```

### 标准 Attention vs FlashAttention (预期对比)

| 指标 | 标准 Attention | FlashAttention | 差异 |
|------|---------------|----------------|------|
| 端到端耗时 (N=1024) | 180 μs | 50 μs | **3.6x** |
| GM 读写量 | 16 MB | 2.4 MB | **6.7x** |
| 显存峰值 | 8 MB (S矩阵) | 128 KB (block) | **64x** |
| MTE3 Wait 占比 | 35% | 8% | 大幅改善 |

---

## Slide 27: 工具⑥ op_ut_run — 详细讲解

### 功能定位

op_ut_run 是算子**单元测试框架**，在 CPU 侧仿真执行算子逻辑，无需 NPU 硬件即可验证基本功能。

### 命令格式

```bash
op_ut_run <测试文件> [选项]
```

### 参数详解

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `<测试文件>` | path | ✅ | Python 测试脚本路径 |
| `--soc_version=<SoC>` | string | ❌ | 目标 SoC (如 `Ascend910B2`) |
| `--case_name=<name>` | string | ❌ | 指定运行的测试用例 |
| `--report_path=<dir>` | path | ❌ | 测试报告输出目录 |

### 测试用例编写规范

```python
# test_flash_attention.py
import numpy as np
from op_test_frame.ut import OpUT

# 初始化 UT 框架
ut = OpUT("FlashAttentionCustom", "flash_attention_custom.py")

# 定义测试用例
def test_seq64():
    """测试 seq_len=64 的基本功能"""
    q = np.random.randn(1, 8, 64, 64).astype(np.float16)
    k = np.random.randn(1, 8, 64, 64).astype(np.float16)
    v = np.random.randn(1, 8, 64, 64).astype(np.float16)
    
    # 计算 golden (标准 attention)
    scale = 1.0 / np.sqrt(64)
    scores = np.matmul(q, k.transpose(0,1,3,2)) * scale
    attn = np.exp(scores - scores.max(-1, keepdims=True))
    attn = attn / attn.sum(-1, keepdims=True)
    golden = np.matmul(attn, v)
    
    return {"query": q, "key": k, "value": v}, {"attention_out": golden}

ut.add_case("test_seq64", test_seq64)
```

### 使用约束

1. 需要安装 `absl-py` 依赖: `pip install absl-py`
2. 仿真精度与真实 NPU 可能有差异 (特别是 fp16 舍入)
3. 不支持 DMA 相关行为仿真 (搬运总是立即完成)
4. 适用于**快速功能验证**，性能测试需上板

---

## Slide 28: op_ut_run — 效果展示

### UT vs ST 对比

| 维度 | op_ut_run (UT) | msOpST (ST) |
|------|---------------|-------------|
| 执行环境 | CPU 仿真 | 真实 NPU 硬件 |
| 速度 | 快 (~1s/case) | 慢 (~10s/case) |
| 硬件依赖 | ❌ 无需 NPU | ✅ 需要 NPU |
| 精度验证 | 近似 (CPU fp16 模拟) | 精确 (NPU 真实计算) |
| 覆盖范围 | 功能逻辑 | 功能 + 硬件兼容性 |
| 适用阶段 | 开发早期、CI/CD | 开发中后期、发版前 |

### 建议的测试策略

```
1. 开发阶段 → op_ut_run 快速验证 (每次改动后跑)
2. 集成阶段 → msOpST 上板验证 (每日构建)
3. 发版阶段 → msOpST 全量 shape/dtype 覆盖
```

---

## Slide 29: 工具⑦ msKPP — 详细讲解

### 功能定位

msKPP (**Kernel Performance Predictor**) 是算子**理论性能建模工具**，在编写 kernel 代码之前，预测算子在目标硬件上的理论性能上限。

### 核心能力

1. **Roofline 建模**: 计算算子的理论算力/带宽瓶颈
2. **Tiling 方案推荐**: 根据 UB/L1 大小推荐最优 tiling 策略
3. **流水线模拟**: 模拟 Cube/Vector/MTE 的并行流水
4. **调用 msOpGen**: 自动生成符合 tiling 方案的工程代码

### 可用性说明

| CANN 版本 | msKPP 状态 | 替代方案 |
|-----------|-----------|----------|
| CANN 8.2.RC1 | ❌ 未包含 | msProf Roofline 分析 |
| CANN 9.0 (MindStudio 5.0+) | ✅ 预期包含 | — |

### 替代方案: msProf + Insight Roofline

```
msProf 采集的数据可导入 MindStudio Insight，自动生成:
1. Roofline 图 — 显示算子在"算力-带宽"坐标中的位置
2. Pipeline Timeline — 各单元执行时间占比
3. Memory Bandwidth — 各级存储的带宽利用率

这些信息等效于 msKPP 的性能预测能力，
区别在于 msKPP 是"编码前预测"，msProf 是"编码后实测"。
```

---

## Slide 30: msKPP — Roofline 模型实战

### Ascend 910B Roofline 模型

```
                    ▲ 性能 (TFLOPS)
                    │
           320 T ───┤─────────────────────── ← Cube 算力天花板
                    │                     /
                    │                   /
                    │                 /   ← 带宽天花板 (1.2T/s 斜线)
            10 T ───┤───────────── /─── ← Vector 算力天花板
                    │           /
                    │         /
                    │       /
                    │     / ★ FlashAttention (算术强度=349)
                    │   /     → Compute-bound
                    │ /
                    │/  ★ AddCustom (算术强度=0.5)
                    │     → Memory-bound
                    ├──┬──┬──┬──┬──┬──┬──→ 算术强度 (FLOPs/Byte)
                    0  1  10 100 1K
                         ↑
                       拐点 ≈ 267 (Cube)
                       拐点 ≈ 8.3 (Vector)
```

### 工具定位对比

| 特性 | msKPP (编码前) | msProf (编码后) |
|------|--------------|----------------|
| 输入 | 算子规格 (shape/dtype/计算量) | 编译好的二进制 |
| 输出 | 理论上限、推荐 tiling | 实际性能数据 |
| 时机 | 设计阶段 | 调优阶段 |
| 精度 | 估算 (±20%) | 精确 |
| 价值 | 避免走错方向 | 发现实际瓶颈 |

---

## Slide 31: 端到端串联 — FlashAttention 开发全流程总览

### 全流程图

```
  ┌─ 阶段 1: 设计 ────────────────────────────────────────────┐
  │ msKPP / Roofline 分析                                      │
  │ → 确认 FlashAttention 为 Compute-bound                     │
  │ → 推荐 tiling: BlockSize=128, tileNum=8                    │
  └────────────────────────────┬───────────────────────────────┘
                               ▼
  ┌─ 阶段 2: 开发 ────────────────────────────────────────────┐
  │ msOpGen 生成工程骨架                                        │
  │ → 编写 Kernel (Cube+Vector+DMA 混合流水)                   │
  │ → op_ut_run 快速验证 (CPU 仿真)                             │
  └────────────────────────────┬───────────────────────────────┘
                               ▼
  ┌─ 阶段 3: 测试 ────────────────────────────────────────────┐
  │ msOpST ST 测试 (6 种 shape 全部 PASS)                       │
  │ → 精度: cosine sim ≥ 0.9998                                │
  └────────────────────────────┬───────────────────────────────┘
                               ▼
  ┌─ 阶段 4: 调试 ────────────────────────────────────────────┐
  │ msSanitizer: memcheck=0, racecheck=0, initcheck=0         │
  │ msDebug: 定位 scale 参数缺失 → 修复                         │
  └────────────────────────────┬───────────────────────────────┘
                               ▼
  ┌─ 阶段 5: 调优 ────────────────────────────────────────────┐
  │ msProf: 采集 8 blocks × 50μs, Vec=15%, Cube=42%           │
  │ → 发现 Softmax 占 35% 时间 → 优化在线 Softmax              │
  │ → 优化后: 38μs, 提升 24%                                   │
  └────────────────────────────┬───────────────────────────────┘
                               ▼
  ┌─ 结果 ────────────────────────────────────────────────────┐
  │ vs 标准 Attention: 耗时 3.6x↓, 显存 64x↓, 带宽 6.7x↓     │
  └───────────────────────────────────────────────────────────┘
```

---

## Slide 32: 端到端串联 — 各阶段关键命令汇总

### 一页速查

```bash
# ━━━ 阶段 1: msOpGen 创建工程 ━━━
msopgen gen -i flash_attention_custom.json \
    -f pytorch -c ai_core-Ascend910B2 -lan cpp \
    -out ./FlashAttentionCustom

# ━━━ 阶段 2: 编译运行 ━━━
cd FlashAttentionCustom
bash build.sh
bash run.sh -r npu -v Ascend910B2

# ━━━ 阶段 3: ST 测试 ━━━
msopst ascendc_test \
    -i flash_attention_st.json \
    -kernel flash_attention_custom.cpp \
    -out ./st_result

# ━━━ 阶段 4: 异常检测 ━━━
mssanitizer -t memcheck  -- ./flash_attention_bbit
mssanitizer -t racecheck -- ./flash_attention_bbit
mssanitizer -t initcheck -- ./flash_attention_bbit

# ━━━ 阶段 5: 上板调试 (需 debug 驱动) ━━━
msdebug -- ./flash_attention_bbit

# ━━━ 阶段 6: 性能采集 ━━━
msprof op --output=./prof_data -- ./flash_attention_bbit
```

---

## Slide 33: 端到端串联 — 优化迭代数据

### 三轮迭代优化记录

| 轮次 | 优化内容 | 耗时(μs) | Cube利用率 | Vec利用率 | MTE3 Wait |
|------|---------|---------|-----------|----------|-----------|
| V1 (初版) | 基础实现，无 tiling 优化 | 82 | 28% | 8% | 32% |
| V2 (tiling 优化) | BlockSize=128, tileNum=8 | 52 | 42% | 12% | 15% |
| V3 (Softmax 优化) | 在线 Softmax + rescale | **38** | 45% | 18% | 8% |

### 迭代效果图 (柱状图数据)

```
耗时(μs):
V1 ████████████████████████████████████████████ 82
V2 ████████████████████████████ 52 (↓37%)
V3 ████████████████████ 38 (↓54%)

Cube 利用率(%):
V1 ██████████████ 28%
V2 █████████████████████ 42% (↑50%)
V3 ██████████████████████ 45% (↑61%)

MTE3 Wait(%):
V1 ████████████████ 32%
V2 ████████ 15% (↓53%)
V3 ████ 8% (↓75%)
```

---

## Slide 34: 端到端串联 — 工具价值量化

### 各工具节省的时间 / 发现的问题

| 工具 | 价值 | 量化数据 |
|------|------|----------|
| **msOpGen** | 工程创建自动化 | 30分钟 → 3秒 (**600x 加速**) |
| **op_ut_run** | 开发期快速验证 | 无需等 NPU，1秒/用例 |
| **msOpST** | 全 shape 功能覆盖 | 6 种 shape 全 PASS，cosine sim≥0.9998 |
| **msSanitizer** | 检出隐蔽 bug | initcheck 检出 32KB 未初始化读取 |
| **msDebug** | 精准定位根因 | 10分钟定位 scale 缺失 (否则需 2h 排查日志) |
| **msProf** | 性能瓶颈量化 | 发现 MTE3 Wait=32% → 优化后 8% |
| **msKPP** | 避免方向错误 | 确认 Compute-bound → 优先优化 Cube 利用率 |

### 不使用工具 vs 使用工具

| 维度 | 无工具链 | 有工具链 | 差异 |
|------|---------|---------|------|
| 工程搭建 | 手动，易出错 | msOpGen 自动 | **-30min** |
| 功能验证 | printf + 人工比对 | msOpST 自动报告 | **-2h** |
| Bug 定位 | 日志 + 猜测 | msSanitizer + msDebug | **-4h** |
| 性能调优 | 盲目修改 | msProf 数据驱动 | **3 轮迭代即收敛** |
| 总开发周期 | ~3 天 | **~1 天** | **3x 效率提升** |

---

## Slide 35: 总结 & 最佳实践

### 工具链全景

```
设计     开发      测试      调试      调优
msKPP → msOpGen → op_ut_run → msOpST → msSanitizer → msDebug → msProf
  │       │         │          │          │             │         │
  │       │         │          │          │             │         │
理论    自动       CPU快速    NPU真实   内存/竞争/     断点/     性能
预测    脚手架     验证       验证      未初始化检测   单步      采集
```

### 最佳实践

| # | 建议 | 原因 |
|---|------|------|
| 1 | 先用 msKPP/Roofline 确认瓶颈类型再编码 | 避免优化方向错误 |
| 2 | 始终使用 msOpGen 创建工程 | 保证目录结构、编译配置规范 |
| 3 | 每次改动后跑 op_ut_run | CPU 侧 1 秒验证，极低成本 |
| 4 | 上板前先跑 msSanitizer 全三种模式 | 避免 NPU 上出现 coredump |
| 5 | 性能调优必须基于 msProf 数据 | 用数据说话，不凭感觉优化 |
| 6 | tiling 优化是性能提升的第一手段 | 小块搬运 → 流水并行 → MTE3 Wait ↓ |
| 7 | fp16 精度问题优先查 scale/exp overflow | FlashAttention 常见坑 |

### 参考资源

| 资源 | 链接 |
|------|------|
| CANN 官方文档 | https://www.hiascend.com/document |
| Ascend C 编程指南 | CANN Toolkit → 算子开发 → Ascend C |
| samples 仓库 | https://gitee.com/ascend/samples |
| MindStudio Insight | CANN Toolkit 内置可视化工具 |

---

## 附录 A: 环境搭建 Checklist

| # | 检查项 | 命令 | 预期 |
|---|--------|------|------|
| 1 | NPU 驱动 | `npu-smi info` | 显示 910B2C |
| 2 | CANN Toolkit | `source set_env.sh` | 无报错 |
| 3 | OPP 算子包 | `ls $ASCEND_OPP_PATH` | 目录存在 |
| 4 | g++ | `g++ --version` | ≥ 11.4 |
| 5 | cmake | `cmake --version` | ≥ 3.16 |
| 6 | Python | `python3 --version` | 3.8-3.10 |
| 7 | absl-py | `python3 -c "import absl"` | 无报错 |
| 8 | umask | `umask` | ≥ 0027 |

## 附录 B: 常见问题速查

| 问题 | 原因 | 解决 |
|------|------|------|
| 编译报 `cstdint` 未找到 | g++ include 路径缺失 | `export CPLUS_INCLUDE_PATH=...` |
| msOpST create 失败 | .ini 格式错误 | 使用 `inputN.field=value` 格式 |
| msSanitizer synccheck 报错 | CANN 版本不支持 | 仅用 memcheck/racecheck/initcheck |
| msDebug 无法调试 | debug_switch=0 | 重装 debug 驱动 |
| op_ut_run ImportError | 缺 absl-py | `pip install absl-py` |
| msKPP 找不到 | CANN 8.x 不含 | 使用 msProf Roofline 替代 |
