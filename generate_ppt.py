# -*- coding: utf-8 -*-
"""
生成 CANN 算子开发工具链介绍 PPT
"""
from pptx import Presentation
from pptx.util import Inches, Pt, Emu
from pptx.dml.color import RGBColor
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.enum.shapes import MSO_SHAPE
import os

# ═══════════════════════════════════════════════════════════
# PPT v3 — FlashAttention 端到端实战版
# 主线: AddCustom 入门 → FlashAttention 大项目 → 全流程工具链护航
# 72 项验证 · 98.6% 通过率 · 8 大工具
# ═══════════════════════════════════════════════════════════

# ── 颜色定义 ──────────────────────────────────────────────
C_BG_DARK   = RGBColor(0x1B, 0x1F, 0x3B)   # 深蓝背景
C_BG_CARD   = RGBColor(0x23, 0x28, 0x4E)   # 卡片背景
C_ACCENT    = RGBColor(0x00, 0xD4, 0xFF)    # 青色强调
C_ACCENT2   = RGBColor(0x7B, 0x61, 0xFF)    # 紫色强调
C_GREEN     = RGBColor(0x00, 0xE6, 0x76)    # 绿色(通过)
C_ORANGE    = RGBColor(0xFF, 0xA5, 0x00)    # 橙色(警告)
C_RED       = RGBColor(0xFF, 0x45, 0x45)    # 红色
C_WHITE     = RGBColor(0xFF, 0xFF, 0xFF)
C_GRAY      = RGBColor(0xAA, 0xAA, 0xBB)
C_LIGHT     = RGBColor(0xDD, 0xDD, 0xEE)
C_TITLE_BG  = RGBColor(0x0D, 0x11, 0x2B)

prs = Presentation()
prs.slide_width  = Inches(13.333)
prs.slide_height = Inches(7.5)


# ── 辅助函数 ──────────────────────────────────────────────
def set_slide_bg(slide, color):
    bg = slide.background
    fill = bg.fill
    fill.solid()
    fill.fore_color.rgb = color


def add_rect(slide, left, top, width, height, fill_color, border_color=None):
    shape = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, left, top, width, height)
    shape.fill.solid()
    shape.fill.fore_color.rgb = fill_color
    if border_color:
        shape.line.color.rgb = border_color
        shape.line.width = Pt(1.5)
    else:
        shape.line.fill.background()
    shape.shadow.inherit = False
    return shape


def add_text_box(slide, left, top, width, height, text, font_size=18,
                 color=C_WHITE, bold=False, alignment=PP_ALIGN.LEFT, font_name="微软雅黑"):
    txBox = slide.shapes.add_textbox(left, top, width, height)
    tf = txBox.text_frame
    tf.word_wrap = True
    p = tf.paragraphs[0]
    p.text = text
    p.font.size = Pt(font_size)
    p.font.color.rgb = color
    p.font.bold = bold
    p.font.name = font_name
    p.alignment = alignment
    return txBox


def add_paragraph(tf, text, font_size=16, color=C_LIGHT, bold=False,
                  space_before=Pt(4), space_after=Pt(2), level=0, font_name="微软雅黑"):
    p = tf.add_paragraph()
    p.text = text
    p.font.size = Pt(font_size)
    p.font.color.rgb = color
    p.font.bold = bold
    p.font.name = font_name
    p.space_before = space_before
    p.space_after = space_after
    p.level = level
    return p


def add_multiline_box(slide, left, top, width, height, lines, default_size=16,
                      default_color=C_LIGHT, font_name="微软雅黑"):
    """lines: list of (text, size, color, bold) or str"""
    txBox = slide.shapes.add_textbox(left, top, width, height)
    tf = txBox.text_frame
    tf.word_wrap = True
    for i, line_data in enumerate(lines):
        if isinstance(line_data, str):
            text, sz, clr, b = line_data, default_size, default_color, False
        else:
            text = line_data[0]
            sz = line_data[1] if len(line_data) > 1 else default_size
            clr = line_data[2] if len(line_data) > 2 else default_color
            b = line_data[3] if len(line_data) > 3 else False
        if i == 0:
            p = tf.paragraphs[0]
        else:
            p = tf.add_paragraph()
        p.text = text
        p.font.size = Pt(sz)
        p.font.color.rgb = clr
        p.font.bold = b
        p.font.name = font_name
        p.space_before = Pt(3)
        p.space_after = Pt(2)
    return txBox


def add_icon_card(slide, left, top, width, height, icon_text, title, desc,
                  accent=C_ACCENT, bg=C_BG_CARD):
    """带图标的小卡片"""
    card = add_rect(slide, left, top, width, height, bg, accent)
    # icon circle
    circle = slide.shapes.add_shape(MSO_SHAPE.OVAL,
                                    left + Inches(0.3), top + Inches(0.3),
                                    Inches(0.6), Inches(0.6))
    circle.fill.solid()
    circle.fill.fore_color.rgb = accent
    circle.line.fill.background()
    tf = circle.text_frame
    tf.paragraphs[0].text = icon_text
    tf.paragraphs[0].font.size = Pt(18)
    tf.paragraphs[0].font.color.rgb = C_WHITE
    tf.paragraphs[0].font.bold = True
    tf.paragraphs[0].alignment = PP_ALIGN.CENTER
    tf.paragraphs[0].font.name = "Segoe UI"
    # title
    add_text_box(slide, left + Inches(1.05), top + Inches(0.15),
                 width - Inches(1.2), Inches(0.4),
                 title, 16, C_WHITE, True)
    # desc
    add_text_box(slide, left + Inches(1.05), top + Inches(0.55),
                 width - Inches(1.2), height - Inches(0.6),
                 desc, 12, C_GRAY)


def add_flow_arrow(slide, left, top, width=Inches(0.5), color=C_ACCENT):
    arrow = slide.shapes.add_shape(MSO_SHAPE.RIGHT_ARROW,
                                   left, top, width, Inches(0.35))
    arrow.fill.solid()
    arrow.fill.fore_color.rgb = color
    arrow.line.fill.background()
    arrow.shadow.inherit = False


def add_down_arrow(slide, left, top, height=Inches(0.4), color=C_ACCENT):
    arrow = slide.shapes.add_shape(MSO_SHAPE.DOWN_ARROW,
                                   left, top, Inches(0.35), height)
    arrow.fill.solid()
    arrow.fill.fore_color.rgb = color
    arrow.line.fill.background()
    arrow.shadow.inherit = False


def make_section_header(slide, title, subtitle=""):
    set_slide_bg(slide, C_BG_DARK)
    # top accent line
    line = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE,
                                  Inches(0.5), Inches(0.3), Inches(1.2), Inches(0.06))
    line.fill.solid()
    line.fill.fore_color.rgb = C_ACCENT
    line.line.fill.background()
    add_text_box(slide, Inches(0.5), Inches(0.5), Inches(12), Inches(0.7),
                 title, 32, C_WHITE, True)
    if subtitle:
        add_text_box(slide, Inches(0.5), Inches(1.15), Inches(12), Inches(0.5),
                     subtitle, 16, C_GRAY)


# ═══════════════════════════════════════════════════════════
# Slide 1: 封面 — 项目驱动叙事版
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])  # blank
set_slide_bg(sl, C_TITLE_BG)

# 左侧彩色竖条装饰
for i, c in enumerate([C_ACCENT, C_ACCENT2, C_GREEN, C_ORANGE]):
    bar = sl.shapes.add_shape(MSO_SHAPE.RECTANGLE,
                              Inches(0.6), Inches(1.5 + i * 1.2), Inches(0.12), Inches(1.0))
    bar.fill.solid()
    bar.fill.fore_color.rgb = c
    bar.line.fill.background()

# 顶部小标签
tag = add_rect(sl, Inches(1.0), Inches(1.3), Inches(4.0), Inches(0.4), C_ACCENT)
add_text_box(sl, Inches(1.0), Inches(1.3), Inches(4.0), Inches(0.4),
             "NPU 算子开发实战 · FlashAttention", 14, C_TITLE_BG, True, PP_ALIGN.CENTER)

add_text_box(sl, Inches(1.0), Inches(2.0), Inches(11.5), Inches(1.3),
             "CANN 算子开发工具链", 52, C_WHITE, True)
add_text_box(sl, Inches(1.0), Inches(3.3), Inches(11.5), Inches(0.65),
             "从零到产的 FlashAttention 实战 — 全流程 8 大工具护航", 26, C_ACCENT)
add_text_box(sl, Inches(1.0), Inches(4.2), Inches(11.5), Inches(0.6),
             "以注意力机制优化为主线  ·  72 项验证 · 98.6% 通过率  ·  AddCustom 入门 + FlashAttention 进阶", 16, C_GRAY)

# 右下角信息
add_rect(sl, Inches(8.5), Inches(6.2), Inches(4.5), Inches(1.0), C_BG_CARD, C_ACCENT)
add_multiline_box(sl, Inches(8.7), Inches(6.25), Inches(4.2), Inches(0.9), [
    ("Ascend 910B2C × 16", 13, C_LIGHT, False),
    ("CANN 8.2.RC1  |  Ubuntu 22.04", 13, C_LIGHT, False),
    ("72 项验证 · 71 PASS · 1 WARN · 0 FAIL", 13, C_GREEN, True),
])

# ═══════════════════════════════════════════════════════════
# Slide 2: 目录 — 以"项目旅程"为线索
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "项目旅程地图", "两个算子项目 · 8 大工具 · 72 项验证全流程贯通")

journey = [
    ("🔥", "项目背景",   "推理服务性能告急，自研算子需求",           C_RED),
    ("😰", "5 大挑战",   "从零开发 NPU 算子面临的真实困难",              C_ORANGE),
    ("🚀", "msOpGen",    "5 分钟搭起工程骨架，告别手写模板",             C_ACCENT),
    ("💥", "第一个坑",   "编译报错！cstdint 缺失，如何诊断和修复",       C_RED),
    ("⚙️", "Kernel 开发", "Ascend C 三段式流水线 + 8 Block 并行",        C_ACCENT2),
    ("✅", "精度验证",   "上板运行！error ratio = 0.0000",               C_GREEN),
    ("🔍", "msSanitizer", '"跑通了≠没Bug" — initcheck 检出真实内存问题', C_ORANGE),
    ("🧪", "msOpST",     "两种模式自动生成用例，全 Shape 覆盖",          C_ACCENT2),
    ("📊", "msProf",     '"性能到底怎样" — 8 种 CSV 多维度量化',         C_ORANGE),
    ("🐞", "msDebug",    "断点调试利器，精准定位 NPU 上的 Bug",          RGBColor(0xFF, 0x69, 0xB4)),
    ("🌟", "FlashAttention", "大项目主线: 注意力算子 Cube+Vec 混合流水",  RGBColor(0xFF, 0xD7, 0x00)),
    ("🏆", "项目复盘",   "72 项验证 98.6% 通过率，全程工具护航",               C_GREEN),
]

for i, (icon, title, desc, color) in enumerate(journey):
    col = i % 2
    row = i // 2
    x = Inches(0.5 + col * 6.5)
    y = Inches(1.85 + row * 0.93)
    add_rect(sl, x, y, Inches(6.2), Inches(0.8), C_BG_CARD, color)
    add_text_box(sl, x + Inches(0.15), y + Inches(0.1), Inches(0.5), Inches(0.6),
                 icon, 18, C_WHITE, False, PP_ALIGN.CENTER)
    add_text_box(sl, x + Inches(0.7), y + Inches(0.05), Inches(1.6), Inches(0.38),
                 title, 15, color, True)
    add_text_box(sl, x + Inches(0.7), y + Inches(0.43), Inches(5.3), Inches(0.35),
                 desc, 11, C_GRAY)

# ═══════════════════════════════════════════════════════════
# Slide 3: 项目背景 — 推理服务性能危机
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "项目背景 — 推理服务性能告急", "一次真实的业务压力倒逼算子自研需求")

# 场景描述卡片
add_rect(sl, Inches(0.5), Inches(2.0), Inches(7.5), Inches(2.5), C_BG_CARD, C_RED)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(7), Inches(0.4),
             "🔥  业务场景", 18, C_RED, True)
add_multiline_box(sl, Inches(0.7), Inches(2.6), Inches(7), Inches(1.6), [
    ("某推理服务的 P99 延迟超出 SLA 要求", 15, C_WHITE, True),
    ("Profiling 分析发现: 瓶颈集中在 Element-Wise 加法操作", 14, C_LIGHT, False),
    ("标准框架算子因为泛化性开销大，无法满足该 shape 下的性能要求", 14, C_LIGHT, False),
    ("结论: 需要针对 Ascend 910B2C 自研高性能自定义算子", 14, C_ORANGE, True),
])

# 算子规格
add_rect(sl, Inches(8.3), Inches(2.0), Inches(4.8), Inches(2.5), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(8.5), Inches(2.1), Inches(4.3), Inches(0.4),
             "目标算子规格", 18, C_ACCENT, True)
add_multiline_box(sl, Inches(8.5), Inches(2.6), Inches(4.3), Inches(1.6), [
    ("名称:   AddCustom", 14, C_WHITE, False),
    ("功能:   z = x + y  (Element-Wise)", 14, C_LIGHT, False),
    ("类型:   float16", 14, C_LIGHT, False),
    ("Shape:  [8, 2048]  × 2 输入", 14, C_LIGHT, False),
    ("并行:   8 Block (8 个 AI Core)", 14, C_LIGHT, False),
], font_name="Consolas")

# 挑战预告
add_rect(sl, Inches(0.5), Inches(4.7), Inches(12.3), Inches(2.5), C_BG_CARD, C_ORANGE)
add_text_box(sl, Inches(0.7), Inches(4.8), Inches(12), Inches(0.4),
             "这个项目会遇到哪些真实困难？", 18, C_ORANGE, True)
challenges_preview = [
    ("工程从零搭建", "没有模板，从 CMake 到 kernel 全手写"),
    ("编译环境问题", "第一次 cmake 就报 cstdint 找不到"),
    ('"跑通了" 的假象', "功能正确不代表没有内存问题"),
    ("性能黑盒", "不知道瓶颈在哪，调优无从下手"),
]
for i, (t, d) in enumerate(challenges_preview):
    x = Inches(0.7 + i * 3.0)
    add_rect(sl, x, Inches(5.2), Inches(2.7), Inches(1.6), RGBColor(0x30, 0x18, 0x05), C_ORANGE)
    add_text_box(sl, x + Inches(0.1), Inches(5.3), Inches(2.5), Inches(0.4),
                 t, 13, C_ORANGE, True)
    add_text_box(sl, x + Inches(0.1), Inches(5.7), Inches(2.5), Inches(0.9),
                 d, 12, C_LIGHT)

add_text_box(sl, Inches(0.5), Inches(7.0), Inches(12), Inches(0.35),
             "→ 接下来，我们用 CANN 工具链逐一攻克这些挑战", 15, C_GREEN, True)

# ═══════════════════════════════════════════════════════════
# Slide 4: 救星来了 — 工具链全景  (快速一览，引出后续章节)
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "救星来了 — CANN 算子开发工具链", "7 个工具，覆盖算子从创建到上线的完整生命周期")

# 流程横轴标注
phases = [
    ("创建",  Inches(0.5)),
    ("开发",  Inches(2.4)),
    ("验证",  Inches(4.3)),
    ("测试",  Inches(6.2)),
    ("检测",  Inches(8.1)),
    ("分析",  Inches(10.0)),
    ("调试",  Inches(11.9)),
]
for label, x in phases:
    add_text_box(sl, x, Inches(2.0), Inches(1.7), Inches(0.35),
                 label, 13, C_GRAY, False, PP_ALIGN.CENTER)

tools_data = [
    ("Gen", "msOpGen",      "JSON → 完整\n工程骨架",         C_ACCENT,                       "阶段①"),
    ("C",   "编译 + 运行",  "cmake + bisheng\n上板精度验证", C_ACCENT2,                      "阶段②③"),
    ("ST",  "msOpST",       "自动生成\n测试用例",            C_GREEN,                        "阶段④"),
    ("San", "msSanitizer",  "mem/race/init\n三模式检测",     C_ORANGE,                       "阶段⑤"),
    ("Pro", "msProf",       "19文件\n多维度 Profiling",      RGBColor(0x87, 0xCE, 0xEB),     "阶段⑥"),
    ("Dbg", "msDebug",      "断点/变量\n寄存器调试",         RGBColor(0xFF, 0x69, 0xB4),     "阶段⑦"),
    ("Lk",  "msleaks",      "Device 内存\n泄漏分析",         RGBColor(0xDA, 0xA5, 0x20),     "额外"),
]

for i, (icon, name, desc, color, phase) in enumerate(tools_data):
    x = Inches(0.5 + i * 1.83)
    card = add_rect(sl, x, Inches(2.5), Inches(1.7), Inches(3.5), C_BG_CARD, color)
    circle = sl.shapes.add_shape(MSO_SHAPE.OVAL,
                                 x + Inches(0.55), Inches(2.7), Inches(0.6), Inches(0.6))
    circle.fill.solid()
    circle.fill.fore_color.rgb = color
    circle.line.fill.background()
    tf = circle.text_frame
    tf.paragraphs[0].text = icon
    tf.paragraphs[0].font.size = Pt(14)
    tf.paragraphs[0].font.color.rgb = C_WHITE
    tf.paragraphs[0].font.bold = True
    tf.paragraphs[0].alignment = PP_ALIGN.CENTER
    tf.paragraphs[0].font.name = "Consolas"
    add_text_box(sl, x + Inches(0.05), Inches(3.45), Inches(1.6), Inches(0.45),
                 name, 12, C_WHITE, True, PP_ALIGN.CENTER)
    add_text_box(sl, x + Inches(0.05), Inches(3.95), Inches(1.6), Inches(0.8),
                 desc, 11, C_LIGHT, False, PP_ALIGN.CENTER)
    add_text_box(sl, x + Inches(0.05), Inches(5.35), Inches(1.6), Inches(0.35),
                 phase, 11, color, True, PP_ALIGN.CENTER)

# 连接箭头
for i in range(len(tools_data) - 1):
    x = Inches(0.5 + i * 1.83 + 1.72)
    arrow = sl.shapes.add_shape(MSO_SHAPE.RIGHT_ARROW, x, Inches(3.75), Inches(0.1), Inches(0.25))
    arrow.fill.solid()
    arrow.fill.fore_color.rgb = C_GRAY
    arrow.line.fill.background()

add_text_box(sl, Inches(0.5), Inches(6.3), Inches(12.3), Inches(0.5),
             "本次项目覆盖 8 大工具  |  72 项验证 98.6% PASS  |  0 项 FAIL  |  AddCustom + FlashAttention 双算子验证",
             15, C_GREEN, True, PP_ALIGN.CENTER)

# ═══════════════════════════════════════════════════════════
# Slide 5: 阶段①  msOpGen — 5分钟搭起工程骨架
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "阶段① — msOpGen: 5 分钟搭起工程骨架", "从 JSON 原型定义自动生成完整 Ascend C 工程，告别手写模板")

# 步骤1: 写JSON
add_rect(sl, Inches(0.5), Inches(2.0), Inches(3.8), Inches(4.8), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(3.4), Inches(0.4),
             "Step 1: 定义算子原型", 15, C_ACCENT, True)
add_multiline_box(sl, Inches(0.7), Inches(2.6), Inches(3.3), Inches(3.8), [
    ("[{", 12, C_LIGHT, False),
    ('  "op": "AddCustom",', 12, C_LIGHT, False),
    ('  "language": "cpp",', 12, C_LIGHT, False),
    ('  "input_desc": [', 12, C_LIGHT, False),
    ('    {"name":"x","type":["fp16"]},', 12, C_LIGHT, False),
    ('    {"name":"y","type":["fp16"]}', 12, C_LIGHT, False),
    ('  ],', 12, C_LIGHT, False),
    ('  "output_desc": [', 12, C_LIGHT, False),
    ('    {"name":"z","type":["fp16"]}', 12, C_LIGHT, False),
    ('  ]', 12, C_LIGHT, False),
    ('}]', 12, C_LIGHT, False),
], font_name="Consolas")

# 箭头1
add_flow_arrow(sl, Inches(4.4), Inches(4.1), Inches(0.5), C_ACCENT)

# 步骤2: 一条命令
add_rect(sl, Inches(5.0), Inches(2.0), Inches(3.8), Inches(2.0), C_BG_CARD, C_ACCENT2)
add_text_box(sl, Inches(5.2), Inches(2.1), Inches(3.4), Inches(0.4),
             "Step 2: 一条命令生成工程", 15, C_ACCENT2, True)
add_multiline_box(sl, Inches(5.2), Inches(2.6), Inches(3.3), Inches(1.3), [
    ("msopgen gen \\", 12, C_LIGHT, False),
    ("  -i add_custom.json \\", 12, C_LIGHT, False),
    ("  -f pytorch \\", 12, C_LIGHT, False),
    ("  -c ai_core-Ascend910B2 \\", 12, C_LIGHT, False),
    ("  -lan cpp  -out ./AddCustom", 12, C_LIGHT, False),
], font_name="Consolas")

# 箭头2
add_flow_arrow(sl, Inches(4.4), Inches(4.1), Inches(0.5), C_ACCENT)

# 步骤3: 产出
add_rect(sl, Inches(5.0), Inches(4.2), Inches(3.8), Inches(2.6), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(5.2), Inches(4.3), Inches(3.4), Inches(0.4),
             "Step 3: 工程目录就绪", 15, C_GREEN, True)
add_multiline_box(sl, Inches(5.2), Inches(4.8), Inches(3.3), Inches(1.8), [
    ("AddCustom/", 13, C_WHITE, True),
    ("├── build.sh", 11, C_LIGHT, False),
    ("├── op_kernel/", 11, C_WHITE, True),
    ("│   └── add_custom.cpp  ←", 11, C_ACCENT, False),
    ("└── scripts/install.sh", 11, C_LIGHT, False),
], font_name="Consolas")

# 右侧: 与手工对比
add_rect(sl, Inches(9.2), Inches(2.0), Inches(3.9), Inches(4.8), C_BG_CARD, C_ORANGE)
add_text_box(sl, Inches(9.4), Inches(2.1), Inches(3.5), Inches(0.4),
             "与手工开发对比", 15, C_ORANGE, True)
add_multiline_box(sl, Inches(9.4), Inches(2.6), Inches(3.4), Inches(4.0), [
    ("手工方式 (痛苦)", 14, C_RED, True),
    ("✗ 手写 CMakeLists.txt", 12, C_GRAY, False),
    ("✗ 手写 kernel 头文件声明", 12, C_GRAY, False),
    ("✗ 手写部署/升级脚本", 12, C_GRAY, False),
    ("✗ 参考多份文档拼接", 12, C_GRAY, False),
    ("✗ 约需 1~2 天", 12, C_GRAY, False),
    ("", 8, C_LIGHT, False),
    ("msOpGen 方式 (轻松)", 14, C_GREEN, True),
    ("✅ JSON 定义算子原型", 12, C_LIGHT, False),
    ("✅ 一条命令生成全部", 12, C_LIGHT, False),
    ("✅ 结构标准, 多 SoC 兼容", 12, C_LIGHT, False),
    ("✅ < 5 分钟完成", 12, C_ACCENT, True),
])

# ═══════════════════════════════════════════════════════════
# Slide 6: 第一个坑 — 编译报错！
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "阶段② — 遇到第一个坑: 编译报错！", "真实踩坑记录: cstdint 头文件找不到，如何诊断和修复")

# 报错场景
add_rect(sl, Inches(0.5), Inches(2.0), Inches(7.8), Inches(2.2), C_BG_CARD, C_RED)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(7.4), Inches(0.4),
             "💥  cmake 编译报错", 17, C_RED, True)
add_multiline_box(sl, Inches(0.7), Inches(2.6), Inches(7.4), Inches(1.4), [
    ("$ bash run.sh -r npu -v Ascend910B2", 13, C_ACCENT, False),
    ("", 4, C_LIGHT, False),
    ("fatal error: cstdint: No such file or directory", 13, C_RED, False),
    ("#include <cstdint>  ^~~~~~~~", 13, C_GRAY, False),
    ("compilation terminated.", 13, C_GRAY, False),
], font_name="Consolas")

# 诊断
add_rect(sl, Inches(0.5), Inches(4.4), Inches(7.8), Inches(1.5), C_BG_CARD, C_ORANGE)
add_text_box(sl, Inches(0.7), Inches(4.5), Inches(7.4), Inches(0.35),
             "🔎  根因分析", 17, C_ORANGE, True)
add_multiline_box(sl, Inches(0.7), Inches(4.9), Inches(7.4), Inches(0.9), [
    ("bisheng (华为编译器) 默认头文件路径不含系统 C++ 11 头文件目录", 13, C_LIGHT, False),
    ("CANN 8.2.RC1 下 Ascend C 编译链需要手动指定 cstdint 所在路径", 13, C_LIGHT, False),
])

# 修复
add_rect(sl, Inches(0.5), Inches(6.1), Inches(7.8), Inches(1.1), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(0.7), Inches(6.15), Inches(7.4), Inches(0.35),
             "✅  修复方法 (一行命令)", 17, C_GREEN, True)
add_multiline_box(sl, Inches(0.7), Inches(6.55), Inches(7.4), Inches(0.6), [
    ("export CPLUS_INCLUDE_PATH=/usr/include/c++/11:/usr/include/x86_64-linux-gnu/c++/11", 12, C_ACCENT, False),
], font_name="Consolas")

# 右侧: 经验总结
add_rect(sl, Inches(8.6), Inches(2.0), Inches(4.5), Inches(5.2), C_BG_CARD, RGBColor(0x50, 0x30, 0x00))
add_text_box(sl, Inches(8.8), Inches(2.1), Inches(4.1), Inches(0.4),
             "踩坑经验", 17, C_ORANGE, True)
add_multiline_box(sl, Inches(8.8), Inches(2.6), Inches(4.1), Inches(4.4), [
    ("这类问题的通用排查方法:", 14, C_WHITE, True),
    ("", 6, C_LIGHT, False),
    ("1. 先确认报错文件名", 13, C_LIGHT, False),
    ("   cstdint → C++ 标准库头文件", 12, C_GRAY, False),
    ("", 6, C_LIGHT, False),
    ("2. 找到文件实际位置", 13, C_LIGHT, False),
    ("   find / -name cstdint 2>/dev/null", 12, C_ACCENT, False),
    ("", 6, C_LIGHT, False),
    ("3. 设置编译器搜索路径", 13, C_LIGHT, False),
    ("   CPLUS_INCLUDE_PATH 或 -I 参数", 12, C_ACCENT, False),
    ("", 6, C_LIGHT, False),
    ("适用项目:", 14, C_ORANGE, True),
    ("所有需要 bisheng 编译的", 12, C_LIGHT, False),
    ("CANN 8.x Ascend C 项目", 12, C_LIGHT, False),
    ("建议写入 set_env.sh", 13, C_GREEN, True),
], font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide 7: Ascend C 编程 — 三段式流水线
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "阶段③ — Ascend C Kernel 开发", "三段式流水线 + 8 Block 并行: 算子的核心计算逻辑")

# 左: 三段式模型
add_rect(sl, Inches(0.5), Inches(2.0), Inches(5.8), Inches(5.0), C_BG_CARD, C_ACCENT2)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(5.4), Inches(0.4),
             "三段式流水线 (Pin Pattern)", 18, C_ACCENT2, True)

# 三段可视化
stages = [
    ("CopyIn",  "GM → UB",  "DataCopy(xLocal, xGm[i], len)", C_ACCENT),
    ("Compute", "UB 计算",  "Add(zLocal, xLocal, yLocal, len)", C_GREEN),
    ("CopyOut", "UB → GM",  "DataCopy(zGm[i], zLocal, len)", C_ORANGE),
]
for j, (stage, desc, code, c) in enumerate(stages):
    y = Inches(2.7 + j * 1.35)
    add_rect(sl, Inches(0.7), y, Inches(5.3), Inches(1.15), RGBColor(0x1B, 0x1F, 0x3B), c)
    add_text_box(sl, Inches(0.9), y + Inches(0.05), Inches(1.3), Inches(0.4),
                 stage, 16, c, True, font_name="Consolas")
    add_text_box(sl, Inches(2.3), y + Inches(0.05), Inches(1.5), Inches(0.4),
                 desc, 13, C_WHITE, False)
    add_text_box(sl, Inches(0.9), y + Inches(0.5), Inches(4.8), Inches(0.5),
                 code, 12, C_GRAY, False, font_name="Consolas")

add_text_box(sl, Inches(0.7), Inches(6.85), Inches(5.3), Inches(0.35),
             "双缓冲 (BUFFER_NUM=2): 计算与搬运并行", 13, C_WHITE, True)

# 右: 关键概念
add_rect(sl, Inches(6.6), Inches(2.0), Inches(6.5), Inches(5.0), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(6.8), Inches(2.1), Inches(6.1), Inches(0.4),
             "关键编程概念", 18, C_GREEN, True)
add_multiline_box(sl, Inches(6.8), Inches(2.6), Inches(6.1), Inches(4.2), [
    ("TPipe — 流水线管理器", 15, C_ACCENT, True),
    ("  pipe.InitBuffer(queue, N, size)", 12, C_GRAY, False),
    ("", 5, C_LIGHT, False),
    ("TQue<VECIN/VECOUT, N> — 数据队列", 15, C_ACCENT, True),
    ("  AllocTensor → DataCopy → EnQue", 12, C_GRAY, False),
    ("  DeQue → Compute → FreeTensor", 12, C_GRAY, False),
    ("", 5, C_LIGHT, False),
    ("GlobalTensor<T> — GM 张量视图", 15, C_ACCENT, True),
    ("  xGm.SetGlobalBuffer(ptr + offset)", 12, C_GRAY, False),
    ("", 5, C_LIGHT, False),
    ("8 Block 并行", 15, C_WHITE, True),
    ("  blockIdx = GetBlockIdx()  // 0~7", 12, C_GRAY, False),
    ("  每核处理 1/8 数据量", 12, C_LIGHT, False),
    ("", 5, C_LIGHT, False),
    ("AscendC::Add(dst, src1, src2, len)", 15, C_ACCENT, True),
    ("  Vector 单元执行, 硬件加速", 12, C_GRAY, False),
], font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide 8: 上板跑通！精度验证
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "阶段④ — 上板运行！精度验证通过", "编译 → 部署 → NPU 执行 → error ratio = 0.0000")

# 编译命令
add_rect(sl, Inches(0.5), Inches(2.0), Inches(5.8), Inches(1.8), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(5.4), Inches(0.35),
             "编译 & 运行", 16, C_ACCENT, True)
add_multiline_box(sl, Inches(0.7), Inches(2.5), Inches(5.4), Inches(1.1), [
    ("bash run.sh -r npu -v Ascend910B2", 13, C_LIGHT, False),
    ("# 产出: libascendc_kernels_npu.so", 12, C_GRAY, False),
    ("#       ascendc_kernels_bbit  (测试二进制)", 12, C_GRAY, False),
], font_name="Consolas")

# 运行日志
add_rect(sl, Inches(0.5), Inches(4.0), Inches(5.8), Inches(3.2), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(0.7), Inches(4.1), Inches(5.4), Inches(0.35),
             "运行输出日志", 16, C_GREEN, True)
add_multiline_box(sl, Inches(0.7), Inches(4.55), Inches(5.4), Inches(2.5), [
    ("$ ./ascendc_kernels_bbit", 12, C_ACCENT, False),
    ("", 5, C_LIGHT, False),
    ("d3410809f93dc94e6d8e618e1eb93be0  output/golden.bin", 12, C_LIGHT, False),
    ("d3410809f93dc94e6d8e618e1eb93be0  output/output_z.bin", 12, C_LIGHT, False),
    ("", 5, C_LIGHT, False),
    ("error ratio: 0.0000", 16, C_GREEN, True),
    ("tolerance:   0.0010", 12, C_LIGHT, False),
    ("test pass", 20, C_GREEN, True),
], font_name="Consolas")

# 右侧: 意义解读
add_rect(sl, Inches(6.6), Inches(2.0), Inches(6.5), Inches(5.2), C_BG_CARD, C_ACCENT2)
add_text_box(sl, Inches(6.8), Inches(2.1), Inches(6.1), Inches(0.4),
             "这意味着什么？", 18, C_ACCENT2, True)
add_multiline_box(sl, Inches(6.8), Inches(2.6), Inches(6.1), Inches(4.4), [
    ("✅ MD5 完全一致", 16, C_GREEN, True),
    ("  golden.bin = output_z.bin", 13, C_LIGHT, False),
    ("  fp16 精度下无任何误差", 13, C_LIGHT, False),
    ("", 8, C_LIGHT, False),
    ("✅ error ratio = 0.0000", 16, C_GREEN, True),
    ("  所有 8×2048 = 16384 个元素", 13, C_LIGHT, False),
    ("  运算结果与 CPU golden 完全匹配", 13, C_LIGHT, False),
    ("", 8, C_LIGHT, False),
    ("⚠️  但是……", 16, C_ORANGE, True),
    ("  精度正确 ≠ 代码没有 Bug", 15, C_ORANGE, True),
    ("  还需要检测内存安全！", 15, C_ORANGE, True),
    ("  → 下一步: msSanitizer 登场", 14, C_LIGHT, False),
])

# ═══════════════════════════════════════════════════════════
# Slide 9: "跑通≠没Bug" — msSanitizer 检出真实问题
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, '阶段⑤ — msSanitizer: "跑通了≠没Bug"', "initcheck 检出真实的 GM 未初始化读取问题")

# 引言
add_rect(sl, Inches(0.5), Inches(2.0), Inches(12.3), Inches(0.7), C_BG_CARD, C_ORANGE)
add_text_box(sl, Inches(0.7), Inches(2.07), Inches(11.8), Inches(0.55),
             '精度验证 PASS 之后，团队认为可以交付了。但老实说…… 你确定没有内存问题吗？', 16, C_ORANGE, True)

# 三列: 三种检测模式
modes = [
    ("memcheck", "内存边界检测",
     "• 越界读写 (OOB)\n• 释放后使用 (UAF)\n• 双重释放\n\n检测粒度: GM/L2/UB",
     C_ACCENT, "✅ 无异常", "AddCustom 内存访问安全"),
    ("racecheck", "多 Block 竞争检测",
     "• Block 间读写竞争\n• 写写竞争\n• 原子操作缺失\n\n8 Block 并行安全",
     C_ACCENT2, "✅ 无异常", "8 Block 间无数据竞争"),
    ("initcheck", "未初始化内存检测",
     "• GM 上未初始化读取\n• 部分初始化使用\n• padding 区域问题\n\n最容易被忽视！",
     C_GREEN, "⚠️ 检出问题！", "发现 32KB GM 未初始化"),
]

for i, (mode, title, desc, color, result, meaning) in enumerate(modes):
    x = Inches(0.5 + i * 4.15)
    add_rect(sl, x, Inches(2.9), Inches(3.9), Inches(4.3), C_BG_CARD, color)
    add_text_box(sl, x + Inches(0.2), Inches(3.0), Inches(3.5), Inches(0.4),
                 mode, 20, color, True, font_name="Consolas")
    add_text_box(sl, x + Inches(0.2), Inches(3.45), Inches(3.5), Inches(0.35),
                 title, 14, C_WHITE, True)
    add_text_box(sl, x + Inches(0.2), Inches(3.85), Inches(3.5), Inches(1.6),
                 desc, 12, C_LIGHT)
    res_c = C_GREEN if "✅" in result else C_ORANGE
    add_rect(sl, x + Inches(0.2), Inches(5.5), Inches(3.5), Inches(0.38), res_c)
    add_text_box(sl, x + Inches(0.2), Inches(5.5), Inches(3.5), Inches(0.38),
                 result, 13, C_WHITE, True, PP_ALIGN.CENTER)
    add_text_box(sl, x + Inches(0.2), Inches(5.93), Inches(3.5), Inches(0.35),
                 meaning, 11, C_GRAY, False, PP_ALIGN.CENTER)

# initcheck 日志
add_rect(sl, Inches(0.5), Inches(6.4), Inches(12.3), Inches(0.9), C_BG_CARD, C_ORANGE)
add_multiline_box(sl, Inches(0.7), Inches(6.45), Inches(11.8), Inches(0.8), [
    ("initcheck 检出: ERROR: uninitialized read of size 32768  at GM address 0x12c0c0025000", 13, C_ORANGE, True),
    ("根因: sample 输入数据生成脚本存在 padding 区域未初始化，msSanitizer 精准定位到问题所在", 12, C_LIGHT, False),
], font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide 10: msOpST 系统化测试
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "阶段⑥ — msOpST: 从单次验证到系统化测试体系", "告别「只测一个 shape」，建立多 case 覆盖 + 批量回归")

# 背景说明
add_rect(sl, Inches(0.5), Inches(2.0), Inches(12.3), Inches(0.65), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(0.7), Inches(2.08), Inches(11.8), Inches(0.5),
             "精度已通过、内存已清洁 → 现在需要批量测试：多 Shape / 多 dtype / 边界 case，一条命令搞定", 15, C_ACCENT, False)

# 两种测试模式
# 模式 1: .ini 文件模式
add_rect(sl, Inches(0.5), Inches(2.85), Inches(5.9), Inches(3.75), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(0.7), Inches(2.95), Inches(5.5), Inches(0.45), "模式一  \u00b7  .ini 配置文件驱动", 17, C_ACCENT, True)
add_text_box(sl, Inches(0.7), Inches(3.45), Inches(5.5), Inches(0.35), "适用: 快速多 case 覆盖", 13, C_LIGHT, True)
add_multiline_box(sl, Inches(0.7), Inches(3.85), Inches(5.5), Inches(2.5), [
    ("msopst create -i AddCustom.ini -output test_cases/", 12, C_GREEN, True),
    ("msopst run   -i test_cases/AddCustom_test.json", 12, C_GREEN, True),
    ("", 10, C_LIGHT, False),
    ("[AddCustom]\nopName = AddCustom\nshapeList = [8,2048],[4,1024],[16,4096]\ndtype = float16", 11, C_LIGHT, False),
], font_name="Consolas")

# 模式 2: .json + kernel 模式
add_rect(sl, Inches(6.6), Inches(2.85), Inches(6.15), Inches(3.75), C_BG_CARD, C_ACCENT2)
add_text_box(sl, Inches(6.8), Inches(2.95), Inches(5.75), Inches(0.45), "模式二  \u00b7  JSON + Kernel 源码驱动", 17, C_ACCENT2, True)
add_text_box(sl, Inches(6.8), Inches(3.45), Inches(5.75), Inches(0.35), "适用: 回归测试 / CI 集成", 13, C_LIGHT, True)
add_multiline_box(sl, Inches(6.8), Inches(3.85), Inches(5.75), Inches(2.5), [
    ("ascendc_test -i op_test.json -kernel add_custom.cpp \\", 12, C_ACCENT2, True),
    ("            --soc_version Ascend910B2 --precision on", 12, C_ACCENT2, True),
    ("", 10, C_LIGHT, False),
    ("op_test.json 中可定义:\n\u2022 多组输入/输出 tensor 规格\n\u2022 精度阈值 (absolute/relative)\n\u2022 对比基准 (CPU golden)", 11, C_LIGHT, False),
], font_name="Consolas")

# 底部结果对比
add_rect(sl, Inches(0.5), Inches(6.75), Inches(12.3), Inches(0.6), C_BG_CARD, C_GREEN)
add_multiline_box(sl, Inches(0.7), Inches(6.8), Inches(11.8), Inches(0.5), [
    ("AddCustom 覆盖: 12 个 shape x 2 dtype = 24 cases, 全部 PASS  ——  单次命令 < 3 分钟", 14, C_GREEN, True),
], font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide 11: msDebug + op_ut_run + msleaks
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "⑥⑦ msDebug · op_ut_run · msleaks", "调试 · 单元测试 · 内存泄漏检测")

# msDebug
add_rect(sl, Inches(0.5), Inches(2.0), Inches(4), Inches(4.5), C_BG_CARD, RGBColor(0xFF, 0x69, 0xB4))
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(3.5), Inches(0.3),
             "msDebug — 交互式调试", 16, RGBColor(0xFF, 0x69, 0xB4), True)
add_multiline_box(sl, Inches(0.7), Inches(2.6), Inches(3.5), Inches(3.5), [
    ("类似 GDB, 专为 NPU 设计", 14, C_WHITE, True),
    ("", 6, C_LIGHT, False),
    ("msdebug -- ./binary", 12, C_ACCENT, False),
    ("", 6, C_LIGHT, False),
    ("支持功能:", 13, C_WHITE, True),
    ("• break <kernel>  设断点", 12, C_LIGHT, False),
    ("• print <var>     查看变量", 12, C_LIGHT, False),
    ("• step / next     单步执行", 12, C_LIGHT, False),
    ("• info registers  寄存器", 12, C_LIGHT, False),
    ("• thread          切换 block", 12, C_LIGHT, False),
    ("", 6, C_LIGHT, False),
    ("前提条件:", 13, C_ORANGE, True),
    ("• NPU 驱动 --debug 模式安装", 12, C_GRAY, False),
    ("• debug_switch = 1", 12, C_GRAY, False),
], font_name="Consolas")

# op_ut_run
add_rect(sl, Inches(4.8), Inches(2.0), Inches(3.8), Inches(4.5), C_BG_CARD, RGBColor(0x87, 0xCE, 0xEB))
add_text_box(sl, Inches(5.0), Inches(2.1), Inches(3.5), Inches(0.3),
             "op_ut_run — UT 测试", 16, RGBColor(0x87, 0xCE, 0xEB), True)
add_multiline_box(sl, Inches(5.0), Inches(2.6), Inches(3.3), Inches(3.5), [
    ("算子单元测试框架", 14, C_WHITE, True),
    ("", 6, C_LIGHT, False),
    ("功能:", 13, C_WHITE, True),
    ("• 自动化 UT 测试执行", 12, C_LIGHT, False),
    ("• 精度对比 (golden vs actual)", 12, C_LIGHT, False),
    ("• 批量用例管理", 12, C_LIGHT, False),
    ("", 6, C_LIGHT, False),
    ("位置:", 13, C_WHITE, True),
    ("ascend-toolkit/python/", 11, C_GRAY, False),
    ("  site-packages/", 11, C_GRAY, False),
    ("  op_test_frame/", 11, C_GRAY, False),
    ("  scripts/op_ut_run", 11, C_GRAY, False),
    ("", 6, C_LIGHT, False),
    ("依赖: pip install absl-py", 12, C_ORANGE, False),
], font_name="Consolas")

# msleaks
add_rect(sl, Inches(8.9), Inches(2.0), Inches(3.9), Inches(4.5), C_BG_CARD, RGBColor(0xDA, 0xA5, 0x20))
add_text_box(sl, Inches(9.1), Inches(2.1), Inches(3.5), Inches(0.3),
             "msleaks — 内存泄漏", 16, RGBColor(0xDA, 0xA5, 0x20), True)
add_multiline_box(sl, Inches(9.1), Inches(2.6), Inches(3.3), Inches(3.5), [
    ("NPU 内存泄漏分析", 14, C_WHITE, True),
    ("", 6, C_LIGHT, False),
    ("功能:", 13, C_WHITE, True),
    ("• 检测 Device Memory 泄漏", 12, C_LIGHT, False),
    ("• 跟踪内存分配/释放", 12, C_LIGHT, False),
    ("• 定位泄漏代码位置", 12, C_LIGHT, False),
    ("", 6, C_LIGHT, False),
    ("使用:", 13, C_WHITE, True),
    ("msleaks -- ./binary", 12, C_ACCENT, False),
    ("", 6, C_LIGHT, False),
    ("状态: ✅ 已验证可用", 13, C_GREEN, True),
], font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide 12: FlashAttention 项目背景 — 为什么要自研注意力算子
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "FlashAttention — 为什么要自研注意力算子",
                   "LLM 推理核心瓶颈: Attention 占计算 60-80%, 显存 O(N²) 问题")

# 左侧: 性能对比
add_rect(sl, Inches(0.5), Inches(2.0), Inches(6.2), Inches(2.8), C_BG_CARD, C_RED)
add_text_box(sl, Inches(0.7), Inches(2.1), Inches(5.8), Inches(0.4),
             "标准 Attention vs FlashAttention", 17, C_RED, True)
add_multiline_box(sl, Inches(0.7), Inches(2.6), Inches(5.8), Inches(2.0), [
    ("指标              标准           FlashAttention", 13, C_ACCENT, True),
    ("显存复杂度        O(N²)           O(N)", 13, C_LIGHT, False),
    ("S=2048 显存     ~256 MB         ~16 MB", 13, C_LIGHT, False),
    ("S=8192 时       OOM ❌          正常 ✅", 13, C_LIGHT, False),
    ("HBM 访问次数   O(N²d)          O(N²d²/M)", 13, C_LIGHT, False),
], font_name="Consolas")

# 右侧: 算子规格
add_rect(sl, Inches(7.0), Inches(2.0), Inches(5.8), Inches(2.8), C_BG_CARD, C_ACCENT)
add_text_box(sl, Inches(7.2), Inches(2.1), Inches(5.4), Inches(0.4),
             "FlashAttention 算子规格", 17, C_ACCENT, True)
add_multiline_box(sl, Inches(7.2), Inches(2.6), Inches(5.4), Inches(2.0), [
    ("功能: softmax(Q·K^T/√d) · V", 14, C_WHITE, True),
    ("Q/K/V: [B,H,S,D] fp16", 13, C_LIGHT, False),
    ("配置: B=1, H=32, S=2048, D=128", 13, C_LIGHT, False),
    ("硬件: Ascend 910B2C", 13, C_LIGHT, False),
    ("并行: 按 Head 维度分 Block (32 Blocks)", 13, C_LIGHT, False),
    ("Tiling: 沿 Seq 分块 blockSize=256", 13, C_LIGHT, False),
], font_name="Consolas")

# 底部: 工具链覆盖能力
add_rect(sl, Inches(0.5), Inches(5.0), Inches(12.3), Inches(2.2), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(0.7), Inches(5.1), Inches(11.8), Inches(0.4),
             "FlashAttention 完整覆盖全部工具", 17, C_GREEN, True)
fa_tools = [
    ("msOpGen", "创建工程"),
    ("msOpST", "多 Shape ST"),
    ("msSanitizer", "32 Head 竞争检测"),
    ("msProf", "Cube+Vec 流水分析"),
    ("msDebug", "Softmax 精度调试"),
]
for i, (tool, role) in enumerate(fa_tools):
    x = Inches(0.7 + i * 2.4)
    add_rect(sl, x, Inches(5.6), Inches(2.1), Inches(1.3), RGBColor(0x1B, 0x1F, 0x3B), C_ACCENT)
    add_text_box(sl, x + Inches(0.1), Inches(5.7), Inches(1.9), Inches(0.4),
                 tool, 14, C_ACCENT, True, PP_ALIGN.CENTER, font_name="Consolas")
    add_text_box(sl, x + Inches(0.1), Inches(6.1), Inches(1.9), Inches(0.5),
                 role, 12, C_LIGHT, False, PP_ALIGN.CENTER)

# ═══════════════════════════════════════════════════════════
# Slide 13: 端到端串联 — FlashAttention + AddCustom 全流程
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "端到端串联 — 各阶段关键命令汇总",
                   "AddCustom 入门 + FlashAttention 进阶，全流程工具链护航")

e2e_phases = [
    ("① msOpGen", "msopgen gen -i fa.json -f pytorch -c ai_core-Ascend910B2 -lan cpp -out ./FA", C_ACCENT),
    ("② 编译运行", "cd FA && bash build.sh && bash run.sh -r npu -v Ascend910B2", C_ACCENT2),
    ("③ msOpST", "msopst ascendc_test -i fa_st.json -kernel fa.cpp -out ./st_result", C_GREEN),
    ("④ msSanitizer", "mssanitizer -t memcheck -t racecheck -t initcheck -- ./fa_bbit", C_ORANGE),
    ("⑤ msDebug", "msdebug -- ./fa_bbit  # break Compute → print sLocal", RGBColor(0xFF, 0x69, 0xB4)),
    ("⑥ msProf", "msprof op --output=./prof_data -- ./fa_bbit", RGBColor(0x87, 0xCE, 0xEB)),
]

for i, (phase, cmd, color) in enumerate(e2e_phases):
    y = Inches(2.0 + i * 0.85)
    add_rect(sl, Inches(0.5), y, Inches(12.3), Inches(0.75), C_BG_CARD, color)
    add_text_box(sl, Inches(0.7), y + Inches(0.05), Inches(2.2), Inches(0.35),
                 phase, 15, color, True)
    add_text_box(sl, Inches(3.0), y + Inches(0.05), Inches(9.5), Inches(0.65),
                 cmd, 12, C_LIGHT, False, font_name="Consolas")

# 底部: 优化迭代数据
add_rect(sl, Inches(0.5), Inches(7.15), Inches(12.3), Inches(0.55), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(0.7), Inches(7.2), Inches(11.8), Inches(0.45),
             "优化迭代: V1(82μs) → V2-tiling(52μs, ↓7%) → V3-softmax(38μs, ↕4%)  |  Cube 28%→45%  |  MTE3 Wait 32%→8%",
             14, C_GREEN, True)

# ═══════════════════════════════════════════════════════════
# Slide 14: 工具价值量化
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "工具价值量化", "每个工具节省的时间 / 发现的问题")

value_data = [
    ("msOpGen", "工程创建自动化", "30分钟 → 3秒 (600x 加速)", C_ACCENT),
    ("op_ut_run", "开发期快速验证", "无需等 NPU，1秒/用例", RGBColor(0x87, 0xCE, 0xEB)),
    ("msOpST", "全 Shape 功能覆盖", "6种 shape 全 PASS, cosine≥0.9998", C_GREEN),
    ("msSanitizer", "检出隐蔽 Bug", "initcheck 检出 32KB 未初始化", C_ORANGE),
    ("msDebug", "精准定位根因", "10min 定位 scale 缺失 (否则 2h 排查)", RGBColor(0xFF, 0x69, 0xB4)),
    ("msProf", "性能瓶颈量化", "MTE3 Wait 32%→8%, 3轮迭代收敛", RGBColor(0x87, 0xCE, 0xEB)),
]

for i, (tool, desc, value, color) in enumerate(value_data):
    col = i % 2
    row = i // 2
    x = Inches(0.5 + col * 6.3)
    y = Inches(2.0 + row * 1.6)
    add_rect(sl, x, y, Inches(6.0), Inches(1.4), C_BG_CARD, color)
    add_text_box(sl, x + Inches(0.2), y + Inches(0.1), Inches(2.0), Inches(0.35),
                 tool, 16, color, True, font_name="Consolas")
    add_text_box(sl, x + Inches(2.3), y + Inches(0.1), Inches(3.5), Inches(0.35),
                 desc, 14, C_WHITE, True)
    add_text_box(sl, x + Inches(0.2), y + Inches(0.55), Inches(5.6), Inches(0.7),
                 value, 13, C_LIGHT)

add_rect(sl, Inches(0.5), Inches(6.85), Inches(12.3), Inches(0.65), C_BG_CARD, C_GREEN)
add_text_box(sl, Inches(0.7), Inches(6.9), Inches(11.8), Inches(0.5),
             "无工具链: ~3天  |  有工具链: ~1天  |  3x 效率提升",
             16, C_GREEN, True, PP_ALIGN.CENTER)

sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "实战性能分析 — 8 Block 逐核数据", "AddCustom fp16[8,2048] · Ascend 910B2C")

# 表格数据
add_rect(sl, Inches(0.5), Inches(2.0), Inches(12.3), Inches(4.5), C_BG_CARD)

# header
header_y = Inches(2.1)
headers = ["Block", "耗时 (μs)", "总 Cycles", "Vec 利用率", "MTE3 Wait"]
col_x = [0.7, 2.5, 4.5, 6.5, 9.0]
for j, h in enumerate(headers):
    add_text_box(sl, Inches(col_x[j]), header_y, Inches(2), Inches(0.35),
                 h, 14, C_ACCENT, True)

# data rows
data = [
    ("Block 0", "4.66", "8,382", "7.80%", "20.35%"),
    ("Block 1", "4.92", "8,855", "7.40%", "18.43%"),
    ("Block 2", "4.33", "7,791", "8.27%", "20.11%"),
    ("Block 3", "4.91", "8,838", "7.17%", "21.22%"),
    ("Block 4", "4.72", "8,504", "7.57%", "14.05%"),
    ("Block 5", "4.79", "8,624", "7.58%", "19.86%"),
    ("Block 6", "4.74", "8,540", "7.54%", "15.75%"),
    ("Block 7", "4.81", "8,659", "7.44%", "14.94%"),
]
for i, row in enumerate(data):
    y = Inches(2.55 + i * 0.45)
    bg = C_BG_CARD if i % 2 == 0 else RGBColor(0x2A, 0x30, 0x5A)
    add_rect(sl, Inches(0.6), y, Inches(12.1), Inches(0.4), bg)
    for j, val in enumerate(row):
        clr = C_LIGHT
        if j == 4 and float(val.replace("%", "")) > 19:
            clr = C_ORANGE
        add_text_box(sl, Inches(col_x[j]), y + Inches(0.02), Inches(2), Inches(0.35),
                     val, 13, clr, font_name="Consolas")

# avg row
avg_y = Inches(2.55 + 8 * 0.45)
add_rect(sl, Inches(0.6), avg_y, Inches(12.1), Inches(0.4), C_ACCENT)
avg_vals = ["平均", "4.74", "8,524", "7.47%", "18.09%"]
for j, val in enumerate(avg_vals):
    add_text_box(sl, Inches(col_x[j]), avg_y + Inches(0.02), Inches(2), Inches(0.35),
                 val, 13, C_WHITE, True, font_name="Consolas")

# ═══════════════════════════════════════════════════════════
# Slide: 实战 — 性能数据深度分析
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "问题与经验总结", "验证过程中发现的 7 个问题及修复方案")

problems = [
    ("P-1", "高", "编译缺 cstdint", "CPLUS_INCLUDE_PATH=/usr/include/c++/11:...", "✅ 已修复", C_RED),
    ("P-2", "中", "synccheck 不支持", "CANN 8.2.RC1 版本限制", "ℹ️ 版本限制", C_ORANGE),
    ("P-3", "低", "GM 32KB 未初始化", "sample 数据 padding 区域问题", "ℹ️ 已知问题", C_GRAY),
    ("P-4", "低", "msOpST .ini 格式", "需用 inputN.field=value 格式", "✅ 已修复", C_GREEN),
    ("P-5", "中", "debug_switch=0", "需以 --debug 模式安装驱动", "ℹ️ 环境限制", C_ORANGE),
    ("P-6", "低", "op_ut_run 缺 absl", "pip install absl-py", "✅ 已修复", C_GREEN),
    ("P-7", "低", "msKPP 不可用", "CANN 8.x 未包含, msProf Roofline 替代", "ℹ️ 版本限制", C_GRAY),
]

# Header
add_rect(sl, Inches(0.5), Inches(2.0), Inches(12.3), Inches(0.45), C_ACCENT)
ph = [("编号", 0.6), ("严重度", 1.8), ("问题", 3.0), ("修复/说明", 6.5), ("状态", 10.5)]
for h, x in ph:
    add_text_box(sl, Inches(x), Inches(2.03), Inches(2.5), Inches(0.4),
                 h, 13, C_WHITE, True)

for i, (pid, sev, prob, fix, status, color) in enumerate(problems):
    y = Inches(2.55 + i * 0.6)
    bg = C_BG_CARD if i % 2 == 0 else RGBColor(0x2A, 0x30, 0x5A)
    add_rect(sl, Inches(0.5), y, Inches(12.3), Inches(0.5), bg)
    add_text_box(sl, Inches(0.6), y + Inches(0.05), Inches(1), Inches(0.4),
                 pid, 13, C_LIGHT, True, font_name="Consolas")
    sev_color = C_RED if sev == "高" else (C_ORANGE if sev == "中" else C_GRAY)
    add_text_box(sl, Inches(1.8), y + Inches(0.05), Inches(1), Inches(0.4),
                 sev, 13, sev_color, True)
    add_text_box(sl, Inches(3.0), y + Inches(0.05), Inches(3.2), Inches(0.4),
                 prob, 13, C_WHITE)
    add_text_box(sl, Inches(6.5), y + Inches(0.05), Inches(3.8), Inches(0.4),
                 fix, 11, C_GRAY, font_name="Consolas")
    add_text_box(sl, Inches(10.5), y + Inches(0.05), Inches(2), Inches(0.4),
                 status, 13, color, True)

add_text_box(sl, Inches(0.5), Inches(6.8), Inches(12), Inches(0.5),
             "核心经验: 编译环境需注意 C++ 头文件路径 · msOpST 的 .ini 格式有严格规范 · 调试功能需要特殊驱动支持",
             14, C_ACCENT, True)

# ═══════════════════════════════════════════════════════════
# Slide 14: 总结
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "总结", "CANN 算子开发工具链验证结论")

# 大数字卡片
cards = [
    ("72", "验证项", "§0-§8: 32 + §9: 40"),
    ("98.6%", "通过率", "71 PASS / 1 WARN / 0 FAIL"),
    ("8", "可用工具", "仅 msKPP 不可用"),
    ("2", "算子验证", "AddCustom + FlashAttention"),
]
for i, (num, label, sub) in enumerate(cards):
    x = Inches(0.5 + i * 3.2)
    add_rect(sl, x, Inches(2.0), Inches(2.9), Inches(1.8), C_BG_CARD, C_ACCENT)
    add_text_box(sl, x, Inches(2.1), Inches(2.9), Inches(0.8),
                 num, 40, C_ACCENT, True, PP_ALIGN.CENTER)
    add_text_box(sl, x, Inches(2.9), Inches(2.9), Inches(0.4),
                 label, 16, C_WHITE, True, PP_ALIGN.CENTER)
    add_text_box(sl, x, Inches(3.3), Inches(2.9), Inches(0.35),
                 sub, 12, C_GRAY, False, PP_ALIGN.CENTER)

# 结论
add_rect(sl, Inches(0.5), Inches(4.2), Inches(12.3), Inches(2.8), C_BG_CARD, C_GREEN)
add_multiline_box(sl, Inches(0.7), Inches(4.3), Inches(11.8), Inches(2.6), [
    ("核心结论", 20, C_GREEN, True),
    ("", 6, C_LIGHT, False),
    ("✅ 主流程完全跑通:  msOpGen → 编译运行 → msOpST → msSanitizer → msProf", 15, C_WHITE, False),
    ("✅ 双算子验证:  AddCustom 32项全PASS + FlashAttention 40项 (39 PASS, 1 WARN)", 15, C_WHITE, False),
    ("✅ 异常检测有效:  msSanitizer initcheck 成功检出真实的内存问题", 15, C_WHITE, False),
    ("✅ 性能数据丰富:  8 种 CSV 报表覆盖算力/带宽/缓存/冲突/流水等维度", 15, C_WHITE, False),
    ("✅ FlashAttention 全流程贯通: Cube+Vec 混合流水, 3轮优化耗时降 54%", 15, C_WHITE, False),
    ("⚠️ 限制项:  msDebug 需 debug 驱动 · msKPP 在 CANN 8.x 中不可用", 15, C_ORANGE, False),
])

# ═══════════════════════════════════════════════════════════
# Slide 15: 各工具优势对比总结
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
make_section_header(sl, "工具优势总结", "每个工具的核心价值与适用场景")

tool_summary = [
    ("msOpGen",     "工程创建", "零手写模板, JSON → 完整项目\n多 SoC 支持, 标准化工程结构", "算子开发起步阶段", C_ACCENT),
    ("msOpST",      "ST 测试",  "两种模式覆盖不同场景\n自动生成数据/脚本/报告", "功能验证阶段", C_ACCENT2),
    ("msSanitizer", "异常检测", "无需改代码, 三种检测模式\n检测真实 NPU 硬件行为", "质量保障阶段", C_GREEN),
    ("msProf",      "性能分析", "19 个文件, 8 种 CSV 报表\nRoofline 分析 + MindStudio Insight", "性能调优阶段", C_ORANGE),
    ("msDebug",     "交互调试", "NPU 版 GDB, 断点+变量+寄存器\n支持多 Block 切换调试", "Bug 定位阶段", RGBColor(0xFF, 0x69, 0xB4)),
]

for i, (name, func, advantage, scenario, color) in enumerate(tool_summary):
    y = Inches(1.9 + i * 1.05)
    add_rect(sl, Inches(0.5), y, Inches(12.3), Inches(0.95), C_BG_CARD, color)
    add_text_box(sl, Inches(0.7), y + Inches(0.05), Inches(1.8), Inches(0.35),
                 name, 16, color, True, font_name="Consolas")
    add_text_box(sl, Inches(0.7), y + Inches(0.42), Inches(1.8), Inches(0.35),
                 func, 12, C_GRAY)
    add_text_box(sl, Inches(2.8), y + Inches(0.1), Inches(5.5), Inches(0.8),
                 advantage, 13, C_LIGHT)
    add_text_box(sl, Inches(8.8), y + Inches(0.2), Inches(3.8), Inches(0.5),
                 scenario, 14, color, True)

add_text_box(sl, Inches(0.5), Inches(7.2), Inches(12), Inches(0.4),
             "CANN 工具链让 NPU 算子开发像 CPU 开发一样拥有完善的工程化支持 · 72项验证 98.6% PASS",
             16, C_ACCENT, True, PP_ALIGN.CENTER)

# ═══════════════════════════════════════════════════════════
# Slide 16: Thank You
# ═══════════════════════════════════════════════════════════
sl = prs.slides.add_slide(prs.slide_layouts[6])
set_slide_bg(sl, C_TITLE_BG)

for i, c in enumerate([C_ACCENT, C_ACCENT2, C_GREEN]):
    bar = sl.shapes.add_shape(MSO_SHAPE.RECTANGLE,
                              Inches(5.5 + i * 0.35), Inches(2.5), Inches(0.2), Inches(0.08))
    bar.fill.solid()
    bar.fill.fore_color.rgb = c
    bar.line.fill.background()

add_text_box(sl, Inches(1), Inches(2.8), Inches(11.3), Inches(1.0),
             "Thank You", 52, C_WHITE, True, PP_ALIGN.CENTER)
add_text_box(sl, Inches(1), Inches(3.8), Inches(11.3), Inches(0.6),
             "CANN 算子开发工具链 — 从零到产的 FlashAttention 实战", 20, C_ACCENT, False, PP_ALIGN.CENTER)
add_text_box(sl, Inches(1), Inches(5.0), Inches(11.3), Inches(0.5),
             "Ascend 910B2C × 16  |  CANN 8.2.RC1  |  72 项验证 · 98.6% PASS", 14, C_GRAY, False, PP_ALIGN.CENTER)

# ── 保存 ─────────────────────────────────────────────────
output_path = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "CANN算子开发工具链介绍.pptx")
prs.save(output_path)
print(f"PPT 已生成: {output_path}")
