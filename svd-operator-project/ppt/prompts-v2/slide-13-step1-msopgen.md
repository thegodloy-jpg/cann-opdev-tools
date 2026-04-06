# Slide 13: Step 1 — 用 msOpGen 搭建工程

## 提示词

请生成一张 PPT 页面，展示用 msOpGen 搭建 SVD 融合算子工程的实际成果，要求如下：

> 注：msOpGen 的命令和参数已在 Slide 4 介绍，此页聚焦于实际输入和输出结果

**标题**: Step 1 — 用 msOpGen 搭建工程骨架

**左侧 — 我的 JSON 算子定义** (实际输入):
```json
[{
    "op": "SvdFusedLinear",
    "language": "cpp",
    "input_desc": [
        {"name": "x",     "format": ["ND"], "type": ["float16"]},
        {"name": "mat_a", "format": ["ND"], "type": ["float16"]},
        {"name": "mat_b", "format": ["ND"], "type": ["float16"]}
    ],
    "output_desc": [
        {"name": "y", "format": ["ND"], "type": ["float16"]}
    ]
}]
```
说明：3 个输入 (x, mat_a, mat_b) + 1 个输出 (y)，全部 float16 ND 格式

**右侧 — 生成的工程目录树** (实际输出):
```
SvdFusedLinear/
├── CMakeLists.txt          # 构建配置
├── build.sh                # 编译脚本
├── op_kernel/
│   └── svd_fused_linear.cpp  # Kernel 代码 ← 需要填充
├── op_host/
│   ├── svd_fused_linear.cpp  # Host 代码 (Tiling)
│   └── svd_fused_linear_tiling.h
├── framework/              # 框架适配
└── scripts/
    └── install.sh          # 部署脚本
```

**底部感受**: "一条命令，5 秒钟，从 JSON 到完整工程。接下来只需填充 op_kernel/ 里的核心计算逻辑"

**视觉要求**:
- 左右分栏：左 JSON(输入) → 右 目录树(输出)
- JSON 用代码编辑器风格
- 目录树用文件管理器图标
- 底部引号框展示感受
