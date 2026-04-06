# Slide 4: msOpGen — 算子工程生成器

## 提示词

请生成一张 PPT 页面，详细介绍 CANN 工具 msOpGen，要求如下：

**标题**: 工具 ① msOpGen — 算子工程生成器

**左侧 — 功能介绍**:
- **是什么**: msOpGen 是 CANN Toolkit 提供的算子工程脚手架工具
- **能做什么**:
  - 根据 JSON 算子定义自动生成完整工程目录
  - 支持 PyTorch / TensorFlow / ONNX 框架适配代码
  - 支持 AI Core / AI CPU / AI Vector Core 编程范式
  - 生成 CMake 构建系统、安装脚本、测试框架

**右侧 — 核心用法**:
```bash
# 基本语法
msopgen gen -i <算子定义.json> -f <框架> -c <芯片> -lan cpp -out <输出目录>

# 完整示例
msopgen gen \
    -i svd_fused_linear.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./SvdFusedLinear
```

**参数说明表**:
| 参数 | 说明 | 可选值 |
|------|------|--------|
| -i | 输入 JSON 文件 | 算子定义文件路径 |
| -f | 目标框架 | pytorch, tensorflow, onnx |
| -c | 目标芯片 | ai_core-Ascend910B2 等 |
| -lan | 编程语言 | cpp (Ascend C) |
| -out | 输出目录 | 工程输出路径 |

**底部亮点**: 手动搭建 30 分钟 → msOpGen 自动生成 **< 5 秒**

**视觉要求**:
- 左右分栏布局
- 代码块用深色背景 + 等宽字体
- 底部用醒目的对比条展示"30 min → 5 sec"
