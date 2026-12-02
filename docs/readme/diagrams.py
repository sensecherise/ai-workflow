#!/usr/bin/env python3
"""Shared diagram-design primitives (default profile) for ai-workflow visuals.

Imported by docs/readme/gen.py and the feature grill generators."""
import sys
from html import escape as e

PAPER, INK, MUTED, SOFT, ACC, ACC_T = "#f5f5f5", "#2d3142", "#4f5d75", "#7a8399", "#eb6c36", "rgba(235,108,54,0.08)"
MONO, SANS = "'Geist Mono', monospace", "'Geist', sans-serif"

DEFS = f'''<defs>
<marker id="arrow" markerWidth="8" markerHeight="6" refX="7" refY="3" orient="auto"><polygon points="0 0, 8 3, 0 6" fill="{MUTED}"/></marker>
<marker id="arrow-accent" markerWidth="8" markerHeight="6" refX="7" refY="3" orient="auto"><polygon points="0 0, 8 3, 0 6" fill="{ACC}"/></marker>
<marker id="arrow-link" markerWidth="8" markerHeight="6" refX="7" refY="3" orient="auto"><polygon points="0 0, 8 3, 0 6" fill="#2e5aa8"/></marker>
</defs>'''


def t(x, y, s, size=12, fill=INK, font=SANS, weight=None, anchor="middle", ls=None):
    w = f' font-weight="{weight}"' if weight else ""
    l = f' letter-spacing="{ls}"' if ls else ""
    return f'<text x="{x}" y="{y}" fill="{fill}" font-size="{size}" font-family="{font}" text-anchor="{anchor}"{w}{l}>{e(s)}</text>'


# Skill-source colours (style-guide series-2 dusty-blue, series-1 sage), applied at the maintainer's request.
MATT, PSTACK = "#5e7a9b", "#7c8f6f"
SRC = {"matt": ("rgba(94,122,155,0.32)", MATT),
       "pstack": ("rgba(124,143,111,0.32)", PSTACK),
       "mixed": ("url(#mix)", INK)}
DEFS = DEFS.replace("</defs>", '<linearGradient id="mix" x1="0" x2="1" y1="0" y2="0">'
                    '<stop offset="0.5" stop-color="#5e7a9b" stop-opacity="0.32"/>'
                    '<stop offset="0.5" stop-color="#7c8f6f" stop-opacity="0.32"/></linearGradient>\n</defs>')


def node(x, y, w, h, name, sub="", focal=False, tag=None, kind="step"):
    fill, stroke = ("#ffffff", INK)
    if focal:
        fill, stroke = ACC_T, ACC
    elif kind == "state":
        fill, stroke = "rgba(45,49,66,0.05)", MUTED
    elif kind == "input":
        fill, stroke = "rgba(79,93,117,0.10)", SOFT
    elif kind in SRC:
        fill, stroke = SRC[kind]
    cx = x + w // 2
    out = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{PAPER}"/>',
           f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{fill}" stroke="{stroke}" stroke-width="1"/>']
    if tag:
        tw = 8 + 6 * len(tag)
        tw += (4 - tw % 4) % 4
        out.append(f'<rect x="{x+8}" y="{y+8}" width="{tw}" height="12" rx="2" fill="transparent" stroke="{stroke}" stroke-opacity="0.4" stroke-width="0.8"/>')
        out.append(t(x + 8 + tw // 2, y + 17, tag, 8, stroke, MONO, ls="0.08em"))
    ny = y + h // 2 + (0 if sub else 4) + (8 if tag and w < 300 else 0)
    out.append(t(cx, ny, name, 12, INK, SANS, 600))
    if sub:
        out.append(t(cx, ny + 16, sub, 8, MUTED, MONO))
    return "\n".join(out)


def label(x, y, w, s, color=SOFT):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="12" rx="2" fill="{PAPER}"/>' +
            t(x + w // 2, y + 9, s, 8, color, MONO, ls="0.06em"))


def vline(x, y1, y2, accent=False, dashed=False):
    c, m = (ACC, "arrow-accent") if accent else (MUTED, "arrow")
    d = ' stroke-dasharray="5,4"' if dashed else ""
    return f'<line x1="{x}" y1="{y1}" x2="{x}" y2="{y2}" stroke="{c}" stroke-width="1.2"{d} marker-end="url(#{m})"/>'


def hline(x1, x2, y):
    return f'<line x1="{x1}" y1="{y}" x2="{x2}" y2="{y}" stroke="{MUTED}" stroke-width="1.2" marker-end="url(#arrow)"/>'


def svg(slug, w, h, title, desc, body):
    return (f'<svg viewBox="0 0 {w} {h}" xmlns="http://www.w3.org/2000/svg" role="img" '
            f'aria-labelledby="{slug}-title {slug}-desc">\n<title id="{slug}-title">{e(title)}</title>\n'
            f'<desc id="{slug}-desc">{e(desc)}</desc>\n{DEFS}\n<rect width="100%" height="100%" fill="{PAPER}"/>\n{body}\n</svg>')


def legend(y, w, items):
    out = [f'<line x1="40" y1="{y-8}" x2="{w-40}" y2="{y-8}" stroke="rgba(45,49,66,0.10)" stroke-width="0.8"/>',
           t(40, y + 8, "LEGEND", 8, MUTED, MONO, anchor="start", ls="0.14em")]
    x = 120
    for kind, text in items:
        if kind == "focal":
            out.append(f'<rect x="{x}" y="{y}" width="16" height="12" rx="2" fill="{ACC_T}" stroke="{ACC}"/>')
        elif kind == "step":
            out.append(f'<rect x="{x}" y="{y}" width="16" height="12" rx="2" fill="#fff" stroke="{INK}"/>')
        elif kind == "input":
            out.append(f'<rect x="{x}" y="{y}" width="16" height="12" rx="2" fill="rgba(79,93,117,0.10)" stroke="{SOFT}"/>')
        elif kind == "state":
            out.append(f'<rect x="{x}" y="{y}" width="16" height="12" rx="2" fill="rgba(45,49,66,0.05)" stroke="{MUTED}"/>')
        elif kind in SRC:
            f, s = SRC[kind]
            out.append(f'<rect x="{x}" y="{y}" width="16" height="12" rx="2" fill="{f}" stroke="{s}"/>')
        elif kind == "dash":
            out.append(f'<line x1="{x}" y1="{y+6}" x2="{x+16}" y2="{y+6}" stroke="{MUTED}" stroke-width="1.2" stroke-dasharray="5,4"/>')
        out.append(t(x + 24, y + 9, text, 8, MUTED, MONO, anchor="start"))
        x += 32 + 6 * len(text)
        x += (4 - x % 4) % 4
    return "\n".join(out)


# ---------- Workflow swimlane ----------
def workflow():
    W, H = 1180, 408
    b = []
    for y, strong in ((80, True), (160, False), (240, False), (320, True)):
        b.append(f'<line x1="40" y1="{y}" x2="{W-40}" y2="{y}" stroke="rgba(45,49,66,{0.22 if strong else 0.10})" stroke-width="1"/>')
    b.append(f'<line x1="148" y1="80" x2="148" y2="320" stroke="rgba(45,49,66,0.22)" stroke-width="1"/>')
    b.append(t(44, 124, "YOU", 8, MUTED, MONO, anchor="start", ls="0.18em"))
    b.append(t(44, 200, "ORCHESTRATOR", 8, MUTED, MONO, anchor="start", ls="0.12em"))
    b.append(t(44, 212, "session you talk to", 8, SOFT, MONO, anchor="start"))
    b.append(t(44, 280, "STAGE SESSIONS", 8, MUTED, MONO, anchor="start", ls="0.12em"))
    b.append(t(44, 292, "fresh · opus medium", 8, SOFT, MONO, anchor="start"))
    b.append(t(40, 52, "COLUMNS = STAGES, LEFT TO RIGHT", 8, SOFT, MONO, anchor="start", ls="0.14em"))
    # arrows first
    b += [vline(196, 144, 176), vline(244, 176, 144, dashed=True), vline(340, 224, 248),
          vline(380, 248, 224, dashed=True), hline(420, 440, 280), hline(560, 580, 280),
          hline(700, 720, 280), hline(840, 860, 280), vline(900, 248, 224), vline(920, 176, 144),
          vline(1060, 224, 248)]
    b += [label(252, 152, 40, "RELAY"), label(276, 228, 56, "DISPATCH"), label(388, 228, 32, "ASK"),
          label(836, 228, 56, "READY"), label(928, 152, 40, "MERGE"), label(976, 228, 76, "AFTER MERGE")]
    b += [node(160, 96, 120, 48, "You", "ask · answer · approve", kind="input"),
          node(860, 96, 120, 48, "Merge", "your final look", kind="input"),
          node(160, 176, 960, 48, "Orchestrator", "routes each stage · relays questions · never edits code", focal=True, tag="AI-WORKFLOW"),
          node(1000, 248, 120, 64, "Tidy", "worktrees · specs · junk", kind="step", tag="AI-WORKFLOW"),
          node(300, 248, 120, 64, "Grill", "grilling", kind="matt", tag="MATT"),
          node(440, 248, 120, 64, "Spec + tickets", "steps in brief", kind="step", tag="AI-WORKFLOW"),
          node(580, 248, 120, 64, "Implement", "steps in brief · worktree", kind="step", tag="AI-WORKFLOW"),
          node(720, 248, 120, 64, "Verify", "2–3 reviewers · verify", kind="step", tag="AI-WORKFLOW"),
          node(860, 248, 120, 64, "Open PR", "pr-flow · CI green", kind="mixed", tag="MATT+AI-WORKFLOW")]
    b.append(legend(H - 48, W, [("input", "you"), ("focal", "ai-workflow (this repo)"), ("matt", "mattpocock-skills"),
                                ("mixed", "ai-workflow + Matt"), ("dash", "question relay")]))
    return svg("workflow", W, H, "Proposed ai-workflow pipeline",
               "Swimlane showing you sending a request to an orchestrator session, which dispatches fresh sessions for grill (mattpocock-skills), spec, implement and verify (steps in each brief), and PR (ai-workflow's pr-flow with Matt's pr body), relays their questions to you, hands the ready PR back for you to merge, then dispatches a tidy session that prunes worktrees, closes specs and removes dead files.",
               "\n".join(b))
