# Slide 16: Step 4 — msSanitizer 安全检测

## 提示词

请生成一张 PPT 页面，展示用 msSanitizer 对算子进行安全检测的实操过程，要求如下：

**标题**: Step 4 — msSanitizer 安全检测

**叙事**: "算子跑通了不代表没 Bug，msSanitizer 是上线前的安全网"

**上方 — 执行三种检测**:
```bash
mssanitizer -t memcheck  -- ./svd_fused_bbit
mssanitizer -t racecheck -- ./svd_fused_bbit
mssanitizer -t initcheck -- ./svd_fused_bbit
```

**中部 — 检测结果表**:

| 检测模式 | 检测内容 | 检出错误数 | 日志文件 | 结果 |
|---------|---------|-----------|---------|------|
| memcheck | 内存越界 | **0 errors** | mssanitizer_..._1457234.log | ✅ PASS |
| racecheck | 数据竞争 | **0 errors** | mssanitizer_..._1457649.log | ✅ PASS |
| initcheck | 未初始化 | **0 errors** | mssanitizer_..._1458667.log | ✅ PASS |

**底部 — 注意事项**:
- 检测时出现了 `WARN: 缺少 debug_line 信息`
- 原因：Kernel 编译未带 `-g` 调试符号
- 解决：可用 `-g` 重新编译以启用详细调用栈
- **不影响检测结果**，三项均通过

**视觉要求**:
- 命令用终端风格黑底白字
- 结果表三行全绿（全部 PASS）
- 底部注意事项用黄色/橙色信息框
- 整体传达"安全检测三项全过"的安心感
