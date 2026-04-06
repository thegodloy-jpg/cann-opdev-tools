# Slide 5: msSanitizer — NPU 安全检测器

## 提示词

请生成一张 PPT 页面，详细介绍 CANN 工具 msSanitizer，要求如下：

**标题**: 工具 ② msSanitizer — NPU 安全检测器

**上方 — 功能介绍**:
- **是什么**: msSanitizer 是 NPU 专用的运行时安全检测工具
- **能做什么**: 在算子运行过程中自动检测内存错误、数据竞争和未初始化变量
- **适用场景**: 算子编译通过后、上线部署前的安全检查环节

**中部 — 三种检测模式** (用卡片式布局):

| 模式 | 检测内容 | 命令 |
|------|---------|------|
| **memcheck** | 内存越界读写、非法地址访问、缓冲区溢出 | `mssanitizer -t memcheck -- <程序>` |
| **racecheck** | 多核/多线程数据竞争、共享资源冲突 | `mssanitizer -t racecheck -- <程序>` |
| **initcheck** | 使用未初始化的变量、未赋值就读取 | `mssanitizer -t initcheck -- <程序>` |

**底部 — 输出说明**:
- 检测通过时输出：`ERROR SUMMARY: 0 errors`
- 检测失败时输出：具体的错误位置、访问类型、涉及的内存地址
- 注意事项：如出现 `WARN: 缺少 debug_line 信息`，可用 `-g` 重新编译启用调用栈

**视觉要求**:
- 三种模式用三个平行卡片展示，分别用红(memcheck)、黄(racecheck)、蓝(initcheck)标识
- 每个卡片包含模式名 + 检测内容 + 命令行
- 底部强调语："上线前的安全网 — 发现隐藏 Bug"
