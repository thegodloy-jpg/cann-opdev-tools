# Slide 14: Step 2 — 编写 Kernel 核心代码

## 提示词

请生成一张 PPT 页面，展示编写 Ascend C Kernel 核心代码的过程，要求如下：

**标题**: Step 2 — 编写 Kernel 核心代码 (Ascend C)

**左侧 — 代码结构**:
```cpp
class SvdFusedLinear {
public:
    __aicore__ void Init(
        GM_ADDR x, GM_ADDR a,
        GM_ADDR b, GM_ADDR y);
    __aicore__ void Process();
private:
    __aicore__ void CopyIn(int32_t idx);
    __aicore__ void Compute(int32_t idx);
    __aicore__ void CopyOut(int32_t idx);
    
    // TPipe 管理数据队列
    TPipe pipe;
    TQue<QuePosition::VECIN, 1> inQueue;
    TQue<QuePosition::VECOUT, 1> outQueue;
};
```

**右侧 — 关键设计点** (用卡片列表):

1. **TPipe 数据流管理**
   - 使用 CANN TPipe 框架管理 GM ↔ UB 数据搬移
   - 自动处理 ping-pong 缓冲

2. **Tile 分块策略**
   - 将大矩阵切分为 tile 块逐块处理
   - 每个 tile 独立完成"搬入 → 计算 → 搬出"

3. **Compute 核心逻辑** (当前实现 — 标量循环):
   ```cpp
   // 当前：标量 GetValue/SetValue 循环（性能瓶颈）
   for (int i = 0; i < M; i++) {
       for (int j = 0; j < N; j++) {
           float sum = 0;
           for (int k = 0; k < K; k++) {
               sum += (float)aLocal.GetValue(i * K + k)
                    * (float)bLocal.GetValue(k * N + j);
           }
           outLocal.SetValue(i * N + j, (half)sum);
       }
   }
   // 理想：应使用 Matmul API 调用 Cube 单元
   ```

4. **中间结果留 UB**
   - t = A·x 的结果 t 保留在 UB
   - y = B·t 直接从 UB 读取 t
   - 实现融合优化的核心

5. **精度处理**
   - half 类型不支持标量乘法
   - 使用 float 中间累加保证精度

**视觉要求**:
- 左侧代码用深色代码编辑器风格
- 右侧用 4 个彩色卡片竖向排列
- 整体布局清晰，代码不要太密
