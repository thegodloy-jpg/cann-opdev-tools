#!/bin/bash
###############################################################################
# run-all.sh — 依次执行所有 Track 的验证脚本
# 用法: bash run-all.sh [track_number]
#       bash run-all.sh        # 执行所有 Track
#       bash run-all.sh 1      # 只执行 Track 1
#       bash run-all.sh 1 3 5  # 执行 Track 1, 3, 5
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
SCRIPTS_DIR="$SCRIPT_DIR/scripts"

ALL_TRACKS=(1 2 3 4 5 6 7)

if [ $# -gt 0 ]; then
    TRACKS=("$@")
else
    TRACKS=("${ALL_TRACKS[@]}")
fi

echo "============================================"
echo " CANN 算子开发工具 — 全轨道验证"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo " 执行 Tracks: ${TRACKS[*]}"
echo "============================================"

TOTAL_PASS=0
TOTAL_FAIL=0
TOTAL_SKIP=0

for t in "${TRACKS[@]}"; do
    SCRIPT=$(printf "%s/%02d-*.sh" "$SCRIPTS_DIR" "$t")
    SCRIPT_FILE=$(ls $SCRIPT 2>/dev/null | head -1)
    
    if [ -z "$SCRIPT_FILE" ]; then
        echo ""
        echo "⚠️ Track $t 脚本不存在, 跳过"
        continue
    fi
    
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo " 🚀 开始 Track $t: $(basename $SCRIPT_FILE .sh)"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    
    bash "$SCRIPT_FILE" || true
    
    echo ""
done

echo ""
echo "============================================"
echo " 全轨道验证完成"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"
echo ""
echo "各 Track 结果汇总:"
for t in "${TRACKS[@]}"; do
    SUMMARY=$(printf "%s/results/track-%d-*/summary.txt" "$SCRIPT_DIR" "$t")
    SUMMARY_FILE=$(ls $SUMMARY 2>/dev/null | head -1)
    if [ -n "$SUMMARY_FILE" ] && [ -f "$SUMMARY_FILE" ]; then
        PASS=$(grep -oP 'PASS:\s*\K\d+' "$SUMMARY_FILE" 2>/dev/null || echo "0")
        FAIL=$(grep -oP 'FAIL:\s*\K\d+' "$SUMMARY_FILE" 2>/dev/null || echo "0")
        echo "  Track $t: PASS=$PASS FAIL=$FAIL"
    else
        echo "  Track $t: (无结果)"
    fi
done
