# Slide 13: Step 1 — 用 msOpGen 搭建工程

## 提示词

请生成一张 PPT 页面，展示用 msOpGen 搭建 SVD 融合算子工程的实操过程，要求如下：

**标题**: Step 1 — 用 msOpGen 搭建工程骨架

**左上 — JSON 算子定义文件**:
```json
[{
    "op": "SvdFusedLinear",
    "language": "cpp",
    "input_desc": [
        {"name": "x",     "param_type": "required",
         "format": ["ND"], "type": ["float16"]},
        {"name": "mat_a", "param_type": "required",
         "format": ["ND"], "type": ["float16"]},
        {"name": "mat_b", "param_type": "required",
         "format": ["ND"], "type": ["float16"]}
    ],
    "output_desc": [
        {"name": "y", "param_type": "required",
         "format": ["ND"], "type": ["float16"]}
    ]
}]
```

**右上 — 执行命令**:
```bash
msopgen gen \
    -i svd_fused_linear.json \
    -f pytorch \
    -c ai_core-Ascend910B2 \
    -lan cpp \
    -out ./SvdFusedLinear
```

**下方 — 生成的工程目录树**:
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

**底部对比条**:
| 项目 | 手动搭建 | msOpGen |
|------|---------|---------|
| 耗时 | ~30 分钟 | **< 5 秒** |
| 出错率 | 高 | 零 |

**视觉要求**:
- 代码块用深色背景
- 目录树用文件管理器风格图标
- 底部对比用 "Before / After" 风格
