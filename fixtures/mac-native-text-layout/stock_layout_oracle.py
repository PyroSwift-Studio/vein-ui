"""Extract the exact old inline wrap/origin statements for a non-Metal test oracle.
The original stock renderer still supplies copy_label, copy_truncated and single_line_origin.
Only control-flow cleanup/instrumentation is adapted to a standalone returned CTFrame.
"""
import pathlib
import re
import sys

s = pathlib.Path(sys.argv[1]).read_text()
a = s.index("                // The caller lends its text only until present returns. A cached CTFrame")
b = s.index("            }\n            if (frame)", a)
block = s[a:b]
x = block.index("                if (frame && __builtin_expect")
y = block.index("                if (path) CGPathRelease", x)
frame = (block[:x] + block[y:]).replace("if (!str) continue;", "if (!str) return NULL;").replace("if (!astr) continue;", "if (!astr) return NULL;")
frame = re.sub(r"#ifdef UI_METAL_TEST\n                if \(fs\) m->txb_frame_builds\+\+;\n#endif\n", "", frame, count=1)
frame = frame.replace("                frame = (fs && path)", "                CTFrameRef frame = (fs && path)")
assert "m->" not in frame and "continue;" not in frame
a = s.index("                        float bx = tr->rect[0] + (float)origins[li].x;")
b = s.index("                        ok = emit_ct_line_glyphs", a)
wrapped = s[a:b].replace("origins[li]", "origin")
a = s.index("                single_line_origin(tr, trim_cap, al, tw, cur_asc")
b = s.index("                ok = emit_ct_line_glyphs", a)
origin = s[a:b].replace("cur_asc, cur_desc, cur_cap, &ox, &by", "asc, desc, cap, &ox, &by").replace("draw_line == line", "is_full_line")
assert "if (!trim_cap && tr->rect[3] > size_pt * 2.2f)" in s
assert "if (!self_clipped_scroll && tw > tr->rect[2] + 1.0 && tr->rect[2] > 20.0)" in s
pathlib.Path(sys.argv[2]).write_text("""// Generated from the hash-checked pre-extraction renderer, test only.
static CTFrameRef stock_frame(CTFontRef font, const TextRun *tr, const uint8_t *run_text, uint32_t run_len) {
""" + frame + """
    return frame;
}
static void stock_wrapped_origin(const TextRun *tr, CTLineRef ln, CGPoint origin, uint8_t al, float *out_x, float *out_y) {
""" + wrapped + """
    *out_x=bx; *out_y=by;
}
static void stock_draw_origin(const TextRun *tr, CTLineRef draw_line, bool is_full_line, bool trim_cap, uint8_t al,
                              double tw, float asc, float desc, float cap, float *out_x,float *out_y) {
    float ox=0,by=0;
""" + origin + """
    *out_x=ox; *out_y=by;
}
""")
