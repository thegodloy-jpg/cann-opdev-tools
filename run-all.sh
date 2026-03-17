#!/bin/bash
###############################################################################
# run-all.sh — CANN 算子开发工具全轨道验证执行器
#
# 用法:
#   bash run-all.sh              # 执行所有 Track (01~07)
#   bash run-all.sh 1            # 只执行 Track 1
#   bash run-all.sh 1 3 5        # 执行 Track 1, 3, 5
#   bash run-all.sh --fix-msopst # 仅执行 msOpST 修复验证
#   bash run-all.sh --all-extra  # 执行所有 Track + 额外脚本
#   bash run-all.sh --help       # 显示帮助
#
# Track 列表:
#   1 — msOpGen      (算子工程创建)
#   2 — msOpST       (ST 测试)
#   3 — msSanitizer  (异常检测)
#   4 — msDebug      (算子调试)
#   5 — msProf       (性能采集)
#   6 — msKPP        (性能建模, CANN 8.x 可能不含)
#   7 — op_ut_run    (UT 测试, 需 absl-py)
###############################################################################

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
SCRIPTS_DIR="$SCRIPT_DIR/scripts"

# ── 颜色定义 ──
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

usage() {
    sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

# ── 参数解析 ──
TRACKS=()
RUN_FIX_MSOPST=false
RUN_EXTRA=false

if [ $# -eq 0 ]; then
    TRACKS=(1 2 3 4 5 6 7)
else
    for arg in "$@"; do
        case "$arg" in
            --help|-h)      usage ;;
            --fix-msopst)   RUN_FIX_MSOPST=true ;;
            --all-extra)    TRACKS=(1 2 3 4 5 6 7); RUN_FIX_MSOPST=true ;;
            [0-9]*)         TRACKS+=("$arg") ;;
            *)              echo "未知参数: $arg"; usage ;;
        esac
    done
fi

# ── 运行时统计 ──
TOTAL_PASS=0
TOTAL_FAIL=0
TOTAL_SKIP=0
TRACK_RESULTS=()   # "TrackN name PASS FAIL SKIP elapsed"

run_track() {
    local t="$1"
    local SCRIPT_FILE
    SCRIPT_FILE=$(ls "$SCRIPTS_DIR"/$(printf "%02d" "$t")-*.sh 2>/dev/null | head -1)

    if [ -z "$SCRIPT_FILE" ]; then
        echo -e "${YELLOW}⚠️  Track $t 脚本不存在，跳过${NC}"
        TRACK_RESULTS+=("Track-$t UNKNOWN 0 0 1 0s")
        return
    fi

    local name
    name=$(basename "$SCRIPT_FILE" .sh | sed 's/^[0-9]*-//')

    echo ""
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BOLD} 🚀 Track $t: $name${NC}  $(date '+%H:%M:%S')"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

    local t_start=$SECONDS
    bash "$SCRIPT_FILE" || true
    local elapsed=$((SECONDS - t_start))

    # 读取 summary.txt 结果
    local SUMMARY_FILE
    SUMMARY_FILE=$(find "$SCRIPT_DIR/results" -path "*track-$t-*" -name "summary.txt" 2>/dev/null | head -1)
    local pass=0 fail=0 skip=0
    if [ -n "$SUMMARY_FILE" ] && [ -f "$SUMMARY_FILE" ]; then
        pass=$(grep -oP 'PASS:\s*\K\d+' "$SUMMARY_FILE" 2>/dev/null || echo 0)
        fail=$(grep -oP 'FAIL:\s*\K\d+' "$SUMMARY_FILE" 2>/dev/null || echo 0)
        skip=$(grep -oP 'SKIP:\s*\K\d+' "$SUMMARY_FILE" 2>/dev/null || echo 0)
    fi

    TOTAL_PASS=$((TOTAL_PASS + pass))
    TOTAL_FAIL=$((TOTAL_FAIL + fail))
    TOTAL_SKIP=$((TOTAL_SKIP + skip))
    TRACK_RESULTS+=("Track-$t $name $pass $fail $skip ${elapsed}s")
}

run_extra_script() {
    local script="$1"
    local label="$2"
    local SCRIPT_FILE="$SCRIPTS_DIR/$script"

    if [ ! -f "$SCRIPT_FILE" ]; then
        echo -e "${YELLOW}⚠️  额外脚本 $script 不存在，跳过${NC}"
        return
    fi

    echo ""
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BOLD} 🔧 额外: $label${NC}  $(date '+%H:%M:%S')"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

    local t_start=$SECONDS
    bash "$SCRIPT_FILE" || true
    local elapsed=$((SECONDS - t_start))
    echo ""
    echo -e "  完成 (${elapsed}s)"
}

# ════════════════════════════════════════════
echo ""
echo -e "${BOLD}============================================${NC}"
echo -e "${BOLD} CANN 算子开发工具 — 全轨道验证${NC}"
echo -e " $(date '+%Y-%m-%d %H:%M:%S')"
if [ ${#TRACKS[@]} -gt 0 ]; then
    echo -e " 执行 Tracks: ${TRACKS[*]}"
fi
[ "$RUN_FIX_MSOPST" = true ] && echo " 额外: fix-msopst-v2.sh"
echo -e "${BOLD}============================================${NC}"

GLOBAL_START=$SECONDS

# ── 执行各 Track ──
for t in "${TRACKS[@]}"; do
    run_track "$t"
done

# ── 执行额外脚本 ──
if [ "$RUN_FIX_MSOPST" = true ]; then
    run_extra_script "fix-msopst-v2.sh" "msOpST 修复验证 (v2)"
fi

GLOBAL_ELAPSED=$((SECONDS - GLOBAL_START))

# ════════════════════════════════════════════
#  最终汇总表
# ════════════════════════════════════════════
echo ""
echo -e "${BOLD}============================================${NC}"
echo -e "${BOLD} 全轨道验证完成 — 汇总${NC}"
echo " $(date '+%Y-%m-%d %H:%M:%S')  总耗时: ${GLOBAL_ELAPSED}s"
echo -e "${BOLD}============================================${NC}"
echo ""
printf "  %-20s  %-5s  %-5s  %-5s  %-8s\n" "Track" "PASS" "FAIL" "SKIP" "耗时"
printf "  %-20s  %-5s  %-5s  %-5s  %-8s\n" "--------------------" "-----" "-----" "-----" "--------"

for entry in "${TRACK_RESULTS[@]}"; do
    read -r tname name pass fail skip elapsed <<< "$entry"
    if [ "$fail" -gt 0 ] 2>/dev/null; then
        printf "  ${RED}%-20s  %-5s  %-5s  %-5s  %-8s${NC}\n" "$tname($name)" "$pass" "$fail" "$skip" "$elapsed"
    elif [ "$skip" -gt 0 ] 2>/dev/null; then
        printf "  ${YELLOW}%-20s  %-5s  %-5s  %-5s  %-8s${NC}\n" "$tname($name)" "$pass" "$fail" "$skip" "$elapsed"
    else
        printf "  ${GREEN}%-20s  %-5s  %-5s  %-5s  %-8s${NC}\n" "$tname($name)" "$pass" "$fail" "$skip" "$elapsed"
    fi
done

printf "  %-20s  %-5s  %-5s  %-5s\n" "--------------------" "-----" "-----" "-----"
printf "  ${BOLD}%-20s  %-5s  %-5s  %-5s${NC}\n" "总计" "$TOTAL_PASS" "$TOTAL_FAIL" "$TOTAL_SKIP"
echo ""

if [ "$TOTAL_FAIL" -gt 0 ]; then
    echo -e "  ${RED}❌ 存在 $TOTAL_FAIL 个失败项，请查看各 Track 的 results/ 目录${NC}"
    exit 1
elif [ "$TOTAL_SKIP" -gt 0 ]; then
    echo -e "  ${YELLOW}⚠️  全部验证完成，$TOTAL_SKIP 项已跳过（环境限制）${NC}"
    exit 0
else
    echo -e "  ${GREEN}✅ 全部验证通过！${NC}"
    exit 0
fi
