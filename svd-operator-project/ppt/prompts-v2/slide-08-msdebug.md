# Slide 8: msDebug — NPU 断点调试器

## 提示词

请生成一张 PPT 页面，详细介绍 CANN 工具 msDebug，要求如下：

**标题**: 工具 ⑤ msDebug — NPU 断点调试器

**左侧 — 功能介绍**:
- **是什么**: msDebug 是基于 LLDB 架构的 NPU 调试器
- **能做什么**:
  - 支持 Ascend C Kernel 代码的断点调试
  - 查看 LocalTensor / GlobalTensor 的内容
  - 单步执行、变量监视、调用栈查看
  - 支持条件断点和数据断点
- **适用场景**: Kernel 运行结果异常时，精确定位出错位置

**右侧 — 核心用法**:
```bash
# 启动调试
msdebug -- python3 run_op.py

# 调试交互
(msdebug) break svd_fused_linear   # 设置断点
(msdebug) run                       # 运行程序
(msdebug) print xLocal              # 打印变量
(msdebug) next                      # 单步执行
(msdebug) backtrace                 # 查看调用栈
(msdebug) continue                  # 继续运行
(msdebug) quit                      # 退出
```

**底部 — 常用命令速查**:
| 命令 | 功能 |
|------|------|
| break <函数名> | 设置断点 |
| run | 启动运行 |
| next / step | 单步跳过 / 单步进入 |
| print <变量> | 打印变量值 |
| frame variable | 查看当前帧所有变量 |
| backtrace | 查看完整调用栈 |

**注意事项**: 需要 Kernel 编译时带 `-g` 调试符号

**视觉要求**:
- 左右分栏
- 右侧调试交互用终端风格（黑底绿字）
- 底部命令表简洁紧凑
- 整体强调"替代 printf 大法"
