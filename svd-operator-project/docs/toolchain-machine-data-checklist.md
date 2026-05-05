# CANN 工具链上机执行数据采集清单

> 目的：为 PPT 中 Slide 4-9 的基础工具介绍补齐真实上机证据，确保讲解从“工具概念”变成“可执行、可验证、可复现”的实证流程。

---

## 0. 基础环境信息

| 检查项 | 采集命令/动作 | 输出文件 | 状态 |
|---|---|---|---|
| CANN 环境变量 | `env | grep -E 'ASCEND|CANN'` | `reports/env-ascend.txt` | [ ] |
| 工具路径 | `which msopgen msopst mssanitizer msprof msdebug op_ut_run msleaks` | `reports/tool-paths.txt` | [ ] |
| 工具版本/帮助 | 分别执行 `--help` 或 `--version` | `reports/*-help.txt` | [ ] |
| SoC 信息 | 记录实际芯片/SoC，例如 `Ascend910B2` | `reports/soc-info.txt` | [ ] |

---

## 1. msOpGen：JSON → 工程骨架

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| AddCustom JSON | 保存 `ops/add_custom/add_custom.json` | `reports/add_custom.json.copy` | 证明输入接口定义 | [ ] |
| 真实生成命令 | 记录完整 `msopgen gen` 命令 | `reports/msopgen-command.txt` | 证明命令可复现 | [ ] |
| 生成日志 | `msopgen gen ... > reports/msopgen-gen.log 2>&1` | `reports/msopgen-gen.log` | 判断生成是否成功 | [ ] |
| 生成目录树 | `find reports/AddCustom_gen -maxdepth 4 -type f | sort` | `reports/msopgen-tree.txt` | 证明工程结构 | [ ] |
| 关键文件截图/路径 | 检查 `build.sh`、`op_kernel/add_custom.cpp`、`op_kernel/CMakeLists.txt`、`framework/`、`scripts/install.sh` | `reports/msopgen-key-files.txt` | 支撑 Slide 4 文件说明 | [ ] |

### 通过标准

- `msopgen gen` 返回码为 0。
- 生成目录存在。
- 至少能找到：
  - `build.sh`
  - `op_kernel/add_custom.cpp`
  - `op_kernel/CMakeLists.txt`
  - `framework/`
  - `scripts/install.sh`

### 失败后优先排查

1. JSON 字段是否合规。
2. `-f pytorch`、`-c ai_core-Ascend910B2`、`-lan cpp` 参数是否正确。
3. CANN 环境变量是否已加载。
4. 输出目录是否有权限。

---

## 2. build.sh：工程是否能进入构建阶段

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| 编译命令 | `cd reports/AddCustom_gen && bash build.sh` | `reports/build-command.txt` | 记录构建入口 | [ ] |
| 编译日志 | `bash build.sh 2>&1 | tee ../build.log` | `reports/build.log` | 判断编译成功/失败 | [ ] |
| 编译产物 | `find reports/AddCustom_gen -name '*.so' -o -name '*.o'` | `reports/build-artifacts.txt` | 证明有构建产物 | [ ] |

### 通过标准

- `build.sh` 执行完成。
- 找到 `.so`、`.o` 或算子构建产物。

### 失败后优先排查

1. 是否已补齐 Kernel 代码。
2. CANN 编译器路径是否正确。
3. `CPLUS_INCLUDE_PATH` 是否缺失。
4. `op_kernel/CMakeLists.txt` 是否包含源文件。

---

## 3. msSanitizer：运行时安全检测

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| 目标程序路径 | 定位可运行二进制，如 `ascendc_kernels_bbit` 或 `run_add_custom` | `reports/sanitizer-target.txt` | 证明检测对象 | [ ] |
| memcheck 日志 | `mssanitizer -t memcheck -- <target>` | `reports/sanitizer-memcheck-stdout.log` | 检查越界/非法访问 | [ ] |
| racecheck 日志 | `mssanitizer -t racecheck -- <target>` | `reports/sanitizer-racecheck-stdout.log` | 检查数据竞争 | [ ] |
| initcheck 日志 | `mssanitizer -t initcheck -- <target>` | `reports/sanitizer-initcheck-stdout.log` | 检查未初始化读取 | [ ] |
| 原始日志 | 拷贝 `mindstudio_sanitizer_log/*.log` | `reports/*_raw.log` | 保存工具原始证据 | [ ] |
| 错误构造对比 | 人为制造一类错误并修复后重跑 | `reports/sanitizer-before-after.md` | 证明工具能检出问题 | [ ] |

### 通过标准

- `memcheck` 和 `racecheck` 中 `ERROR` 数量为 0。
- `initcheck` 若无错误则记录 0 ERROR；若检出未初始化读，必须记录大小、地址和根因。

### 失败后优先排查

1. `DataCopy` 长度和 GM offset。
2. block/core 切分是否导致输出重叠。
3. 临时 buffer 是否初始化。
4. 是否清理旧日志后重跑。

---

## 4. msOpST：系统测试与误差报告

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| `.ini` 配置 | 保存测试 shape/dtype/阈值配置 | `reports/add_custom_st.ini` | 证明测试输入 | [ ] |
| create 日志 | `msopst create -i add_custom_st.ini -out reports/msopst_testcase` | `reports/msopst-create.log` | 证明用例生成 | [ ] |
| 生成 case | `find reports/msopst_testcase -name '*.json'` | `reports/msopst-cases.txt` | 证明测试用例存在 | [ ] |
| run/ascendc_test 日志 | `msopst run ...` 或 `msopst ascendc_test ...` | `reports/msopst-run.log` | 证明测试执行 | [ ] |
| 误差报告 | 保存 max_abs_err、max_rel_err、PASS/FAIL | `reports/msopst-error-report.txt` | 支撑 Slide 17 | [ ] |

### 通过标准

- 测试用例生成成功。
- 每个 Case 返回 PASS。
- 误差低于配置阈值。

### 失败后优先排查

1. 算子是否已注册/可加载。
2. shape、dtype、format 是否与 JSON 一致。
3. golden 逻辑是否正确。
4. 阈值是否合理。

---

## 5. msProf：性能采集与瓶颈定位

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| 目标程序 | 记录 profiling 的可执行程序 | `reports/msprof-target.txt` | 证明采集对象 | [ ] |
| 采集命令 | `msprof op --output=reports/prof_add_custom --application=<target>` | `reports/msprof-command.txt` | 证明命令可复现 | [ ] |
| msprof 日志 | 保存 stdout/stderr | `reports/msprof.log` | 判断采集是否成功 | [ ] |
| 输出目录树 | `find reports/prof_add_custom -maxdepth 5 -type f` | `reports/msprof-tree.txt` | 定位报告文件 | [ ] |
| 关键指标 | Task Duration、Vector/Cube 指标、timeline 截图 | `reports/msprof-key-metrics.md` | 支撑 Slide 18-19 | [ ] |

### 通过标准

- profiling 输出目录生成。
- 能定位目标 Kernel。
- 能提取耗时和硬件利用率指标。

### 失败后优先排查

1. 目标程序是否能独立运行。
2. `msprof` 参数是否正确。
3. 是否有权限写输出目录。
4. 报告导出步骤是否遗漏。

---

## 6. msDebug：断点调试证据

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| 工具路径 | `which msdebug` 或查 Ascend 安装目录 | `reports/msdebug-path.txt` | 证明工具可用 | [ ] |
| debug_switch | 检查驱动调试开关 | `reports/msdebug-switch.txt` | 证明环境允许调试 | [ ] |
| debug 编译日志 | `bash build.sh --debug` 或等效命令 | `reports/msdebug-build.log` | 证明产物带符号 | [ ] |
| 进入调试截图 | `msdebug -- <target>` | `reports/msdebug-session.txt` | 证明能进入会话 | [ ] |
| 断点证据 | 设置断点、运行、打印变量、调用栈 | `reports/msdebug-breakpoint.md` | 支撑 Slide 8 | [ ] |

### 通过标准

- 能进入调试会话。
- 能命中断点。
- 能打印变量或调用栈。

### 失败后优先排查

1. 是否 debug 编译。
2. 函数名/符号是否被优化或裁剪。
3. `debug_switch` 是否开启。
4. 目标程序和库路径是否正确。

---

## 7. op_ut_run：单元测试回归

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| UT 目录 | 准备 `add_custom_ut/` | `reports/oputrun-ut-tree.txt` | 证明用例存在 | [ ] |
| 输入与 golden | 保存输入构造和 CPU golden 逻辑 | `reports/oputrun-golden.md` | 证明测试可比对 | [ ] |
| 运行日志 | `op_ut_run --soc_version Ascend910B2 --collect_ut add_custom_ut` | `reports/oputrun.log` | 判断测试是否通过 | [ ] |
| 报告文件 | HTML/文本测试报告 | `reports/oputrun-report.*` | 支撑 Slide 9 | [ ] |

### 通过标准

- UT 全部 PASS。
- 报告可打开。
- 失败 Case 能定位到具体输入或误差。

### 失败后优先排查

1. UT 路径是否正确。
2. `soc_version` 是否匹配。
3. 算子是否注册。
4. golden 是否正确。

---

## 8. msleaks：泄漏检测

### 必须采集

| 数据 | 采集命令/动作 | 输出文件 | 用途 | 状态 |
|---|---|---|---|---|
| 目标程序 | 记录被检测程序 | `reports/msleaks-target.txt` | 证明检测对象 | [ ] |
| 运行日志 | `msleaks -- <target>` | `reports/msleaks.log` | 判断是否泄漏 | [ ] |
| 泄漏报告 | 保存泄漏块或无泄漏摘要 | `reports/msleaks-report.txt` | 支撑 Slide 9 | [ ] |

### 通过标准

- 无未释放显存块。
- 若有泄漏，能定位分配路径或调用栈。

### 失败后优先排查

1. 目标程序是否完整退出。
2. NPU 显存分配/释放路径。
3. 异常退出是否导致误报。

---

## 9. 最低必需数据集

如果上机时间有限，至少采集以下 6 类数据：

- [ ] `msopgen-gen.log`
- [ ] `AddCustom_gen` 生成目录树
- [ ] `build.log`
- [ ] `memcheck` / `racecheck` / `initcheck` 三类日志
- [ ] `msOpST` PASS 报告
- [ ] `msProf` 关键指标截图或导出文件

缺少以上数据时，PPT 中对应工具页只能作为概念介绍，不能作为实证展示。
