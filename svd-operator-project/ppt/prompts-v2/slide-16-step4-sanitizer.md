# Slide 16: Step 4 — msSanitizer 安全检测

## 提示词

请生成一张 PPT 页面，展示 msSanitizer 安全检测的实际结果，要求如下：

> 注：msSanitizer 的三种模式和命令已在 Slide 5 介绍，此页聚焦于实际检测结果

**标题**: Step 4 — msSanitizer 安全检测结果

**叙事**: "算子跑通了不代表没 Bug，用 Slide 5 介绍的三种模式分别检测"

**核心内容 — 检测结果表**:

| 检测模式 | 检测内容 | 检出错误数 | 日志文件 | 结果 |
|---------|---------|-----------|---------|------|
| memcheck | 内存越界 | **0 errors** | mssanitizer_..._1457234.log | ✅ PASS |
| racecheck | 数据竞争 | **0 errors** | mssanitizer_..._1457649.log | ✅ PASS |
| initcheck | 未初始化 | **0 errors** | mssanitizer_..._1458667.log | ✅ PASS |

**底部 — 注意事项** (黄色信息框):
- 检测时出现了 `WARN: 缺少 debug_line 信息`
- 原因：Kernel 编译未带 `-g` 调试符号
- **不影响检测结果**，三项均通过
- 建议：可用 `-g` 重新编译以启用详细调用栈

**视觉要求**:
- 结果表为页面主体，三行全绿（全部 PASS）
- 底部注意事项用黄色/橙色信息框
- 整体传达"安全检测三项全过"的安心感
- 页面上方可引用"参见 Slide 5 了解三种模式详情"
