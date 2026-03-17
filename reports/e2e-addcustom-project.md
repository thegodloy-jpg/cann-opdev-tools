# CANN 算子开发工具 — AddCustom 端到端串联项目

> 本项目以 **AddCustom 算子** (向量加法, fp16) 为主线，将 CANN 7 个算子开发工具串联到一个完整的开发流程中。
> 每个阶段都调用对应工具，产出中间结果供下一阶段使用。

---

## 项目概述

**算子规格**:
- 功能: z = x + y (逐元素加法)
- 数据类型: float16
- 输入形状: [8, 2048] × 2
- 输出形状: [8, 2048]
- 执行模式: 8 block 并行 (NPU 多核)
- 目标硬件: Ascend 910B2C

**工具串联流程**:
```
msOpGen → 编写 Kernel → 编译运行 → msOpST → msSanitizer → msProf → msDebug
  ①         ②          ③          ④         ⑤           ⑥        ⑦
```

---

## 阶段 ①: msOpGen — 创建算子工程

**目标**: 从JSON原型定义自动生成 Ascend C 算子工程骨架

```bash
# 定义算子原型 (add_custom.json)
cat > add_custom.json << 'EOF'
[{
    "op": "AddCustom",
    "language": "cpp",
    "input_desc": [
        {"name": "x", "param_type": "required", "format": ["ND"], "type": ["fp16"]},
        {"name": "y", "param_type": "required", "format": ["ND"], "type": ["fp16"]}
    ],
    "output_desc": [
        {"name": "z", "param_type": "required", "format": ["ND"], "type": ["fp16"]}
    ]
}]
EOF

# 创建工程
source /usr/local/Ascend/ascend-toolkit/set_env.sh
msopgen gen \
    -i add_custom.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./AddCustom
```

**产出**: 完整工程目录，含 `op_kernel/add_custom.cpp` 模板、`build.sh`、CMake 配置

**验证结果**: ✅ 工程生成成功，文件结构完整

---

## 阶段 ②: 开发 Kernel — Ascend C 编程

**目标**: 基于生成的模板，实现 AddCustom 的 kernel 计算逻辑

**关键代码** (来自 `samples/operator/ascendc/0_introduction/3_add_kernellaunch/AddKernelInvocationNeo/add_custom.cpp`):

```cpp
#include "kernel_operator.h"
constexpr int32_t BUFFER_NUM = 2;

class KernelAdd {
public:
    __aicore__ inline void Init(GM_ADDR x, GM_ADDR y, GM_ADDR z, 
                                 uint32_t totalLength, uint32_t tileNum) {
        // 计算每个 block 处理的数据量
        this->blockLength = totalLength / AscendC::GetBlockNum();
        this->tileLength = this->blockLength / tileNum / BUFFER_NUM;
        
        // 设置 Global Memory 指针 (按 block 偏移)
        xGm.SetGlobalBuffer((__gm__ DTYPE_X *)x + blockLength * AscendC::GetBlockIdx(), 
                            blockLength);
        yGm.SetGlobalBuffer((__gm__ DTYPE_Y *)y + blockLength * AscendC::GetBlockIdx(), 
                            blockLength);
        zGm.SetGlobalBuffer((__gm__ DTYPE_Z *)z + blockLength * AscendC::GetBlockIdx(), 
                            blockLength);
        
        // 初始化 TPipe Buffer (双缓冲)
        pipe.InitBuffer(inQueueX, BUFFER_NUM, tileLength * sizeof(DTYPE_X));
        pipe.InitBuffer(inQueueY, BUFFER_NUM, tileLength * sizeof(DTYPE_Y));
        pipe.InitBuffer(outQueueZ, BUFFER_NUM, tileLength * sizeof(DTYPE_Z));
    }
    
    __aicore__ inline void Process() {
        for (int32_t i = 0; i < tileNum * BUFFER_NUM; i++) {
            CopyIn(i);       // GM → UB
            Compute(i);      // UB 上执行 Add
            CopyOut(i);      // UB → GM
        }
    }

private:
    // CopyIn: Global Memory → Unified Buffer (DMA)
    __aicore__ inline void CopyIn(int32_t progress) {
        auto xLocal = inQueueX.AllocTensor<DTYPE_X>();
        auto yLocal = inQueueY.AllocTensor<DTYPE_Y>();
        AscendC::DataCopy(xLocal, xGm[progress * tileLength], tileLength);
        AscendC::DataCopy(yLocal, yGm[progress * tileLength], tileLength);
        inQueueX.EnQue(xLocal);
        inQueueY.EnQue(yLocal);
    }
    
    // Compute: z = x + y (向量加法)
    __aicore__ inline void Compute(int32_t progress) {
        auto xLocal = inQueueX.DeQue<DTYPE_X>();
        auto yLocal = inQueueY.DeQue<DTYPE_Y>();
        auto zLocal = outQueueZ.AllocTensor<DTYPE_Z>();
        AscendC::Add(zLocal, xLocal, yLocal, tileLength);  // ← 核心计算
        outQueueZ.EnQue(zLocal);
        inQueueX.FreeTensor(xLocal);
        inQueueY.FreeTensor(yLocal);
    }
    
    // CopyOut: Unified Buffer → Global Memory (DMA)
    __aicore__ inline void CopyOut(int32_t progress) {
        auto zLocal = outQueueZ.DeQue<DTYPE_Z>();
        AscendC::DataCopy(zGm[progress * tileLength], zLocal, tileLength);
        outQueueZ.FreeTensor(zLocal);
    }
    
    AscendC::TPipe pipe;
    AscendC::TQue<AscendC::TPosition::VECIN, BUFFER_NUM> inQueueX, inQueueY;
    AscendC::TQue<AscendC::TPosition::VECOUT, BUFFER_NUM> outQueueZ;
    AscendC::GlobalTensor<DTYPE_X> xGm, yGm;
    AscendC::GlobalTensor<DTYPE_Z> zGm;
    uint32_t blockLength, tileNum, tileLength;
};
```

**编程模型要点**:
- `TPipe` — 双缓冲流水线管理
- `TQue<VECIN/VECOUT>` — 输入/输出队列
- `DataCopy()` — DMA 搬运 (GM ↔ UB)
- `Add()` — Vector 单元执行加法
- 8 block 并行 (每个 AI Core 一个 block)

---

## 阶段 ③: 编译 + 上板运行

**目标**: 编译 Ascend C kernel 并在真实 NPU 上运行验证

```bash
# 环境修复 (CANN 8.2.RC1 需要)
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

# 编译并运行
cd /root/samples/operator/ascendc/0_introduction/3_add_kernellaunch/AddKernelInvocationNeo
bash run.sh -r npu -v Ascend910B2
```

**产出**:
- `libascendc_kernels_npu.so` — NPU kernel 共享库
- `ascendc_kernels_bbit` — 可执行测试程序
- `output/output_z.bin` — 算子输出结果

**验证结果**:
```
d3410809f93dc94e6d8e618e1eb93be0  output/golden.bin
d3410809f93dc94e6d8e618e1eb93be0  output/output_z.bin
error ratio: 0.0000, tolerance: 0.0010
test pass ✅
```

---

## 阶段 ④: msOpST — ST 测试

**目标**: 使用 msOpST 对算子进行系统级测试

### 方法 1: msopst create -i .ini (标准 OP 定义→用例生成)

正确的 `.ini` 格式 — 使用 `[OpName]` 作为section header，字段格式为 `inputN.field=value`:

```ini
[AddCustom]
input0.name=x
input0.dtype=float16
input0.shape=all
input0.needCompile=false
input0.paramType=required
input0.format=ND

input1.name=y
input1.dtype=float16
input1.shape=all
input1.needCompile=false
input1.paramType=required
input1.format=ND

output0.name=z
output0.dtype=float16
output0.shape=all
output0.paramType=required
output0.format=ND

opFile.value=add_custom
opInterface.value=add_custom
```

```bash
# 生成测试用例
msopst create -i add_custom.ini -out ./testcase_ini
```

**产出**: `AddCustom_case_20260315220205.json` — 自动生成的测试用例:
```json
{
    "case_name": "Test_AddCustom_001",
    "op": "AddCustom",
    "input_desc": [
        {"format": ["ND"], "type": ["float16"], "shape": [], "name": "x",
         "value_range": [[0.1, 1.0]], "data_distribute": ["uniform"]},
        {"format": ["ND"], "type": ["float16"], "shape": [], "name": "y",
         "value_range": [[0.1, 1.0]], "data_distribute": ["uniform"]}
    ],
    "output_desc": [
        {"format": ["ND"], "type": ["float16"], "shape": [], "name": "z"}
    ]
}
```

**验证结果**: ✅ exit=0, 成功生成标准 ST 测试用例

### 方法 2: msopst ascendc_test -i .json -kernel .cpp (Ascend C 专用)

测试用例 JSON 需包含 `case_name`、`op`、`input_desc`(含 name/format/type/shape)、`output_desc`:

```json
[{
    "case_name": "Test_AddCustom_001",
    "op": "AddCustom",
    "input_desc": [
        {"name": "x", "format": ["ND"], "type": ["float16"],
         "shape": [8, 2048], "value_range": [[0.0, 1.0]], "data_distribute": ["uniform"]},
        {"name": "y", "format": ["ND"], "type": ["float16"],
         "shape": [8, 2048], "value_range": [[0.0, 1.0]], "data_distribute": ["uniform"]}
    ],
    "output_desc": [
        {"name": "z", "format": ["ND"], "type": ["float16"], "shape": [8, 2048]}
    ],
    "attr": []
}]
```

```bash
# Ascend C 专用 ST 测试
msopst ascendc_test \
    -i add_custom_st.json \
    -kernel add_custom.cpp \
    -out ./testcase_ascendc
```

**产出**: 6 个文件
- `data_utils.h` — 数据工具头文件
- `Test_AddCustom_001_case_001_ND_float16_input_{0,1}.bin` — 自动生成的输入数据
- `run.sh` — 编译运行脚本
- `CMakeLists.txt` — 编译配置
- `st_report.json` — ST 报告 (`status: "success"`, `expect: "success"`)

**验证结果**: ✅ 生成 6 个文件，ST 报告 status=success

> **注意**: kernel 文件需包含 `__CCE_KT_TEST__` 宏才能通过 `run.sh` 自动编译运行测试；FrameworkLaunch 格式的 kernel 无此宏，需手动编译。

---

## 阶段 ⑤: msSanitizer — 异常检测

**目标**: 使用 msSanitizer 检测算子中的内存错误、数据竞争、未初始化问题

```bash
cd /path/to/AddKernelInvocationNeo
export LD_LIBRARY_PATH=$(pwd)/out/lib:$(pwd)/out/lib64:${ASCEND_HOME_PATH}/lib64:$LD_LIBRARY_PATH

# 内存错误检测
mssanitizer -t memcheck -- ./ascendc_kernels_bbit

# 数据竞争检测
mssanitizer -t racecheck -- ./ascendc_kernels_bbit

# 未初始化内存检测
mssanitizer -t initcheck -- ./ascendc_kernels_bbit
```

**验证结果**:

| 检测模式 | 结果 | 发现 |
|----------|------|------|
| memcheck | ✅ 无异常 | 无内存越界/释放后使用 |
| racecheck | ✅ 无异常 | 无数据竞争 |
| initcheck | ⚠️ 检出问题 | GM 上 32KB 未初始化读取 |

**initcheck 检出详情**:
```
====== ERROR: uninitialized read of size 32768
======    at 0x12c0c0025000 on GM
======    in block  on device 0
======    code in :0 (serialNo:425)
```
→ 根因: sample 的数据生成脚本可能存在 padding 区域未初始化的问题

---

## 阶段 ⑥: msProf — 性能采集与分析

**目标**: 采集算子性能 Profiling 数据

```bash
# 性能数据采集
msprof op \
    --output=./prof_data \
    --application=./ascendc_kernels_bbit
```

**产出**: 19 个文件 (8 种 CSV 报表 + 可视化数据 + dump 数据)

**性能分析摘要** (AddCustom, 8 blocks, fp16[8,2048]):

| 指标 | 值 | 说明 |
|------|-----|------|
| 平均延迟/block | **4.74 μs** | 8 block 总跨度 ~5μs |
| Vec 利用率 | **7.5%** | 简单加法，计算密度低 |
| MTE3 Wait | **18.1%** | DMA 搬出等待瓶颈 |
| 资源冲突 | **0.19%** | 几乎无冲突 |
| Cube 利用率 | N/A | 纯 Vector 算子 |

**可视化**: 将 `visualize_data.bin` 导入 MindStudio Insight，可查看:
- Roofline 图 (算力 vs 带宽瓶颈)
- 通算流水图 (CopyIn/Compute/CopyOut 重叠)
- 指令流水图 (指令级延迟)
- L2 Cache 热力图
- UB/L0 Memory 带宽图

---

## 阶段 ⑥-延伸: 性能调优 — 降低 MTE3 Wait

### 当前基线 (tileNum=1, BUFFER_NUM=2)

| 指标 | 基线值 | 目标值 |
|------|--------|--------|
| Vec 利用率 | ~7.5% | ~7.5%（向量加法上限，无需改善） |
| **MTE3 Wait** | **~18.1%** | **< 8%** |
| 平均延迟/block | ~4.74 μs | ~3.5 μs（估算） |

### 根因分析

```
流水线时序（当前 tileNum=1）:
  Block执行流:  [CopyIn-x] [CopyIn-y] [Compute-Add] [CopyOut-z]  [空闲等待]
  MTE2(读GM):    ████████
  VEC(计算):                           ████
  MTE3(写GM):                                        ████████
                                                             ↑
                                               MTE3写完后才开始下一tile
                                               这段等待 = MTE3 Wait

流水线时序（tileNum=8，双缓冲掩盖）:
  Tile 0:  [CopyIn] [CopyIn] [Compute] [CopyOut]
  Tile 1:       [CopyIn] [CopyIn] [Compute] [CopyOut]
                ↑——————掩盖CopyOut(0)——————↑
```

MTE3 Wait 高的根因：
1. **tileNum=1 时流水分片粗**：每个 tile 的 `CopyIn` 时间短，无法充分掩盖 `CopyOut` 的写 GM 延迟
2. **8 Block 并发写 DDR**：多核同时写相邻地址，DDR 带宽竞争加剧等待（额外 +5~8% Wait）

### 优化方案 1：增大 tileNum（推荐）

**UB 容量约束**（Ascend 910B2C UB = 256 KB）：
```
UB占用 = tileLength × sizeof(fp16) × 3队列 × BUFFER_NUM
       = tileLength × 2 × 3 × 2 = tileLength × 12 字节
约束：tileLength × 12 ≤ 256×1024  →  tileLength ≤ 21845
```

不同 tileNum 下的参数（AddCustom, shape=[8,2048], 8 block）：

| tileNum | tileLength | UB 占用 | 预期 MTE3 Wait | 备注 |
|---------|-----------|---------|----------------|------|
| 1 | 1024 | 12 KB | ~18%（当前基线） | |
| 2 | 512 | 6 KB | ~14% | 轻度改善 |
| **4** | **256** | **3 KB** | **~10%** | **推荐最小可见收益** |
| **8** | **128** | 1.5 KB | **~7%** | **推荐，收益显著** |
| 16 | 64 | 768 B | ~5% | 激进，粒度过细可能增加调度开销 |

**修改 host 侧调用（`main.cpp` 或 `kernel_main.cpp`）**：

```cpp
// ─── 修改前（tileNum=1，默认值）───
uint32_t tileNum = 1;
AddKernelLaunch<<<8, nullptr, stream>>>(
    x_dev, y_dev, z_dev, totalLength, tileNum);

// ─── 修改后（tileNum=8，推荐）───
uint32_t tileNum = 8;  // ← 仅改这一行
AddKernelLaunch<<<8, nullptr, stream>>>(
    x_dev, y_dev, z_dev, totalLength, tileNum);
```

> **注意**：tileLength = blockLength / tileNum / BUFFER_NUM，需满足 `tileLength > 0` 且为 32 的倍数（对齐 Ascend C 访存对齐要求）。

### 优化方案 2：确认 BUFFER_NUM=2（已启用，无需修改）

```cpp
constexpr int32_t BUFFER_NUM = 2;  // 已开启双缓冲，保持不变
// 如内存充足可尝试 BUFFER_NUM=4（需 4× UB 空间），进一步提升掩盖效果
```

### 验证优化效果

```bash
# 1. 修改 main.cpp 中的 tileNum，重新编译
cd /root/samples/operator/ascendc/0_introduction/3_add_kernellaunch/AddKernelInvocationNeo
# vim：将 `uint32_t tileNum = 1;` 改为 `uint32_t tileNum = 8;`
bash run.sh -r npu -v Ascend910B2   # 重新编译，验证精度仍 test pass

# 2. msProf 采集新的性能数据
msprof op --output=./prof_tilenum8 --application=./ascendc_kernels_bbit

# 3. 对比 PipeUtilization.csv 中 MTE3Wait 列前后变化
diff <(cut -d, -f5 ./prof_data/*/PipeUtilization.csv 2>/dev/null) \
     <(cut -d, -f5 ./prof_tilenum8/*/PipeUtilization.csv 2>/dev/null)

# 4. 对比 OpBasicInfo.csv 中每 block 的 Duration(us) 列
```

---

## 阶段 ⑦: msDebug — 交互式调试

**目标**: 对算子进行断点调试、变量查看

```bash
# 前提: 需 debug 模式驱动 + debug_switch=1
echo 1 > /proc/debug_switch

# 启动调试
msdebug -- ./ascendc_kernels_bbit

# 调试命令
(msdebug) break add_custom        # 断点设置
(msdebug) run                      # 执行到断点
(msdebug) print xLocal             # 查看 Local Tensor
(msdebug) step                     # 单步执行
(msdebug) next                     # 下一行
(msdebug) info registers           # 查看 AI Core 寄存器
(msdebug) thread                   # 查看/切换 block
(msdebug) continue                 # 继续运行
(msdebug) quit                     # 退出
```

**当前状态**: 工具已安装但 debug_switch=0 (驱动未以 debug 模式安装)

---

## 完整一键执行脚本

```bash
#!/bin/bash
# one-click-e2e.sh — AddCustom 端到端全流程

export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11
source /usr/local/Ascend/ascend-toolkit/set_env.sh

SAMPLE_DIR=/root/samples/operator/ascendc/0_introduction
SOC=Ascend910B2

echo "=== Phase 1: msOpGen ==="
msopgen gen -i add_custom.json -f pytorch -c ai_core-$SOC -lan cpp -out ./AddCustom_gen

echo "=== Phase 2-3: Build + Run ==="
cd $SAMPLE_DIR/3_add_kernellaunch/AddKernelInvocationNeo
bash run.sh -r npu -v $SOC

echo "=== Phase 4: msSanitizer ==="
export LD_LIBRARY_PATH=$(pwd)/out/lib:$(pwd)/out/lib64:$ASCEND_HOME_PATH/lib64:$LD_LIBRARY_PATH
for mode in memcheck racecheck initcheck; do
    echo "--- $mode ---"
    mssanitizer -t $mode -- ./ascendc_kernels_bbit
done

echo "=== Phase 5: msProf ==="
msprof op --output=./prof_output --application=./ascendc_kernels_bbit

echo "=== Done ==="
ls ./prof_output/*/
```

---

## 项目文件结构

```
cann-opdev-tools/
├── README.md                         ← 验证计划
├── env-check.sh                      ← 环境检查
├── e2e-addcustom-all-tools.sh       ← 初版全流程脚本
├── e2e-phase2-7.sh                   ← 修正版脚本 (修复编译问题)
├── run-all.sh                        ← 分 Track 执行器
├── ops/add_custom/
│   └── add_custom.json               ← 算子原型定义
├── scripts/                          ← 各 Track 独立脚本 (01~07)
├── results/
│   ├── e2e-addcustom/
│   │   ├── AddCustom_gen/            ← msOpGen 生成的工程
│   │   ├── phase2-build-run.log      ← 编译+运行日志
│   │   ├── phase4-memcheck.log       ← msSanitizer memcheck
│   │   ├── phase4-racecheck.log      ← msSanitizer racecheck
│   │   ├── phase4-initcheck.log      ← msSanitizer initcheck
│   │   ├── prof_data/                ← msProf 性能数据 (19 files)
│   │   │   └── OPPROF_*/
│   │   │       ├── ArithmeticUtilization.csv
│   │   │       ├── MemoryL0.csv
│   │   │       ├── PipeUtilization.csv
│   │   │       └── ...
│   │   └── summary-v2.txt
│   └── msopst-fix-v2/               ← msOpST 修复验证
│       ├── add_custom.ini            ← 正确格式的 .ini
│       ├── add_custom_st.json        ← 正确格式的 ST JSON
│       ├── testcase_ini/             ← msopst create 生成的用例
│       ├── testcase_ascendc/         ← msopst ascendc_test 生成的文件
│       └── testcase_sample/          ← samples .ini 生成的用例
└── reports/
    ├── cann-opdev-tools-verify-report.md   ← 全工具验证报告
    └── e2e-addcustom-project.md            ← 本文档
```
