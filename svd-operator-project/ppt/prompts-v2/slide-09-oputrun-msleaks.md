# Slide 9: op_ut_run & msleaks

## 提示词

请生成一张 PPT 页面，同时介绍两个 CANN 工具：op_ut_run 和 msleaks，要求如下：

**标题**: 工具 ⑥⑦ op_ut_run & msleaks

**左半页 — op_ut_run 单元测试框架**:

**功能介绍**:
- **是什么**: CANN 内置的算子单元测试框架
- **能做什么**:
  - 支持 Python 编写测试用例
  - 自动化精度测试和性能测试
  - 生成 HTML 格式测试报告
  - 支持代码覆盖率统计
- **适用场景**: 算子开发完成后的系统化回归验收

**核心用法**:
```bash
op_ut_run \
    --soc_version Ascend910B4 \
    --collect_ut ut_cases/SvdFusedLinear/ \
    --report ./ut_report/
```

**依赖**: 需要 ADK Simulator 环境（或真实 NPU 硬件）

---

**右半页 — msleaks 内存泄漏检测**:

**功能介绍**:
- **是什么**: NPU 显存泄漏检测工具
- **能做什么**:
  - 监控 NPU 显存的分配和释放
  - 报告未释放的内存块及其分配位置
  - 标记泄漏源头
- **适用场景**: 长时间运行或循环调用算子时的内存安全检查

**核心用法**:
```bash
msleaks -- python3 run_op.py
```

**输出**:
- 通过：`No memory leaks detected`
- 失败：列出每个泄漏块的大小、分配函数、调用栈

**视觉要求**:
- 左右对称分栏，中间用竖线分隔
- 两个工具各自独立的卡片样式
- 底部统一总结："最终验收和安全保证"
