# Slide 4: CANN 工具链 — 提示词

## 场景
快速介绍 7 个算子开发工具，建立全景认知。

---

## 给 Gemini 的提示词

### 用于生成 PicDoc 工具总览表

```
你是一个学术 PPT 配图专家。请将以下 CANN 算子开发工具链转换为一张带图标的总览表。

内容:
| 工具 | 一句话功能 | 我会在哪个阶段用到 |
|------|-----------|-----------------|
| msOpGen | JSON → 完整工程骨架 | 搭建项目 |
| msOpST | 自动化多 case 测试 | 验证正确性 |
| msSanitizer | NPU 内存/竞争检测 | 发现隐藏 Bug |
| msProf | 性能采集与分析 | 定位瓶颈+验证优化 |
| msDebug | NPU 上断点调试 | 排查运行时问题 |
| op_ut_run | UT 单元测试框架 | 最终验收 |
| msleaks | 内存泄漏检测 | 安全性保证 |

要求:
1. 表格形式，每行左侧添加工具图标
2. 阶段列用不同颜色编码（搭建=蓝，测试=绿，调试=橙，性能=紫）
3. 底部添加: "接下来，我会在实操的每个阶段逐一展示这些工具怎么帮到我"
4. 学术简洁风格
```

### Gemini 预期输出

```
Title: CANN Operator Development Toolchain — My Arsenal

Table Layout:
┌──────────────┬───────────────────────────┬─────────────────────┐
│ Tool         │ One-Line Description      │ Stage               │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 🔧 msOpGen   │ JSON → Project Scaffold   │ 🔵 Setup            │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 🧪 msOpST    │ Multi-case Auto Testing   │ 🟢 Validation       │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 🛡️ msSanitizer│ Memory/Race Detection    │ 🟢 Validation       │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 📊 msProf    │ Profiling & Analysis      │ 🟣 Performance      │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 🐛 msDebug   │ NPU Breakpoint Debugging  │ 🟠 Debugging        │
├──────────────┼───────────────────────────┼─────────────────────┤
│ ✅ op_ut_run │ UT Framework              │ 🟢 Validation       │
├──────────────┼───────────────────────────┼─────────────────────┤
│ 💧 msleaks   │ Memory Leak Detection     │ 🟢 Validation       │
└──────────────┴───────────────────────────┴─────────────────────┘

Color Legend:
- 🔵 Setup (Blue): Project scaffolding
- 🟢 Validation (Green): Testing & safety
- 🟠 Debugging (Orange): Runtime issues
- 🟣 Performance (Purple): Optimization

Footer:
"Next: I'll demonstrate each tool in the hands-on journey →"
```

---

## 给 NotebookLM 的完整页面描述

```
Slide 4: CANN 工具链 — 我的武器库

叙事核心: 快速认识工具，不展开细节

内容:
- 一张总览表，7 个工具
- 每个工具用一句话描述功能
- 标注每个工具会在哪个阶段用到

工具表:
| 工具 | 功能 | 阶段 |
|------|------|------|
| msOpGen | JSON → 工程骨架 | 搭建项目 |
| msOpST | 多 case 自动测试 | 验证正确性 |
| msSanitizer | 内存/竞争检测 | 发现 Bug |
| msProf | 性能采集分析 | 定位瓶颈 |
| msDebug | 断点调试 | 排查问题 |
| op_ut_run | UT 框架 | 最终验收 |
| msleaks | 泄漏检测 | 安全保证 |

底部引导语:
"接下来，我会在实操的每个阶段逐一展示这些工具怎么帮到我"

配图需求:
- 表格，每行左侧有工具图标
- 阶段列用颜色编码
```

---

## Mermaid 流程图（可选）

```mermaid
graph LR
    subgraph Setup
        A[msOpGen<br/>JSON→骨架]
    end
    subgraph Develop
        B[Kernel 实现]
        C[Build 编译]
    end
    subgraph Validate
        D[msSanitizer<br/>内存检测]
        E[msOpST<br/>多case测试]
        F[op_ut_run<br/>UT验收]
    end
    subgraph Optimize
        G[msProf<br/>性能分析]
        H[msDebug<br/>断点调试]
    end
    
    A --> B --> C --> D --> E
    E --> G
    G -->|发现问题| H
    H -->|修复| C
    E --> F
    
    style A fill:#4A90D9,color:white
    style D fill:#50C878,color:white
    style E fill:#50C878,color:white
    style F fill:#50C878,color:white
    style G fill:#7B68EE,color:white
    style H fill:#FF8C42,color:white
```
