# Slide 6: Kernel 实现 — 提示词

## 场景
展示 Ascend C Kernel 的核心数据流和代码结构。

---

## 给 Gemini 的提示词

### 用于生成 PicDoc 数据流架构图

```
你是一个深度学习架构可视化专家。请将以下 NPU Kernel 数据流转换为一张架构图。

内容:
SvdFusedLinear Kernel 数据流:
1. Init() → 初始化 TPipe、队列、Buffer
2. Process() → 逐 tile 循环:
   - CopyIn: GM → UB (加载 x, A, B 的当前块)
   - Compute:
     - t = Mmad(A_tile, x_tile)     ← 投影到低秩空间
     - y_tile = Mmad(B_tile, t)     ← 从低秩空间恢复
     - 关键: t 保留在 UB，不写回 GM！
   - CopyOut: UB → GM (写回 y_tile)

硬件数据流:
GM ──MTE2──→ UB ──→ L0A/L0B ──→ Cube (MatMul) ──→ L0C ──→ UB ──→ Vector ──→ UB ──MTE3──→ GM

要求:
1. 分层架构图（上: 代码逻辑, 下: 硬件映射）
2. 融合优势用绿色高亮（t 留在 UB）
3. 箭头表示数据流方向
4. 标注 Cube / Vector 计算单元
```

### Gemini 预期输出

```
Title: SvdFusedLinear Kernel — Data Flow & Architecture

=== Layer 1: Code Logic ===

┌─────────────────────────────────────────────────────────────┐
│                        Process()                            │
│  ┌──────────┐    ┌─────────────────────────┐    ┌────────┐ │
│  │ CopyIn   │ → │       Compute            │ → │CopyOut │ │
│  │ GM → UB  │    │ t = A · x (UB)          │    │ UB → GM │ │
│  │ (x,A,B)  │    │ y = B · t (UB)          │    │ (y)    │ │
│  └──────────┘    │ ↑ t stays in UB ✓       │    └────────┘ │
│                  └─────────────────────────┘               │
└─────────────────────────────────────────────────────────────┘

=== Layer 2: Hardware Mapping ===

┌────┐     ┌────────┐     ┌───────────┐     ┌──────┐     ┌────┐
│ GM │ MTE2│   UB   │     │ L0A/L0B   │     │ UB   │ MTE3│ GM │
│    │ ──→ │ Buffer │ ──→ │ Scratchpad│ ──→ │Buffer│ ──→ │    │
└────┘     └───┬────┘     └─────┬─────┘     └──────┘     └────┘
               │                │
               │         ┌──────┴──────┐
               └────────→│  Cube Unit  │
                         │  (MatMul)   │
                         │  t = A @ x  │
                         │  y = B @ t  │
                         └─────────────┘

=== Fusion Highlight (Green Box) ===
┌────────────────────────────────────────────────────────┐
│ 🟢 Intermediate tensor 't' never touches Global Memory │
│    → Saves 1 GM write + 1 GM read per forward pass     │
└────────────────────────────────────────────────────────┘
```

---

## 给 NotebookLM 的完整页面描述

```
Slide 6: 写 Kernel (Ascend C)

叙事核心: "第一次用 Ascend C 写矩阵乘法"

核心代码逻辑:
- Init(): 初始化 TPipe、队列、Buffer
- Process(): 逐 tile 循环
  - CopyIn: GM → UB (加载 x, A, B)
  - Compute: 
    - t = Mmad(A_tile, x_tile) — 投影到低秩空间
    - y_tile = Mmad(B_tile, t) — 从低秩空间恢复
    - 融合核心: t 保留在 UB，不写回 GM！
  - CopyOut: UB → GM (只写 y)

硬件数据流:
GM → (MTE2) → UB → L0A/L0B → Cube (MatMul) → L0C → UB → (MTE3) → GM

配图需求:
- 分层架构图
- 上层: 代码逻辑 (Init/CopyIn/Compute/CopyOut)
- 下层: 硬件映射 (GM/UB/Cube)
- 绿色高亮: t 保留在 UB，不落 GM
```

---

## Mermaid 数据流图（可选）

```mermaid
graph LR
    subgraph Global Memory
        X[x: input]
        A[mat_a: A matrix]
        B[mat_b: B matrix]
        Y[y: output]
    end
    
    subgraph Unified Buffer
        XL[xLocal]
        AL[aLocal]
        BL[bLocal]
        TL[tLocal<br/>中间结果]
        YL[yLocal]
    end
    
    subgraph Cube Unit
        M1[Mmad: t = A·x]
        M2[Mmad: y = B·t]
    end
    
    X -->|MTE2| XL
    A -->|MTE2| AL
    B -->|MTE2| BL
    
    AL --> M1
    XL --> M1
    M1 --> TL
    
    BL --> M2
    TL -->|stay in UB| M2
    M2 --> YL
    
    YL -->|MTE3| Y
    
    style TL fill:#50C878,color:white
    linkStyle 7 stroke:#50C878,stroke-width:2px
```
