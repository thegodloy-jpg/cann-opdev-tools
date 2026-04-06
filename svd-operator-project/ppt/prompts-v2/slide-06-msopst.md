# Slide 6: msOpST — 系统测试框架

## 提示词

请生成一张 PPT 页面，详细介绍 CANN 工具 msOpST，要求如下：

**标题**: 工具 ③ msOpST — 系统测试框架

**左侧 — 功能介绍**:
- **是什么**: msOpST 是 CANN 提供的算子系统级功能测试工具
- **能做什么**:
  - 支持多种 Shape、多种数据类型 (dtype) 的组合测试
  - 自动生成 CPU golden 数据作为精度基准
  - 输出详细的精度报告，包括 max_abs_err、max_rel_err
  - 批量执行测试用例，一条命令覆盖所有场景
- **适用场景**: 算子功能开发完成后，验证各种输入形状下的计算正确性

**右侧 — 核心用法**:
```bash
# 基本语法
msopst run -c <配置文件> -d <用例目录> --soc_version <芯片>

# 实际示例
msopst run \
    -c st_cases/SvdFusedLinear/test_config.ini \
    -d st_cases/ \
    --soc_version Ascend910B4
```

**配置文件示例**:
```ini
[case01_small]
input_shape = [(16, 2), (4, 16), (32, 4)]
output_shape = [(32, 2)]
input_dtype = [float16, float16, float16]
atol = 0.001
rtol = 0.05
```

**底部**:
- 输出格式：表格展示每个 Case 的 Shape、max_rel_err、PASS/FAIL
- 亮点："一条命令覆盖多种 Shape 和 dtype 组合"

**视觉要求**:
- 左右分栏
- 配置文件用代码块展示
- 底部画一个简单的测试流程：配置 → 执行 → 报告
