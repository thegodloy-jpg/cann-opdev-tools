# CANN 算子开发工具验证计划

> **文档**: cann-opdev-tools 验证计划
> **CANN 版本**: 9.0.0-beta.1 (社区版)
> **参考文档**: https://www.hiascend.com/document/detail/zh/CANNCommunityEdition/900beta1/devaids/optool/atlasopdev_16_0002.html
> **目标硬件**: Ascend 910B2C (Atlas A2 训练系列)
> **验证环境**: 7.6.52.110 (16× 910B2C, 1TB RAM)
> **创建日期**: 2026-03-15

--


93 x 17
1
聊天
工具使用详细讲解与项目优化思路
目前的诉求点1.各个工具最开始讲解的时候要详细，详细介绍每一个字段含义以及如何使用，有什么约束。然后展示工具效果的时候，尽量减少问题的描述，而是数据，图表，对比实验。然后思考一个大项目，比如注意力机制的优化，通过工具来实现。首先设置一个md文档，先不急着生成ppt，我评审后，在决定要不要生成-

## 一、工具概览

MindStudio 算子开发工具包含 7 个子工具，覆盖算子开发全流程：

| 序号 | 工具 | 命令 | 阶段 | 功能 |
|------|------|------|------|------|
| 1 | **msKPP** | `mskpp` | 设计 | 算子理论性能建模、tiling 设计、调用 msOpGen 工程 |
| 2 | **msOpGen** | `msopgen` | 开发/部署 | 创建 Ascend C 算子工程、编译部署、仿真流水图 |
| 3 | **msOpST** | `msopst` | 开发/部署 | 算子 ST 测试（真实硬件上验证算子功能正确性） |
| 4 | **msSanitizer** | `mssanitizer` | 调试 | 内存检测、竞争检测、未初始化检测、同步检测 |
| 5 | **msDebug** | `msdebug` | 调试 | 上板单步调试、断点、变量打印、寄存器读取 |
| 6 | **msProf** | `msprof` | 调优 | 性能采集 + MindStudio Insight 可视化 |
| 7 | **op_ut_run** | `op_ut_run` | 开发 | 算子 UT 测试 |

**工具使用流程**:
```
msKPP (性能建模) → msOpGen (创建工程) → 算子开发 → msOpST (ST测试) 
    → msSanitizer (异常检测) → msDebug (调试) → msProf (性能调优)
```

---

## 二、环境准备

### 2.1 前置条件

| 条件 | 要求 | 检查方式 |
|------|------|----------|
| NPU 驱动固件 | HDK 已安装 | `npu-smi info` |
| CANN Toolkit | 已安装 | `source /usr/local/Ascend/ascend-toolkit/set_env.sh` |
| ops 算子包 | 已安装 | `ls /usr/local/Ascend/ascend-toolkit/latest/opp/` |
| 用户权限 | 普通用户（非 root） | `whoami` |
| umask | ≥ 0027 | `umask` |
| samples 代码仓 | 已克隆 | `git clone https://gitee.com/ascend/samples.git -b master` |

### 2.2 环境检查脚本

```bash
#!/bin/bash
# env-check.sh — 检查 CANN 算子开发工具环境

echo "=== 1. NPU 驱动 ==="
npu-smi info -l 2>/dev/null && echo "✅ NPU Driver OK" || echo "❌ NPU Driver Missing"

echo ""
echo "=== 2. CANN Toolkit ==="
CANN_SET_ENV="/usr/local/Ascend/ascend-toolkit/set_env.sh"
if [ -f "$CANN_SET_ENV" ]; then
    source "$CANN_SET_ENV"
    echo "✅ CANN Toolkit: $(cat /usr/local/Ascend/ascend-toolkit/latest/ascend_toolkit_install.info 2>/dev/null | grep version || echo 'installed')"
else
    echo "❌ CANN Toolkit set_env.sh not found"
fi

echo ""
echo "=== 3. 工具可用性 ==="
for tool in msopgen msopst mssanitizer msdebug msprof mskpp op_ut_run; do
    if command -v $tool &>/dev/null; then
        echo "  ✅ $tool: $(which $tool)"
    else
        echo "  ❌ $tool: not found"
    fi
done

echo ""
echo "=== 4. SoC 版本 ==="
npu-smi info 2>/dev/null | grep -oP '\d+B\w+' | head -1

echo ""
echo "=== 5. 用户/权限 ==="
echo "  User: $(whoami)"
echo "  umask: $(umask)"

echo ""
echo "=== 6. Python 版本 ==="
python3 --version 2>/dev/null || echo "❌ Python3 not found"

echo ""
echo "=== 7. OPP 算子包 ==="
OPP_DIR="/usr/local/Ascend/ascend-toolkit/latest/opp"
if [ -d "$OPP_DIR" ]; then
    echo "  ✅ OPP dir exists"
    ls "$OPP_DIR" | head -10
else
    echo "  ❌ OPP dir not found"
fi

echo ""
echo "=== 8. msDebug 驱动检查 ==="
if [ -f /proc/debug_switch ]; then
    echo "  debug_switch: $(cat /proc/debug_switch)"
else
    echo "  ⚠️ /proc/debug_switch not found (msDebug may not work)"
fi

echo ""
echo "=== DONE ==="
```

---

## 三、验证计划

### Track 1: msOpGen — 算子工程创建 (优先级: 高)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 1-1 | 工具版本检查 | `msopgen --help` | 输出帮助信息和版本 |
| 1-2 | 创建 Ascend C 算子工程 | `msopgen gen -i add_custom.json -f pytorch -c ai_core-Ascend910B2 -lan cpp -out ./add_custom` | 工程目录结构正确生成 |
| 1-3 | 创建简易算子工程 | 使用默认模板创建 | 工程文件完整 |
| 1-4 | 编译算子工程 | `bash build.sh` (在生成的工程目录中) | 编译成功，生成 .o 文件 |
| 1-5 | 部署算子包 | 执行部署脚本 | 算子包注册到 OPP |

**所需文件**: 算子原型定义 JSON 文件 (add_custom.json)

**add_custom.json 示例**:
```json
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
```

---

### Track 2: msOpST — 算子 ST 测试 (优先级: 高)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 2-1 | 工具版本检查 | `msopst --help` | 输出帮助信息 |
| 2-2 | 生成测试用例定义 | `msopst create -i add_custom.json -out ./testcase` | 测试定义文件生成 |
| 2-3 | 执行测试用例 | `msopst run -i ./testcase/*.json` | 测试用例通过 (在真实硬件上) |
| 2-4 | 生成上板测试框架 | 按文档生成 | 框架代码正确 |
| 2-5 | 自定义测试数据 | 修改测试定义中的 shape/dtype | 测试覆盖不同规格 |

**依赖**: Track 1 编译完成的算子

---

### Track 3: msSanitizer — 异常检测 (优先级: 高)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 3-1 | 工具版本检查 | `mssanitizer --version` | 输出版本 |
| 3-2 | 内存检测 (memcheck) | `mssanitizer -t memcheck -- ./test_program` | 检测报告正确 |
| 3-3 | 竞争检测 (racecheck) | `mssanitizer -t racecheck -- ./test_program` | 检测报告正确 |
| 3-4 | 未初始化检测 (initcheck) | `mssanitizer -t initcheck -- ./test_program` | 检测报告正确 |
| 3-5 | 同步检测 (synccheck) | `mssanitizer -t synccheck -- ./test_program` | 检测报告正确 |
| 3-6 | 内存泄漏检测 | `mssanitizer --leak-check=yes -- ./test_program` | 泄漏报告或无泄漏 |
| 3-7 | 多种检测组合 | `mssanitizer -t memcheck -t racecheck -- ./test_program` | 同时输出两种报告 |
| 3-8 | 指定算子检测 | `mssanitizer --kernel-name="AddCustom" -- ./test_program` | 仅检测指定算子 |
| 3-9 | 日志输出到文件 | `mssanitizer --log-file=report.log -- ./test_program` | 报告写入文件 |

**调用场景**:
1. Kernel 直调 (<<<>>>)
2. 单算子 API 调用 (aclnn 前缀)
3. PyTorch 框架调用
4. Triton 算子调用 (需安装 triton-ascend)

---

### Track 4: msDebug — 算子调试 (优先级: 中)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 4-1 | 工具版本检查 | `msdebug --help` | 输出帮助信息 |
| 4-2 | 断点设置 | 在 kernel 函数中设置断点 | 命中断点后停下 |
| 4-3 | 变量打印 | 打印 Tensor 变量 | 显示变量值 |
| 4-4 | 单步调试 | step-in/step-over | 按行执行 |
| 4-5 | 寄存器读取 | 读取 AI Core 寄存器 | 显示寄存器值 |
| 4-6 | 核切换 | 多核场景下切换 block | 成功切换 |

**前提**: 需要 `--debug` 或 `--full` 模式安装 NPU 驱动，且 `/proc/debug_switch` = 1

---

### Track 5: msProf — 算子调优 (优先级: 中)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 5-1 | 工具版本检查 | `msprof --help` | 输出帮助信息 |
| 5-2 | 性能数据采集 (上板) | `msprof op --output=./prof_data -- ./test_program` | 性能数据文件生成 |
| 5-3 | Roofline 分析 | 查看 Roofline 图 | 瓶颈可视化 |
| 5-4 | 通算流水图 | 查看 Pipeline 图 | 流水阶段清晰 |
| 5-5 | 指令流水图 | 查看指令级流水 | 指令延迟可见 |
| 5-6 | Cache 热力图 | 查看 L2 Cache 命中率 | 命中率数据正确 |
| 5-7 | 内存带宽 | 查看 Memory/MemoryL0/MemoryUB | 带宽数据正确 |

**需要**: MindStudio Insight (可视化工具) 或命令行查看

---

### Track 6: msKPP — 算子设计 (优先级: 低)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 6-1 | 工具版本检查 | `mskpp --help` | 输出帮助信息 |
| 6-2 | 性能建模 | 创建算子性能模型 | 理论性能数据输出 |
| 6-3 | 调用 msOpGen 工程 | 通过 msKPP 调用 tiling 函数 | tiling 结果正确 |
| 6-4 | 自动调优 | `autotune()` 接口 | 最优 tiling 参数 |

---

### Track 7: op_ut_run — UT 测试 (优先级: 低)

| 序号 | 验证项 | 操作 | 预期 |
|------|--------|------|------|
| 7-1 | 工具版本检查 | `op_ut_run --help` | 输出帮助信息 |
| 7-2 | UT 测试执行 | 运行算子 UT 测试用例 | 测试通过 |

---

## 四、典型验证场景 (End-to-End)

### 场景 A: Ascend C 自定义 AddCustom 算子 全流程

```
1. msOpGen 创建 AddCustom C++ 工程
2. 开发 AddCustom kernel (x + y = z, fp16)
3. 编译部署算子
4. msOpST 生成测试用例并执行
5. msSanitizer 内存 + 竞争检测
6. msProf 采集性能数据
7. msDebug 设置断点调试 (可选, 需特殊驱动)
```

### 场景 B: PyTorch 自定义算子测试

```
1. 基于 Ascend C 开发自定义算子
2. PyTorch 适配层 (OpPlugin)
3. msSanitizer 检测 PyTorch 调用路径
4. msProf 性能数据采集
```

### 场景 C: Triton 算子测试 (需 triton-ascend)

```
1. 编写 Triton kernel
2. msSanitizer 检测 Triton 算子
   export TRITON_ALWAYS_COMPILE=1
   export PYTORCH_NO_NPU_MEMORY_CACHING=1
3. msProf 性能对比
```

---

## 五、执行顺序建议

| 阶段 | 内容 | 预估时间 |
|------|------|----------|
| 0 | 环境检查 (env-check.sh) | 10 min |
| 1 | Track 1: msOpGen (创建 + 编译 AddCustom) | 30 min |
| 2 | Track 2: msOpST (ST 测试) | 30 min |
| 3 | Track 3: msSanitizer (异常检测 4 项) | 45 min |
| 4 | Track 5: msProf (性能采集) | 30 min |
| 5 | Track 4: msDebug (需特殊驱动) | 30 min |
| 6 | Track 6/7: msKPP + op_ut_run | 30 min |
| **合计** | | **~3.5h** |

---

## 六、目录结构

```
cann-opdev-tools/
├── README.md                     ← 本文件
├── env-check.sh                  ← 环境检查脚本
├── ops/
│   └── add_custom/
│       ├── add_custom.json       ← 算子原型定义
│       ├── kernel/               ← Ascend C kernel 代码
│       └── testcase/             ← msOpST 测试用例
├── scripts/
│   ├── 01-msopgen-create.sh      ← Track 1 验证脚本
│   ├── 02-msopst-test.sh         ← Track 2 验证脚本
│   ├── 03-mssanitizer-check.sh   ← Track 3 验证脚本
│   ├── 04-msdebug-debug.sh       ← Track 4 验证脚本
│   ├── 05-msprof-perf.sh         ← Track 5 验证脚本
│   ├── 06-mskpp-design.sh        ← Track 6 验证脚本
│   └── 07-op_ut_run-test.sh      ← Track 7 验证脚本
├── results/                      ← 验证结果存放
└── reports/                      ← 验证报告
```

---

## 七、注意事项

1. **安全**: 所有工具均应使用普通用户执行，不使用 root
2. **umask**: 执行前确认 `umask >= 0027`
3. **msDebug 特殊要求**: 需要 `--debug` 或 `--full` 模式安装的 NPU 驱动，且需 `echo 1 > /proc/debug_switch` 打开调试通道
4. **Triton 场景**: 需额外安装 triton-ascend 插件，设置 `TRITON_ALWAYS_COMPILE=1` 和 `PYTORCH_NO_NPU_MEMORY_CACHING=1`
5. **SoC 版本**: 910B2C 对应的 compute_unit 参数为 `ai_core-Ascend910B2` (需通过 `npu-smi info` 确认 Chip Name)
6. **临时文件**: 工具运行过程中会在当前目录生成临时文件/日志，运行结束后建议清理
