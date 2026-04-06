# Slide 20: 踩坑记录

## 提示词

请生成一张 PPT 页面，展示开发过程中的 8 个关键踩坑记录，要求如下：

**标题**: 我的踩坑记录 — 出错不可怕，记录下来帮你少走弯路

**核心内容 — 踩坑卡片表**:

| 编号 | 现象 | 根因 | 解决方案 |
|------|------|------|---------|
| P-1 | ccec 编译器拒绝 `half * half` 标量运算 | AscendC 的 half 类型不支持直接标量乘法 | 改用 float 中间累加：`float acc += (float)a * (float)b` |
| P-2 | `torch_npu` 找不到 `_npu_native_forward` API | PyTorch 2.8 接口变更 | 用 ctypes 直接调用 `libcust_opapi.so` ACLNN API |
| P-3 | 编译报 `cstdint not found` | 编译器头文件路径缺失 | 设置 `CPLUS_INCLUDE_PATH` 环境变量 |
| P-4 | 找不到 msSanitizer 命令 | 命令拼写问题 | 正确路径为小写 `mssanitizer` |
| P-5 | `torch.mm` 触发 inductor 编译风暴 (>10min) | PyTorch 2.x 动态编译机制 | 设置 `TORCHDYNAMO_DISABLE=1` |
| P-6 | 融合算子比原始大矩阵乘法慢 14× | 标量循环实现，Cube 利用率 0% | 需改用 Cube MatMul API |
| P-7 | tileLength 调参无效 (< 1% 差异) | 瓶颈在计算指令本身 | 先保证用对硬件单元再调参 |
| P-8 | ACLNN matmul 首次调用编译 >10 分钟 | CANN JIT 编译机制 | 用 msProf 采集数据而非实时基准 |

**底部总结** (高亮框):
> **核心教训**: 先保证用对硬件单元 (Cube vs Vector vs Scalar)，再谈其他优化

**视觉要求**:
- 每个坑用紧凑的卡片/行展示
- 编号 P-1 到 P-8 用不同颜色标签
- 表格紧凑但信息完整
- 底部教训用醒目的黄色/橙色框
- 字号可适当缩小以容纳全部 8 条
