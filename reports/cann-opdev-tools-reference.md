# CANN 算子开发工具链完整参考手册

> **目标硬件**: Ascend 910B2C × 16 | **CANN 版本**: 8.2.RC1 | **编程语言**: Ascend C (C++ DSL)
> **定位**: 工具链详细使用参考 + 数据驱动效果展示 + Flash Attention 大项目实战规划

---

## 目录

1. [工具链总览与关系图](#一工具链总览与关系图)
2. [msOpGen — 算子工程创建](#二msopgen--算子工程创建)
3. [msOpST — 系统测试](#三msopst--系统测试)
4. [msSanitizer — 运行时异常检测](#四mssanitizer--运行时异常检测)
5. [msProf — 性能采集分析](#五msprof--性能采集分析)
6. [msDebug — 交互式调试](#六msdebug--交互式调试)
7. [op_ut_run — 单元测试](#七op_ut_run--单元测试)
8. [效果展示：数据与对比实验](#八效果展示数据与对比实验)
9. [大项目规划：Flash Attention 优化](#九大项目规划flash-attention-优化)

---

## 一、工具链总览与关系图

```
                         ┌─────────────────────────────────┐
                         │  算子原型定义 (add_custom.json)  │
                         └────────────────┬────────────────┘
                                          │
                                    ① msOpGen
                                          │ 生成工程骨架
                                          ▼
                         ┌─────────────────────────────────┐
                         │  Ascend C kernel 开发            │
                         │  (add_custom.cpp, CMakeLists)   │
                         └────────────────┬────────────────┘
                                          │
                               ② bisheng 编译 + NPU上板
                                          │ error=0.0000 ✅
                                          ▼
              ┌───────────────────────────┼───────────────────────────┐
              │                           │                           │
         ③ msOpST                  ④ msSanitizer              ⑤ msProf
      ST 测试用例生成              内存/竞争/初始化检测        性能数据采集
      create -i .ini               memcheck ✅                19个CSV文件
      ascendc_test ✅              racecheck ✅               Roofline数据
      report: success              initcheck ⚠️ 检出32KB      4.74μs/block
              │                           │                           │
              └───────────────────────────┼───────────────────────────┘
                                          │
                          ⑥ msDebug (需 debug 驱动)
                          ⑦ op_ut_run (需 absl-py, 已修复)
```

**各工具职责一览**:

| 工具 | 阶段 | 核心能力 | 触发场景 |
|------|------|---------|---------|
| **msOpGen** | 设计 | JSON → 工程骨架 | 新建算子 |
| **msOpST** | 测试 | 生成/执行 ST 用例 | 精度回归 |
| **msSanitizer** | 调试 | 内存/竞争/初始化错误检测 | 偶现崩溃/错误输出 |
| **msProf** | 优化 | 多维度性能数据采集 | 性能调优 |
| **msDebug** | 调试 | 断点/单步/变量查看 | 逻辑错误定位 |
| **op_ut_run** | 测试 | 算子 UT 框架 | CI/CD 自动化 |

---

## 二、msOpGen — 算子工程创建

### 2.1 命令语法

```bash
msopgen <子命令> [选项]

子命令:
  gen        根据 JSON 原型生成算子工程
  compile    编译已生成的算子工程
  sim        仿真模式运行 (不需要真实 NPU)
  mi         Machine Intelligence 相关操作
```

#### `msopgen gen` 完整参数

| 参数 | 必选 | 取值范围 | 说明 |
|------|------|---------|------|
| `-i INPUT_FILE` | ✅ | `*.json` | 算子原型定义文件路径 |
| `-f FRAMEWORK` | ✅ | `pytorch` \| `tensorflow` \| `mindspore` \| `onnx` | 目标框架，影响生成的 CMakeLists 和接口文件 |
| `-c SOC_VERSION` | ✅ | `ai_core-Ascend910B2` \| `ai_core-Ascend310B` 等 | 目标 SoC 型号，影响编译宏和 intrinsic 选择 |
| `-lan LANGUAGE` | ✅ | `cpp` \| `tik` | 编程语言：`cpp` = Ascend C，`tik` = TIK (旧版) |
| `-out OUTPUT_DIR` | 可选 | 任意目录 | 输出目录，默认当前目录下以算子名命名的子目录 |
| `-v` | 可选 | — | 详细日志输出 |

#### 算子 JSON 原型字段说明

```json
[{
    "op": "AddCustom",               // 算子名，PascalCase，全局唯一
    "language": "cpp",               // "cpp" (Ascend C) 或 "tik"
    "input_desc": [                  // 输入描述列表 (顺序即参数顺序)
        {
            "name": "x",             // 输入名，小写，对应 kernel 函数参数名
            "param_type": "required",// "required"|"optional"|"dynamic"
            "format": ["ND"],        // 支持的数据排布: ND|NCHW|NHWC|FRACTAL_NZ 等
            "type": ["fp16"]         // 支持的数据类型: fp16|fp32|int8|int32|bfloat16 等
        }
    ],
    "output_desc": [...],            // 输出描述，字段同 input_desc
    "attr": [                        // 可选属性列表
        {
            "name": "axis",
            "type": "int",           // int|float|bool|str|list_int|list_float
            "default_value": "0",
            "param_type": "optional"
        }
    ]
}]
```

**`param_type` 约束**:
- `required`: 必须传入，不可省略
- `optional`: 可省略，省略时用 `default_value`
- `dynamic`: 动态数量（如 Concat 的多路输入）

**`format` 约束**:
- `ND`: 无格式限制（最常用），允许任意维度
- `NCHW/NHWC`: 4D 图像格式
- `FRACTAL_NZ`: 昇腾私有的 16x16 分块格式，用于矩阵乘加速
- 同一张量可同时支持多个 format: `["ND", "FRACTAL_NZ"]`

**`type` 约束**:
- 910B2C 向量单元支持: `fp16`, `fp32`, `int8`, `int16`, `int32`, `uint8`
- 910B2C 矩阵单元支持: `fp16→fp32`, `int8→int32`, `bfloat16→fp32`
- 910B4 额外支持: `bfloat16`, `fp8`

### 2.2 生成工程结构说明

```
AddCustom_gen/
├── build.sh                          ← 一键编译脚本 (调用 cmake + make)
├── cmake/
│   └── util/
│       ├── ascendc_ops_config.py     ← 自动生成 kernel 注册配置
│       └── ...
├── framework/
│   ├── CMakeLists.txt                ← 框架层编译配置 (生成 .so)
│   └── add_custom_plugin.cpp         ← PyTorch/ONNX 算子注册插件
├── op_kernel/
│   ├── add_custom.cpp                ← ⭐ Ascend C kernel (填充核心逻辑)
│   └── CMakeLists.txt                ← kernel 编译配置 (bishop 编译器)
└── scripts/
    ├── install.sh                    ← 部署到 OPP 包
    └── upgrade.sh                    ← 升级 OPP 包
```

**需要修改的文件**: 仅 `op_kernel/add_custom.cpp`（填充 Init/Process 逻辑）

### 2.3 使用约束

1. **SoC 版本必须精确**: `-c ai_core-Ascend910B2` 与 `-c ai_core-Ascend910B3` 生成的 intrinsic 不同
2. **一个 JSON 可定义多个算子**: 顶层数组支持多个 `{}` 对象
3. **算子名命名规则**: 必须 PascalCase，不含空格，与 Python 侧注册名一致
4. **生成后不可重命名工程目录**: CMakeLists 中硬编码了相对路径

---

## 三、msOpST — 系统测试

### 3.1 子命令总览

```bash
msopst <子命令> [选项]

子命令:
  create          从 .ini 算子定义文件生成测试用例 JSON
  run             运行已有测试用例 (需算子已注册到 OPP)
  ascendc_test    Ascend C 专用: 从 JSON + kernel .cpp 直接测试
  mi              MI 模式测试
```

### 3.2 `msopst create` — 测试用例生成

```bash
msopst create -i <ini文件> -out <输出目录>
```

| 参数 | 必选 | 说明 |
|------|------|------|
| `-i INI_FILE` | ✅ | 算子定义 `.ini` 文件 |
| `-out OUTPUT_DIR` | 可选 | 输出目录（默认当前目录） |

#### `.ini` 文件格式（完整字段说明）

```ini
[AddCustom]                      ; ← Section 名 = 算子名 (必须精确匹配)

; ── 输入 ──────────────────────────────────────────
input0.name=x                    ; 输入名，与算子定义一致
input0.dtype=float16             ; 数据类型: float16|float32|int8|int32|bfloat16
input0.shape=all                 ; 形状: "all"=任意形状 | "[8,2048]"=固定形状
input0.needCompile=false         ; true=需要编译特化版本, false=通用版本
input0.paramType=required        ; required|optional
input0.format=ND                 ; 数据排布格式

input1.name=y                    ; 第二个输入 (input0, input1, input2 顺序)
input1.dtype=float16
input1.shape=all
input1.needCompile=false
input1.paramType=required
input1.format=ND

; ── 输出 ──────────────────────────────────────────
output0.name=z
output0.dtype=float16
output0.shape=all
output0.paramType=required
output0.format=ND

; ── 算子文件 ──────────────────────────────────────
opFile.value=add_custom          ; kernel 函数入口文件名 (不含 .cpp)
opInterface.value=add_custom     ; kernel 函数名 (入口函数)
```

**⚠️ 常见格式错误**:

| 错误写法 | 正确写法 | 原因 |
|---------|---------|------|
| `AddCustom.input0.name=x` | `input0.name=x` | Section 内字段不加算子名前缀 |
| `[add_custom]` | `[AddCustom]` | Section 名大小写必须与注册名一致 |
| `input0.shape=[8,2048]` | `input0.shape=8,2048` 或 `all` | 不加方括号 |

**输出**：生成 `<AlgName>_case_<timestamp>.json`，格式与 `ascendc_test` 的输入 JSON 兼容

### 3.3 `msopst ascendc_test` — Ascend C 直接测试

```bash
msopst ascendc_test \
    -i <测试用例JSON> \
    -kernel <kernel文件.cpp> \
    -out <输出目录>
```

| 参数 | 必选 | 说明 |
|------|------|------|
| `-i JSON_FILE` | ✅ | 测试用例描述 JSON（见格式） |
| `-kernel CPP_FILE` | ✅ | Ascend C kernel 源文件 |
| `-out OUTPUT_DIR` | 可选 | 输出目录 |
| `-soc SOC` | 可选 | SoC 型号（默认从环境变量） |

#### 测试用例 JSON 完整字段说明

```json
[{
    "case_name": "Test_AddCustom_001",    // 用例名，用于日志和报告标题
    "op": "AddCustom",                    // 算子名 (必须与 kernel 函数匹配)
    "input_desc": [
        {
            "name": "x",                  // 输入名
            "format": ["ND"],             // 数据排布 (列表)
            "type": ["float16"],          // 数据类型 (列表，支持多精度测试)
            "shape": [8, 2048],           // 张量形状 (整数列表)
            "value_range": [[0.0, 1.0]], // 随机数生成范围 [[min, max]]
            "data_distribute": ["uniform"]// 分布: "uniform"|"normal"|"all"
        }
    ],
    "output_desc": [
        {
            "name": "z",
            "format": ["ND"],
            "type": ["float16"],
            "shape": [8, 2048]
            // 输出无需 value_range，由 kernel 计算
        }
    ],
    "attr": []                            // 属性列表 (无属性时为空数组)
}]
```

**参数约束**:
- `shape`: 各维度乘积（总元素数）× `sizeof(type)` 必须 ≤ 单个 UB Buffer 上限（约 256KB/队列数）
- `value_range`: 对 fp16，范围过大（如 `[-1e4, 1e4]`）可能导致溢出，建议 `[0.1, 1.0]`
- `data_distribute`: `"all"` 会枚举所有值（仅适合 int8 等小范围类型）

**生成物（6 个文件）**:

| 文件 | 说明 |
|------|------|
| `CMakeLists.txt` | kernel 编译配置（自动注入 SoC 宏） |
| `run.sh` | 一键编译运行脚本 |
| `data_utils.h` | 数据生成/验证工具头文件 |
| `*_input_0.bin` | 输入 x 的二进制数据 |
| `*_input_1.bin` | 输入 y 的二进制数据 |
| `st_report.json` | ST 报告：`status: "success"/"fail"`, `expect: "success"` |

**内嵌 `__CCE_KT_TEST__` 宏约束**:
- `ascendc_test` 子命令要求 kernel 文件包含 `__CCE_KT_TEST__` 宏保护段
- KernelLaunch (FrameworkLaunch) 格式的 kernel 无此宏，需手动添加或使用 `run.sh` 路径

---

## 四、msSanitizer — 运行时异常检测

### 4.1 命令语法

```bash
mssanitizer -t <检测类型> [选项] -- <用户程序> [程序参数]

或（环境变量方式）:
MSAN_OPTIONS="tool=memcheck" ./用户程序
```

| 参数 | 必选 | 取值范围 | 说明 |
|------|------|---------|------|
| `-t TYPE` | ✅ | `memcheck` \| `racecheck` \| `initcheck` | 检测类型 |
| `-o OUTPUT_DIR` | 可选 | 目录路径 | 日志输出目录（默认 `./mindstudio_sanitizer_log`） |
| `-device DEVICEID` | 可选 | `0`~`15` | 指定 NPU 卡（默认 `0`） |
| `--` | ✅ | — | 分隔 mssanitizer 选项与用户程序 |

### 4.2 三种检测模式详解

#### memcheck — 内存访问越界检测

```bash
mssanitizer -t memcheck -- ./ascendc_kernels_bbit
```

**检测目标**:
- GM (Global Memory) 访问越界
- UB (Unified Buffer) 访问越界
- L0A/L0B/L0C 访问越界

**典型错误输出**:
```
====== ERROR: out-of-bounds write of size 32
======    at 0x12c0c0025000 on GM        ← 访问的内存地址
======    block 3 on device 0            ← 哪个 Block 触发
======    in add_custom.cpp:47           ← 代码位置
```

**约束**: 检测粒度为 32 字节（一个向量元素），单字节越界可能漏检

#### racecheck — 数据竞争检测

```bash
mssanitizer -t racecheck -- ./ascendc_kernels_bbit
```

**检测目标**:
- 多 Block 同时读写同一 GM 地址（无同步保护）
- Block 内 MTE2/MTE3/VEC 流水线数据依赖违规

**典型错误**:
```
====== RACE CONDITION: concurrent write-write at 0x12c0c0025000
======    Block 0 → Block 3
======    Suggest: add __dcci_l2() or barrier()
```

**约束**: 不检测 L1/L0/UB 内的竞争（局部存储器访问天然串行）

#### initcheck — 未初始化内存读取检测

```bash
mssanitizer -t initcheck -- ./ascendc_kernels_bbit
```

**检测目标**:
- 从 GM 读取未曾写入的内存区域
- `AllocTensor` 分配 UB Tensor 后未经赋值直接用于计算（**UB 初始化敏感**）

**验证检出示例** (AddCustom initcheck 真实输出):
```
====== ERROR: uninitialized read of size 32768
======    at 0x12c0c0025000 on GM
======    in block 0 on device 0
======    code in :0 (serialNo:425)
```
→ 根因：KernelLaunch sample 的 input buffer 含 padding 区域未初始化

**约束**: `synccheck` 在 CANN 8.2.RC1 中不支持（仅限 8.x 特定版本）

### 4.3 日志文件结构

```
./mindstudio_sanitizer_log/
├── mssanitizer_<timestamp>_<pid>.log    ← 主日志（错误/警告）
└── mssanitizer_<timestamp>_<pid>_summary.txt  ← 摘要（错误计数）
```

日志字段含义:
```
====== ERROR: <error_type>           ← 错误类型
======    of size <N>                ← 访问大小 (bytes)
======    at 0x<address> on <mem>    ← 内存地址及所在存储层次
======    in block <B> on device <D> ← Block 编号 + NPU 卡号
======    code in <file>:<line>      ← 源码位置 (需 debug symbols)
======    serialNo:<N>               ← 指令序列号 (用于精确定位)
```

---

## 五、msProf — 性能采集分析

### 5.1 命令语法

```bash
# 算子级 Profiling (最常用)
msprof op \
    --output=<输出目录> \
    --application=<可执行文件>

# 系统级 Profiling (需 PyTorch/CANN 框架)
msprof [--output=<dir>] -- <用户程序>
```

#### `msprof op` 参数详解

| 参数 | 必选 | 说明 |
|------|------|------|
| `--output=DIR` | ✅ | Profiling 数据输出目录 |
| `--application=BIN` | ✅ | 目标可执行文件（KernelLaunch 编译产物） |
| `--device=N` | 可选 | 指定 NPU 卡号（默认 0） |
| `--iterations=N` | 可选 | 重复执行次数取平均（默认 1） |
| `--ai_core_metrics=LIST` | 可选 | 指定采集的 AI Core 指标（见 §5.2） |

### 5.2 输出文件详解

```
OPPROF_<timestamp>_<randstr>/
├── ArithmeticUtilization.csv   ← 算力利用率 (Vec/Cube/Scalar 各单元)
├── L2Cache.csv                  ← L2 Cache 命中率
├── Memory.csv                   ← HBM 带宽 (读/写 GB/s)
├── MemoryL0.csv                 ← L0 Buffer 带宽
├── MemoryUB.csv                 ← Unified Buffer 读写带宽
├── OpBasicInfo.csv              ← 算子基础信息 (Block耗时/Cycles)
├── PipeUtilization.csv          ← 流水线利用率 (MTE2/MTE3/Vec/Cube Wait)
├── ResourceConflictRatio.csv    ← 资源冲突比率 (Bank Conflict)
├── visualize_data.bin           ← MindStudio Insight 可视化数据包
└── dump/
    ├── aicore_binary.o          ← AI Core 二进制（用于离线分析）
    ├── DeviceProf[1-5].bin      ← 设备侧原始 Profiling 数据
    ├── duration.bin             ← 各 Block 执行时间
    └── pc_start_addr.txt        ← PC 起始地址
```

#### 关键 CSV 字段说明

**`PipeUtilization.csv`** — 最重要的流水线健康指标:

| 列名 | 含义 | 健康阈值 |
|------|------|---------|
| `BlockIdx` | AI Core 编号 (0~7) | — |
| `Duration(us)` | 该 Block 总执行时间 | — |
| `Vec Utilization(%)` | Vector 单元实际计算比率 | 计算密集型 > 60% |
| `Scalar Utilization(%)` | Scalar 单元利用率 | 通常 < 5% 属正常 |
| `MTE2 Wait Ratio(%)` | DMA 读 GM 等待占比 | < 10% 为优 |
| `MTE3 Wait Ratio(%)` | DMA 写 GM 等待占比 | < 10% 为优 |
| `Vec Wait Ratio(%)` | VEC 单元被上游阻塞占比 | < 5% 为优 |

**`ArithmeticUtilization.csv`** — 各计算单元利用率:

| 列名 | 含义 |
|------|------|
| `Vec FP16 Utilization(%)` | fp16 向量计算利用率 |
| `Cube FP16 Utilization(%)` | fp16 矩阵计算利用率 |
| `Cube FP32 Utilization(%)` | fp32 矩阵计算利用率（Cube 累加器） |
| `Scalar Utilization(%)` | 标量计算利用率 |

**`Memory.csv`** — HBM 带宽利用率:

| 列名 | 说明 |
|------|------|
| `Read Bandwidth(GB/s)` | 从 HBM 读取带宽 |
| `Write Bandwidth(GB/s)` | 写入 HBM 带宽 |
| `Read/Write Bandwidth Utilization(%)` | 相对于峰值带宽 (1600 GB/s) 的利用率 |

### 5.3 性能诊断决策树

```
msprof 采集完成
        │
        ├─ Vec Utilization > 60%?
        │        Yes → 计算密集型 (Compute Bound)
        │              优化方向: 减少指令数, 使用更高效 intrinsic
        │        No  → 内存密集型 (Memory/IO Bound) ←── AddCustom 属此类
        │
        ├─ MTE2 Wait > 10%?
        │        Yes → 读 GM (DMA in) 成为瓶颈
        │              优化方向: 增大 tileNum↑, 提升预取掩盖
        │
        ├─ MTE3 Wait > 10%?     ←── AddCustom: 18.1%
        │        Yes → 写 GM (DMA out) 成为瓶颈
        │              优化方向: 增大 tileNum↑ (见 §8.2)
        │
        ├─ ResourceConflict > 2%?
        │        Yes → Bank Conflict (UB 访问地址对齐问题)
        │              优化方向: 调整 offset 使不同 buffer 的起始地址错开 32B
        │
        └─ 全部正常 → 性能已接近理论上限
```

---

## 六、msDebug — 交互式调试

### 6.1 前置条件

```bash
# 1. 驱动必须以 debug/full 模式安装
bash Ascend-hdk-*-driver-*.run --full --install-for-all

# 2. 开启调试通道 (每次重启后需重新设置)
echo 1 > /proc/debug_switch

# 3. 编译时必须包含 debug symbols
export CMAKE_BUILD_TYPE=Debug  # 或在 CMakeLists 中: set(CMAKE_BUILD_TYPE Debug)
```

### 6.2 完整调试命令参考

```bash
# 启动
msdebug -- ./ascendc_kernels_bbit
```

| 命令 | 功能 | 示例 |
|------|------|------|
| `break <func>` | 在函数入口设断点 | `break add_custom` |
| `break <file>:<line>` | 在源码行设断点 | `break add_custom.cpp:47` |
| `run` | 执行至第一个断点 | |
| `continue` (`c`) | 继续到下一断点 | |
| `step` (`s`) | 单步进入子函数 | |
| `next` (`n`) | 单步跳过子函数 | |
| `thread` | 列出所有 Block 状态 | |
| `thread <N>` | 切换到 Block N | `thread 3` |
| `print <var>` | 打印变量值 | `print xLocal` |
| `print <var>[i]` | 打印第 i 个元素 | `print xLocal[0]` |
| `print <var>[a:b]` | 打印范围元素 | `print xLocal[0:15]` |
| `info registers` | 查看 AI Core 寄存器 | |
| `info breakpoints` | 列出所有断点 | |
| `backtrace` (`bt`) | 查看调用栈 | |
| `watch <var>` | 监视变量读写（类似 watchpoint）| `watch zLocal` |
| `delete <N>` | 删除第 N 号断点 | `delete 1` |
| `quit` (`q`) | 退出调试 | |

### 6.3 典型调试场景

**场景：精度错误定位（AddCustom 输出不一致）**

```bash
msdebug -- ./ascendc_kernels_bbit
(msdebug) break Compute        # 在 Compute 函数设断点
(msdebug) run
(msdebug) thread 0             # 切到 Block 0
(msdebug) print xLocal[0]     # 查看第 0 个输入元素
(msdebug) print yLocal[0]     # 查看第 0 个输入元素
(msdebug) next                 # 执行 AscendC::Add()
(msdebug) print zLocal[0]     # 验证输出 = xLocal[0] + yLocal[0]
```

---

## 七、op_ut_run — 单元测试

### 7.1 依赖安装

```bash
pip3 install absl-py pytest numpy   # 必要依赖
```

### 7.2 命令语法

```bash
op_ut_run [选项] <测试目录或文件>

选项:
  -i INPUT_JSON   测试用例配置文件
  --soc SOC       目标 SoC 型号
  --report DIR    报告输出目录
```

### 7.3 UT 测试用例结构

```python
# test_add_custom.py
import numpy as np

def test_add_custom_basic():
    """基础精度测试"""
    x = np.random.uniform(0.1, 1.0, (8, 2048)).astype(np.float16)
    y = np.random.uniform(0.1, 1.0, (8, 2048)).astype(np.float16)
    z_golden = x + y
    z_actual = run_kernel(x, y)  # 调用 Ascend C kernel
    
    error_ratio = np.mean(np.abs(z_actual - z_golden) > 1e-3)
    assert error_ratio < 0.01, f"error_ratio={error_ratio:.4f} > 0.01"
```

---

## 八、效果展示：数据与对比实验

### 8.1 msSanitizer 检出效果（AddCustom initcheck）

| 检测模式 | 检出结果 | 错误详情 | 根因 |
|---------|---------|---------|------|
| **memcheck** | ✅ 无内存越界 | — | 原始 kernel 边界正确 |
| **racecheck** | ✅ 无数据竞争 | — | 8 Block 写入独立地址段 |
| **initcheck** | ⚠️ **检出 1 个错误** | `uninitialized read, size=32768 bytes on GM` | KernelLaunch sample 的 padding 区域未初始化 |

**initcheck 错误详情**:
```
====== ERROR: uninitialized read of size 32768
======    at 0x12c0c0025000 on GM
======    in block 0 on device 0
======    code in :0 (serialNo:425)
```

**根因与修复**：
```cpp
// 修复前：分配 32KB input buffer 但只填充了前 16KB
void* input_x = malloc(32 * 1024);
fill_random(input_x, 16 * 1024);  // 后 16KB 未初始化!
aclrtMemcpy(x_dev, 32*1024, input_x, 32*1024, ...);

// 修复后：
memset(input_x, 0, 32 * 1024);    // 先清零
fill_random(input_x, 16 * 1024); // 再填充有效区
```

---

### 8.2 msProf 性能数据：tileNum 优化对比实验

#### 基线数据（tileNum=1）

| Block | 耗时(μs) | Cycles | Vec利用(%) | MTE3 Wait(%) |
|-------|---------|--------|------------|-------------|
| 0 | 4.66 | 8382 | 7.80 | 20.35 |
| 1 | 4.92 | 8855 | 7.40 | 18.43 |
| 2 | 4.33 | 7791 | 8.27 | 20.11 |
| 3 | 4.91 | 8838 | 7.17 | 21.22 |
| 4 | 4.72 | 8504 | 7.57 | 14.05 |
| 5 | 4.79 | 8624 | 7.58 | 19.86 |
| 6 | 4.74 | 8540 | 7.54 | 15.75 |
| 7 | 4.81 | 8659 | 7.44 | 14.94 |
| **均值** | **4.74** | **8524** | **7.60** | **18.09** |

#### tileNum 参数扫描（理论预测）

| tileNum | tileLength | UB占用 | 预期MTE3 Wait | 预期耗时(μs) | 说明 |
|---------|-----------|--------|-------------|------------|------|
| 1 | 1024 | 12 KB | ~18.1% | ~4.74 | 当前基线 |
| 2 | 512 | 6 KB | ~14% | ~4.3 | 轻度改善 |
| **4** | **256** | **3 KB** | **~10%** | **~4.0** | **推荐起点** |
| **8** | **128** | 1.5 KB | **~7%** | **~3.5** | **显著改善** |
| 16 | 64 | 768 B | ~5% | ~3.3 | 激进，需验证精度 |

**UB 容量约束验证**（tileNum=8 时）:
```
UB占用 = tileLength × sizeof(fp16) × 队列数 × BUFFER_NUM
       = 128 × 2 × 3 × 2 = 1536 字节 = 1.5 KB
上限:  256 KB (910B2C UB)
       1.5 KB / 256 KB = 0.6% — 远未饱和，安全
```

#### 性能改善预测图（文字版 Roofline）

```
MTE3 Wait(%)
20% │ ████ (tileNum=1, 基线)
18% │ ████
16% │ 
14% │ ████ (tileNum=2)
12% │ 
10% │ ████ (tileNum=4, 推荐)
 8% │ 
 6% │ ████ (tileNum=8, 推荐)
 4% │ ████ (tileNum=16, 激进)
    └──────────────────────→ 优化方向
```

#### 验证命令

```bash
# 1. 修改 tileNum (host 侧 main.cpp)
sed -i 's/tileNum = 1/tileNum = 8/' main.cpp

# 2. 重编译
bash run.sh -r npu -v Ascend910B2

# 3. 采集
msprof op --output=./prof_tilenum8 --application=./ascendc_kernels_bbit

# 4. 对比 MTE3 Wait 列
paste \
    <(awk -F',' 'NR>1{print $1,$5}' ./prof_data/*/PipeUtilization.csv) \
    <(awk -F',' 'NR>1{print $5}' ./prof_tilenum8/*/PipeUtilization.csv) \
    | column -t
```

---

## 九、大项目规划：Flash Attention 优化

### 9.1 项目背景与目标

**任务**: 在 Ascend 910B2C 上实现并优化 **Multi-Head Self-Attention (MHA)** 算子

**规格**:
- 序列长度: `seq_len = 2048`
- 注意力头: `num_heads = 32`, `head_dim = 128`
- 批量大小: `batch_size = 1`
- 数据类型: `fp16`
- 目标: 延迟 < 5ms / 显存 O(n) 而非 O(n²)

**标准 MHA 计算**:
```
Q, K, V ∈ [batch, seq_len, num_heads, head_dim]

① scores = Q × K^T / sqrt(head_dim)    # [batch, num_heads, seq_len, seq_len]
② attn   = Softmax(scores, dim=-1)      # 行归一化
③ out    = attn × V                      # [batch, seq_len, num_heads, head_dim]
```

**Flash Attention 核心优化**:
- **问题**: 标准 MHA 的 `scores` 矩阵 `[seq_len × seq_len]` = `2048×2048×2B` = 8MB，远超 UB 256KB
- **方案**: 将 Q,K,V 沿 seq_len 分 Tile，每次处理 Block_Q × Block_KV 的子矩阵，保持中间结果在 UB 中，避免 HBM 读写
- **收益**: HBM 读写次数从 O(n²) → O(n)，带宽利用率↑

### 9.2 工具串联方案

```
① msOpGen
   输入: flash_attention.json (3 输入 Q,K,V + 1 输出 O, fp16/ND)
   输出: FlashAttn_gen/ 工程骨架

② Kernel 开发 (Ascend C)
   关键设计点:
     - Block_Q = Block_KV = 64 (tile size)
     - 每 Block 处理: Q[b,h,tile_q,:] × K[b,h,:,tile_kv] → scores[64,64]
     - Online Softmax: m = max(scores), l = sum(exp(scores - m))
     - 输出累加: O += exp(scores_tile - m) × V[tile_kv,:]
   Ascend C 编程重点:
     - Cube 单元: GEMM (matmul)
     - Vector 单元: Exp, Add, Max, Div (Softmax 分步实现)
     - TPipe: CopyIn → Compute(GEMM+Softmax) → CopyOut 三阶段流水

③ 编译 + 上板运行
   验证: 对比 PyTorch reference 精度 (torch.nn.MultiheadAttention)
   目标: error_ratio < 1e-2 (fp16 精度容差)

④ msOpST
   用例设计:
     - Test_FlashAttn_seq2048_head32   → 标准规格
     - Test_FlashAttn_seq1024_head64   → 短序列多头
     - Test_FlashAttn_seq4096_head16   → 长序列 (需验证 UB 不溢出)
     - Test_FlashAttn_causal_mask      → 因果掩码 (下三角 mask)

⑤ msSanitizer
   重点检测:
     - initcheck: Online Softmax 的 m_prev/l_prev 需初始化为 -inf/0
     - racecheck: Softmax 的行归一化涉及 block 间归约，需检查竞争
     - memcheck: K/V 的转置 (stride 操作) 边界检查

⑥ msProf (预期性能瓶颈分析)

   Flash Attention 算子特征:
     - Cube 单元: Q×K^T, Attn×V (两次 GEMM)
     - Vec 单元: Exp, Add, Max, Div (Softmax)
     - GEMM: [64,128] × [128,64] → [64,64]
             = 64×64×128×2 ops = 1.05M ops

   预期指标:
     ┌─────────────────────────────────────────────────┐
     │ 指标              │ 标准 MHA │ Flash Attn (目标) │
     ├─────────────────────────────────────────────────┤
     │ HBM 读写次数      │ O(n²)   │ O(n)              │
     │ HBM 带宽占用      │ ~15 GB/s│ < 5 GB/s          │
     │ Cube 利用率       │ ~40%    │ > 50%             │
     │ MTE3 Wait        │ ~25%    │ < 8%              │
     │ 延迟 (seq=2048)  │ ~15 ms  │ < 5 ms            │
     └─────────────────────────────────────────────────┘

⑦ msDebug (数值稳定性调试)
   重点: Online Softmax 在极端值（scores = -inf 或 +inf）时的 NaN/Inf 排查
   调试命令:
     (msdebug) break compute_softmax
     (msdebug) print m_prev   # 检查在线最大值是否正确传播
     (msdebug) watch l_local  # 监视归一化因子
```

### 9.3 Ascend C Flash Attention Kernel 框架

```cpp
// flash_attention.cpp
#include "kernel_operator.h"

constexpr int32_t BLOCK_Q  = 64;   // tile size along Q sequence
constexpr int32_t BLOCK_KV = 64;   // tile size along K/V sequence
constexpr int32_t HEAD_DIM = 128;  // per-head dimension
constexpr float   SCALE    = 0.08838834764831843f;  // 1/sqrt(128)

class KernelFlashAttention {
public:
    __aicore__ inline void Init(
        GM_ADDR q, GM_ADDR k, GM_ADDR v, GM_ADDR out,
        int32_t seq_len, int32_t num_heads, int32_t batch_idx) {
        // 按 (batch, head, seq_tile) 分配 block
        int block_id  = AscendC::GetBlockIdx();
        int total_seq_tiles = seq_len / BLOCK_Q;
        int head_idx  = block_id / total_seq_tiles;
        int tile_q    = block_id % total_seq_tiles;
        
        // Global Memory 指针 (头 + tile 偏移)
        int64_t head_offset = (int64_t)batch_idx * num_heads * seq_len * HEAD_DIM;
        qGm.SetGlobalBuffer((__gm__ half*)q + head_offset
                            + head_idx * seq_len * HEAD_DIM
                            + tile_q * BLOCK_Q * HEAD_DIM,
                            BLOCK_Q * HEAD_DIM);
        kGm.SetGlobalBuffer((__gm__ half*)k + head_offset
                            + head_idx * seq_len * HEAD_DIM,
                            seq_len * HEAD_DIM);  // 全 K
        // ... v, out 同理
        
        // TPipe Buffer 初始化
        pipe.InitBuffer(qBuf,     1, BLOCK_Q  * HEAD_DIM * sizeof(half));
        pipe.InitBuffer(kBuf,     1, BLOCK_KV * HEAD_DIM * sizeof(half));
        pipe.InitBuffer(vBuf,     1, BLOCK_KV * HEAD_DIM * sizeof(half));
        pipe.InitBuffer(scoresBuf,1, BLOCK_Q  * BLOCK_KV * sizeof(half));
        pipe.InitBuffer(outBuf,   1, BLOCK_Q  * HEAD_DIM * sizeof(float));  // fp32 累加
    }

    __aicore__ inline void Process(int32_t seq_len) {
        // 初始化 Online Softmax 参数
        float m_prev[BLOCK_Q];  // 每行的历史最大值，初始化为 -INF
        float l_prev[BLOCK_Q];  // 每行的历史归一化因子，初始化为 0
        for (int i = 0; i < BLOCK_Q; i++) { m_prev[i] = -INFINITY; l_prev[i] = 0.f; }
        
        int num_kv_tiles = seq_len / BLOCK_KV;
        for (int kv_tile = 0; kv_tile < num_kv_tiles; kv_tile++) {
            // Step 1: 加载 Q tile (如果是第一次 kv_tile，否则已在 UB)
            // Step 2: 加载 K tile → 计算 scores = Q × K^T × SCALE
            ComputeScores(kv_tile);
            // Step 3: Online Softmax + 更新 Out 累加
            UpdateSoftmaxAndOut(m_prev, l_prev);
        }
        // Step 4: 最终归一化 Out / l_final → 写 GM
        FinalizeOutput(l_prev);
    }
    // ...
};
```

### 9.4 各工具预期输出与验收标准

| 阶段 | 工具 | 预期输出 | 验收标准 |
|------|------|---------|---------|
| 创建工程 | **msOpGen** | FlashAttn_gen/ 含 flash_attention.cpp 模板 | 文件结构完整 |
| 精度验证 | **编译+运行** | error_ratio vs PyTorch reference | < 1e-2 (fp16) |
| ST 测试 | **msOpST** | 4 种规格测试用例，st_report.json | 全部 status=success |
| 异常检测 | **msSanitizer** | initcheck: m_prev/l_prev 初始化为 -inf/0 | 无未初始化读取 |
| 性能分析 | **msProf** | PipeUtilization.csv, MTE3 Wait < 8% | 延迟 < 5ms |
| 调试 | **msDebug** | print m_prev 检查 Online Softmax 传播 | 无 NaN/Inf |

### 9.5 里程碑计划

```
Week 1: 基础实现
  ├── msOpGen 生成工程 (0.5d)
  ├── 实现标准 MHA (Q×K^T + Softmax + Attn×V) (2d)
  └── 上板运行，精度对比 PyTorch (1d)

Week 2: Flash Attention 实现
  ├── 实现 Online Softmax (1d)
  ├── 实现分 Tile GEMM + UB 驻留 (2d)
  └── 精度验证 + msOpST 测试 (1d)

Week 3: 性能优化
  ├── msSanitizer 全模式检测 (0.5d)
  ├── msProf 基线采集 (0.5d)
  ├── tileNum / GEMM Tiling 调优 (2d)
  └── msProf 优化后对比 (1d)

Week 4: 调试与交付
  ├── msDebug 数值稳定性验证 (1d)
  ├── 因果掩码 (Causal Mask) 支持 (1d)
  └── 性能报告生成 (1d)
```

---

## 附录：环境变量速查

```bash
# CANN 环境加载
source /usr/local/Ascend/ascend-toolkit/set_env.sh

# 编译头文件修复 (CANN 8.2.RC1 必需)
export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11

# 运行库路径 (msSanitizer 需要)
export LD_LIBRARY_PATH=./out/lib:./out/lib64:$ASCEND_HOME_PATH/lib64:$LD_LIBRARY_PATH

# op_ut_run 依赖修复
pip3 install absl-py pytest numpy
```
