# D-11: msDebug 使用说明

## 工具可用性
msDebug 为交互式调试器，需要终端交互，不支持通过 plink 非交互式执行。

## 使用步骤（需 SSH 终端登录后手动执行）

```bash
# 1. 设置环境
source /usr/local/Ascend/cann-8.5.0/bin/setenv.bash
export LD_LIBRARY_PATH=...

# 2. 启动 msDebug
msdebug -- python3 /root/svd-operator-project/run_op.py

# 3. 设置断点并运行
(msdebug) break svd_fused_linear
(msdebug) run

# 4. 检查变量
(msdebug) print xLocal
(msdebug) print tLocal
(msdebug) print yLocal

# 5. 单步执行
(msdebug) next
(msdebug) step

# 6. 退出
(msdebug) quit
```

## 备注
- debug_switch 状态: 检查 /proc/debug_switch
- 需要 --debug 编译: bash build.sh --debug
