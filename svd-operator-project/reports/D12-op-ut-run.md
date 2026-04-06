# D-12: op_ut_run 测试结果

## 工具可用性
- op_ut_run 路径: /usr/local/Ascend/cann-8.5.0/python/site-packages/op_test_frame/scripts/op_ut_run
- 依赖: coverage (已安装), op_test_frame (CANN 内置)
- 状态: **需要 ADK Simulator (未安装)**

## 运行结果
- op_ut_run 启动成功, 但因缺少 simulator_lib_path 导致 run_cfg 未初始化
- 错误: UnboundLocalError: cannot access local variable run_cfg
- 根因: ADK simulator 未安装 (~/.mindstudio/huawei/adk/ 不存在)

## 替代方案
- 实际硬件测试: 通过 Python ctypes 调用 aclnnSvdFusedLinear (Step 5)
- 8/8 测试用例全部通过 (覆盖多种 shape 配置)
- msSanitizer 3 模式全部 0 errors (Step 4)

## msDebug 信息
- msDebug 路径: /usr/local/Ascend/cann-8.5.0/bin/msdebug
- 版本: msdebug version 1.1.0-0517a29 (lldb 15.0.4)
- 状态: 可用 (交互式调试器, 需 SSH 终端手动操作)
