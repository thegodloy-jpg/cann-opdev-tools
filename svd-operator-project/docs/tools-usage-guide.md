# CANN 算子开发工具链 — 完整使用指南

> **用途**: 为 7 个核心工具提供基本介绍、核心用法、参数说明和实战示例

---

## 工具总览

| 工具 | 全称 | 功能定位 | 开发阶段 |
|------|------|---------|---------|
| **msOpGen** | Operator Generator | 根据 JSON 定义生成算子工程骨架 | 项目搭建 |
| **msOpST** | System Test | 多 Shape/多 dtype 自动化系统测试 | 功能验证 |
| **msSanitizer** | Sanitizer | NPU 内存/竞争/初始化检测 | 安全验证 |
| **msProf** | Profiler | 性能采集、瓶颈分析 | 性能优化 |
| **msDebug** | Debugger | NPU 断点调试、变量查看 | 问题排查 |
| **op_ut_run** | Unit Test | 单元测试框架 | 回归测试 |
| **msleaks** | Leaks Detector | 内存泄漏检测 | 安全验证 |

---

## 1. msOpGen — 算子工程生成器

### 1.1 功能介绍

msOpGen 是 CANN Toolkit 提供的算子工程脚手架工具：
- 根据 JSON 算子定义自动生成完整工程目录
- 支持 PyTorch/TensorFlow/ONNX 框架适配代码
- 支持 AI Core / AI CPU / AI Vector Core 编程范式
- 生成 CMake 构建系统、安装脚本、测试框架

### 1.2 核心命令

```bash
# 基本语法
msopgen gen -i <算子定义.json> -f <框架> -c <芯片> [-lan <语言>] -out <输出目录>

# 完整示例
msopgen gen \
    -i svd_fused_linear.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./SvdFusedLinear
```

### 1.3 关键参数

| 参数 | 说明 | 可选值 |
|------|------|--------|
| `-i` | 输入 JSON 文件 | 算子定义文件路径 |
| `-f` | 目标框架 | pytorch, tensorflow, onnx |
| `-c` | 目标芯片 | ai_core-Ascend910B2, ai_core-Ascend310P |
| `-lan` | 编程语言 | cpp (Ascend C) |
| `-out` | 输出目录 | 工程输出路径 |

### 1.4 JSON 定义示例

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

### 1.5 生成产物

```
SvdFusedLinear/
├── CMakeLists.txt          # 构建配置
├── build.sh                # 构建脚本
├── op_kernel/
│   └── svd_fused_linear.cpp  # Kernel 核心代码 ← 需要填充
├── op_host/
│   ├── svd_fused_linear.cpp  # Host 代码 (InferShape/Tiling)
│   └── svd_fused_linear_tiling.h
├── framework/              # 框架适配
├── cmake/                  # CMake 工具
└── scripts/
    ├── install.sh          # 部署脚本
    └── upgrade.sh          # 升级脚本
```

---

## 2. msSanitizer — NPU 安全检测器

### 2.1 功能介绍

msSanitizer 是 NPU 专用的运行时检测工具：
- **memcheck**: 检测内存越界、非法访问
- **racecheck**: 检测数据竞争条件
- **initcheck**: 检测未初始化变量使用

### 2.2 核心命令

```bash
# 基本语法
mssanitizer -t <检测模式> [--quiet|--verbose] -- <应用程序>

# 内存检测
mssanitizer -t memcheck -- python3 run_op.py

# 竞争检测
mssanitizer -t racecheck -- python3 run_op.py

# 初始化检测
mssanitizer -t initcheck -- python3 run_op.py
```

### 2.3 关键参数

| 参数 | 说明 | 可选值 |
|------|------|--------|
| `-t` | 检测模式 | memcheck, racecheck, initcheck |
| `--quiet` | 静默模式 | 仅输出错误 |
| `--verbose` | 详细模式 | 输出所有检测信息 |
| `--log-file` | 日志输出 | 指定日志文件路径 |

### 2.4 输出解读

```
=== msSanitizer memcheck ===
Processing application: python3 run_op.py
Device: Ascend910B4
Start time: 2026-04-06 20:23:42

Scanning AI Core instructions...
Checking memory bounds...

========= ERROR SUMMARY: 0 errors =========
```

**关键行**: `ERROR SUMMARY: 0 errors` → 全部通过

### 2.5 常见问题

| 警告 | 原因 | 处理 |
|------|------|------|
| `WARN: Missing debug_line info` | Kernel 未带调试符号 | 重新编译加 `-g` |
| `Invalid read of size N` | 内存越界读 | 检查 Buffer 大小 |
| `Data race detected` | 多核竞争 | 加同步指令 |

---

## 3. msOpST — 系统测试框架

### 3.1 功能介绍

msOpST 用于算子的系统级功能测试：
- 支持多 Shape、多 dtype 组合测试
- 自动生成 golden 对比数据
- 输出精度报告 (max_abs_err, max_rel_err)

### 3.2 核心命令

```bash
# 基本语法
msopst run -c <配置文件> [-d <测试用例目录>] [--soc_version <芯片>]

# 示例
msopst run \
    -c st_cases/SvdFusedLinear/test_config.ini \
    -d st_cases/ \
    --soc_version Ascend910B4
```

### 3.3 配置文件示例

```ini
[case01_small]
input_shape = [(16, 2), (4, 16), (32, 4)]
output_shape = [(32, 2)]
input_dtype = [float16, float16, float16]
output_dtype = [float16]
atol = 0.001
rtol = 0.05

[case02_large]
input_shape = [(64, 4), (8, 64), (128, 8)]
output_shape = [(128, 4)]
input_dtype = [float16, float16, float16]
output_dtype = [float16]
atol = 0.001
rtol = 0.05
```

### 3.4 输出报告

```
============ msOpST Test Report ============
Test Suite: SvdFusedLinear
Date: 2026-04-06

| Case | Shape | max_abs_err | max_rel_err | PASS/FAIL |
|------|-------|-------------|-------------|-----------|
| case01 | (16,2)×... | 0.000015 | 0.0012% | PASS |
| case02 | (64,4)×... | 0.000023 | 0.0018% | PASS |

Summary: 2/2 PASS
```

---

## 4. msProf — 性能分析器

### 4.1 功能介绍

msProf 是 NPU 性能采集与分析工具：
- 采集 Kernel 执行时间、硬件利用率
- 生成 CSV/JSON 格式性能报告
- 支持 Timeline 可视化导出
- 分析 Cube/Vector/MTE 利用率

### 4.2 核心命令

```bash
# 基本语法
msprof <模式> --output=<输出目录> <选项> --application=<应用程序>

# 算子级分析
msprof op \
    --output=./prof_output \
    --application="python3 run_op.py"

# AI Core 详细分析
msprof op \
    --output=./prof_output \
    --ai-core=on \
    --ai-core-metrics=ArithmeticUtilization,Memory,PipeUtilization \
    --application="python3 run_op.py"
```

### 4.3 关键参数

| 参数 | 说明 | 可选值 |
|------|------|--------|
| `--output` | 输出目录 | 性能数据输出路径 |
| `--ai-core` | 启用 AI Core 分析 | on/off |
| `--ai-core-metrics` | 采集指标 | ArithmeticUtilization, Memory, PipeUtilization |
| `--application` | 被测应用 | 应用程序命令行 |

### 4.4 输出文件

```
prof_output/
├── device_<id>/
│   ├── summary/
│   │   ├── op_summary.csv      # 算子执行摘要 ← 核心
│   │   ├── task_time.csv       # 任务耗时
│   │   └── step_trace.csv      # 执行轨迹
│   └── timeline/
│       └── msprof_<ts>.json    # Timeline 数据
```

### 4.5 关键指标解读

**op_summary.csv 核心字段**:

| 字段 | 含义 | 健康值 |
|------|------|--------|
| `Task Duration` | Kernel 执行时间 | 越小越好 |
| `aiv_scalar_ratio` | 标量指令占比 | <10% |
| `aiv_vec_ratio` | 向量指令占比 | >50% |
| `cube_utilization` | Cube 利用率 | >70% (MatMul 算子) |
| `mte2_ratio` | GM→UB 搬移占比 | <20% |
| `mte3_ratio` | UB→GM 搬移占比 | <20% |

### 4.6 性能瓶颈诊断

| 现象 | 瓶颈 | 优化方向 |
|------|------|---------|
| scalar_ratio > 80% | 标量循环 | 用向量/Cube 指令 |
| cube = 0% | Cube 未启用 | 调用 Matmul API |
| mte2/mte3 > 50% | 数据搬移受限 | 增大 tile 减少搬移次数 |

---

## 5. msDebug — NPU 断点调试器

### 5.1 功能介绍

msDebug 是基于 LLDB 的 NPU 调试器：
- 支持 Ascend C Kernel 断点调试
- 查看 LocalTensor/GlobalTensor 内容
- 单步执行、变量监视

### 5.2 核心命令

```bash
# 基本语法
msdebug -- <应用程序>

# 示例
msdebug -- python3 run_op.py

# 进入调试交互
(msdebug) help                  # 帮助
(msdebug) break svd_fused_linear # 设置断点
(msdebug) run                   # 运行
(msdebug) print xLocal          # 打印变量
(msdebug) next                  # 单步
(msdebug) continue              # 继续
(msdebug) quit                  # 退出
```

### 5.3 常用调试命令

| 命令 | 说明 |
|------|------|
| `break <函数名>` | 设置断点 |
| `run` | 运行程序 |
| `next` / `n` | 单步跳过 |
| `step` / `s` | 单步进入 |
| `print <变量>` | 打印变量值 |
| `frame variable` | 查看当前帧所有变量 |
| `backtrace` | 查看调用栈 |

### 5.4 限制

- 需要 SSH 终端交互，不支持脚本化
- 需要 Kernel 编译时带 `-g` 调试符号
- 某些优化级别可能导致变量不可见

---

## 6. op_ut_run — 单元测试框架

### 6.1 功能介绍

op_ut_run 是 CANN 内置的算子单元测试框架：
- 支持 Python 用例编写
- 自动化精度/性能测试
- 生成 HTML 测试报告

### 6.2 核心命令

```bash
# 基本语法
op_ut_run --soc_version <芯片> --collect_ut <用例目录> [--report <报告路径>]

# 示例
op_ut_run \
    --soc_version Ascend910B4 \
    --collect_ut ut_cases/SvdFusedLinear/ \
    --report ./ut_report/
```

### 6.3 用例编写

```python
# ut_cases/SvdFusedLinear/test_svdfused.py
import ut_test_frame as utf

class TestSvdFusedLinear(utf.OpTest):
    def setUp(self):
        self.op_name = "SvdFusedLinear"
        self.dtype = "float16"
    
    def test_case_small(self):
        x = self.gen_random((16, 2), self.dtype)
        mat_a = self.gen_random((4, 16), self.dtype)
        mat_b = self.gen_random((32, 4), self.dtype)
        
        output = self.run_op(x, mat_a, mat_b)
        golden = mat_b @ (mat_a @ x)
        
        self.assert_allclose(output, golden, rtol=0.05)
```

### 6.4 依赖

- 需要 ADK Simulator 环境（或真实 NPU）
- coverage 包（代码覆盖率）

---

## 7. msleaks — 内存泄漏检测

### 7.1 功能介绍

msleaks 检测 NPU 内存泄漏：
- 监控 NPU 显存分配/释放
- 报告未释放的内存块
- 标记泄漏位置

### 7.2 核心命令

```bash
# 基本语法
msleaks -- <应用程序>

# 示例
msleaks -- python3 run_op.py
```

### 7.3 输出示例

```
=== msleaks Memory Report ===

Allocations: 12
Deallocations: 12
Leaked blocks: 0

✅ No memory leaks detected
```

---

## 快速参考

### 环境初始化

```bash
# 加载 CANN 环境
source /usr/local/Ascend/ascend-toolkit/set_env.sh

# 验证工具可用
msopgen --version
mssanitizer --version
msprof --version
```

### 典型工作流

```
Step 1: msOpGen    → 生成工程骨架
Step 2: 编写 Kernel → op_kernel/xxx.cpp
Step 3: 编译       → bash build.sh
Step 4: msSanitizer → 安全检测 (memcheck/racecheck/initcheck)
Step 5: msOpST     → 多 Shape 测试
Step 6: msProf     → 性能分析
Step 7: 优化       → 根据 msProf 数据调优
Step 8: op_ut_run  → 单元测试验收
```

---

## 参考资料

- [CANN 算子开发指南](https://www.hiascend.com/document/detail/zh/CANNCommunityEdition/80RC1alpha002/CANN)
- [Ascend C 编程指南](https://www.hiascend.com/document/detail/zh/CANNCommunityEdition/80RC1alpha002/CANN)
- [msProf 性能分析手册](https://www.hiascend.com/document/detail/zh/CANNCommunityEdition/80RC1alpha002/CANN)
