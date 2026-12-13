#!/usr/bin/env python3
"""README diagrams. Run from anywhere: python3 -I docs/readme/gen.py  (writes *.html next to this file)."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from diagrams import (ACC, INK, MONO, MUTED, PAPER, SOFT, e, hline, legend,  # noqa: E402
                      node, svg, t)


def eyebrow(x, y, s, color=MUTED, anchor="start"):
    return t(x, y, s, 8, color, MONO, 600, anchor=anchor, ls="0.14em")


def hair(y, x1, x2, strong=False):
    return f'<line x1="{x1}" y1="{y}" x2="{x2}" y2="{y}" stroke="rgba(45,49,66,{0.22 if strong else 0.10})" stroke-width="1"/>'


# ---------- 1 · Get started: once per Mac, once per project, every task ----------
def setup():
    W, H = 1120, 384
    cw, gap, cx0, rh, top = 256, 40, 232, 88, 72
    rows = [
        ("1 · ONCE PER MAC", "installs Matt · pstack · diagram-design", [
            ("Add four marketplaces", "claude plugin marketplace add … ×4", "step", "TERMINAL"),
            ("Install the plugin", "claude plugin install ai-workflow@ai-workflow", "step", "TERMINAL"),
            ("Set up this Mac", "/ai-workflow:setup-machine", "step", "AI-WORKFLOW")]),
        ("2 · ONCE PER PROJECT", "run inside the repo", [
            ("Open the repo", "cd <repo> && claude", "input", "YOU"),
            ("Set up the project", "/ai-workflow:setup-project", "step", "AI-WORKFLOW"),
            ("Commit the setup", "CLAUDE.md block · docs/work/INDEX.md", "input", "YOU")]),
        ("3 · EVERY TASK", "every session is the orchestrator", [
            ("Say what you want", "add CSV export to the report", "focal", "YOU"),
            ("Answer and approve", "grill questions · PR review", "input", "YOU"),
            ("Merge, then tidy", "it merges on green CI · tidies", "input", "ORCHESTRATOR")]),
    ]
    b = [eyebrow(40, 44, "TOP TO BOTTOM · EACH ROW LEFT TO RIGHT", SOFT)]
    for r, (lane, sub, cells) in enumerate(rows):
        y = top + r * rh
        b.append(hair(y - 12, 40, W - 40, strong=(r == 0)))
        b.append(eyebrow(40, y + 28, lane, INK))
        b.append(t(40, y + 42, sub, 8, SOFT, MONO, anchor="start"))
        for i in range(len(cells) - 1):
            x = cx0 + i * (cw + gap) + cw
            b.append(hline(x, x + gap, y + 32))
        for i, (name, cmd, kind, tag) in enumerate(cells):
            b.append(node(cx0 + i * (cw + gap), y, cw, 64, name, cmd, focal=(kind == "focal"),
                          tag=tag, kind="step" if kind == "focal" else kind))
    b.append(hair(top + 3 * rh - 12, 40, W - 40, strong=True))
    b.append(legend(H - 32, W, [("step", "a command you type"), ("input", "no command: you, or the orchestrator"),
                                ("focal", "where every task starts, no command")]))
    return svg("setup", W, H, "Getting started with ai-workflow",
               "Three rows. Once per Mac: add the four marketplaces (three dependencies plus ai-workflow) in a terminal, install the plugin, run setup-machine. Once per project: open the repo, run setup-project, commit the CLAUDE.md block and docs/work index. Every task: just say what you want and the session acts as the orchestrator, answer its grill questions and approve, then it merges once verify and CI pass, and runs tidy.",
               "\n".join(b))


# ---------- 3 · Routes x stages, with the skill that runs each cell ----------
STAGES = [("GRILL", "orchestrator"), ("SPEC + TICKETS", "stage session"), ("IMPLEMENT", "stage session · worktree"),
          ("VERIFY", "stage session"), ("OPEN PR", "stage session"), ("MERGE", "orchestrator"), ("TIDY", "stage session")]
WRITES = ["grill.md · ADR drafts", "spec.md · tickets/", "commits on a branch", "review findings",
          "PR body · CI green", "base branch", "ADR · glossary · INDEX"]
TIDY = ("Tidy", "/ai-workflow:tidy", "step", "AI-WORKFLOW")
PR = ("Open PR", "pr-flow · CI green", "mixed", "MATT+AI-WORKFLOW")
MERGE = ("Merge", "after verify + CI", "step", "AI-WORKFLOW")
ROUTES = [
    ("FEATURE", "new behaviour", [("Grill", "grilling", "matt", "MATT"),
                                  ("Spec + tickets", "steps in brief", "step", "AI-WORKFLOW"),
                                  ("Implement", "test first", "step", "AI-WORKFLOW"),
                                  ("Verify", "2–3 reviewers", "step", "AI-WORKFLOW"), PR,
                                  MERGE, TIDY]),
    ("BUG", "something broken", [None, None, ("Repro + fix", "failing test first", "step", "AI-WORKFLOW"),
                                 ("Verify", "2–3 reviewers", "step", "AI-WORKFLOW"), PR, MERGE, TIDY]),
    ("CHORE", "deps · config · docs", [None, None, ("Implement", "test first or exempt", "step", "AI-WORKFLOW"),
                                       None, PR, ("Merge", "yours: no verify", "input", "YOU"), TIDY]),
]


def routes():
    cw, gap, cx0, rh, top = 132, 24, 184, 88, 112
    W = cx0 + 7 * cw + 6 * gap + 40
    H = top + 3 * rh + 80
    b = []
    for i, (stage, who) in enumerate(STAGES):
        cx = cx0 + i * (cw + gap) + cw // 2
        b.append(eyebrow(cx, 52, stage, INK, anchor="middle"))
        b.append(t(cx, 68, who, 8, ACC if who == "you" else SOFT, MONO))
    b.append(eyebrow(40, 52, "STAGE", MUTED))
    b.append(t(40, 68, "run by", 8, SOFT, MONO, anchor="start"))
    for r, (route, sub, cells) in enumerate(ROUTES):
        y = top + r * rh
        b.append(hair(y - 16, 40, W - 40, strong=(r == 0)))
        b.append(eyebrow(40, y + 28, route, INK))
        b.append(t(40, y + 42, sub, 8, SOFT, MONO, anchor="start"))
        live = [i for i, c in enumerate(cells) if c]
        for a, z in zip(live, live[1:]):
            b.append(hline(cx0 + a * (cw + gap) + cw, cx0 + z * (cw + gap), y + 32))
        for i, c in enumerate(cells):
            if c:
                name, cmd, kind, tag = c
                b.append(node(cx0 + i * (cw + gap), y, cw, 64, name, cmd, focal=(kind == "focal"),
                              tag=tag, kind="input" if kind == "focal" else kind))
    wy = top + 3 * rh - 16
    b.append(hair(wy, 40, W - 40, strong=True))
    b.append(eyebrow(40, wy + 28, "WRITES", MUTED))
    for i, w in enumerate(WRITES):
        b.append(t(cx0 + i * (cw + gap) + cw // 2, wy + 28, w, 8, MUTED, MONO))
    b.append(legend(H - 32, W, [("matt", "mattpocock-skills"), ("mixed", "ai-workflow + Matt"),
                                ("step", "ai-workflow"), ("input", "you")]))
    return svg("routes", W, H, "ai-workflow routes and the skill behind each stage",
               "Grid of three routes against seven stages. Feature runs grill (Matt's grilling), spec and tickets (steps in the brief), implement (steps in the brief, each behaviour test written first and shown failing), verify (two or three independent reviewers), open PR (pr-flow with Matt's pr body, CI green), merge by the orchestrator once verify and CI pass, and tidy. Bug skips grill and spec and starts at repro and fix, failing test first. Chore skips grill, spec and verify, so its merge is yours; its implement is test first too, unless the change is docs-only or config-only and changes no behaviour. The orchestrator runs grill and merge; stage sessions run the rest.",
               "\n".join(b))


# ---------- 4 · Repo layouts after setup-project: single, monorepo, workspace ----------
# (depth, name, note, made-by) · made-by in repo | matt | code
LAYOUTS = [
    ("SINGLE REPO", "one git, one app", [
        (0, "my-app/", "", "code"),
        (1, "CLAUDE.md", "ai-workflow block", "repo"),
        (1, "GLOSSARY.md", "when first needed", "matt"),
        (1, "docs/", "", "code"),
        (2, "adr/", "when first needed", "matt"),
        (2, "agents/", "issue tracker", "repo"),
        (2, "work/INDEX.md", "agents read first", "repo"),
        (2, "work/001-csv-export/", "gone at tidy", "repo"),
        (1, ".claude/skills/verify-…/", "optional", "repo"),
        (1, "src/", "", "code")]),
    ("MONOREPO", "one git, many packages", [
        (0, "platform/", "", "code"),
        (1, "CLAUDE.md", "ai-workflow block", "repo"),
        (1, "GLOSSARY-MAP.md", "a line per package", "repo"),
        (1, "docs/", "", "code"),
        (2, "adr/", "when first needed", "matt"),
        (2, "agents/", "issue tracker", "repo"),
        (2, "work/INDEX.md", "one for all packages", "repo"),
        (1, "packages/", "", "code"),
        (2, "api/GLOSSARY.md", "when first needed", "matt"),
        (2, "web/GLOSSARY.md", "when first needed", "matt")]),
    ("WORKSPACE", "a folder of git repos", [
        (0, "workspace/", "becomes its own git", "repo"),
        (1, ".gitignore", "whitelist", "repo"),
        (1, "CLAUDE.md", "block + repo map", "repo"),
        (1, "GLOSSARY-MAP.md", "a line per repo", "repo"),
        (1, "contracts/README.md", "cross-repo log", "repo"),
        (1, "docs/agents/", "issue tracker", "repo"),
        (1, "docs/work/INDEX.md", "work across repos", "repo"),
        (1, "service-a/", "own git, ignored", "code"),
        (1, "service-b/", "own git, ignored", "code")]),
]
CHIP = {"repo": ("#ffffff", INK), "matt": ("rgba(94,122,155,0.32)", "#5e7a9b"),
        "pstack": ("rgba(124,143,111,0.32)", "#7c8f6f"), "code": ("rgba(79,93,117,0.10)", SOFT)}


def layouts():
    pw, gap, x0, top, rh = 352, 32, 40, 120, 28
    W = x0 * 2 + 3 * pw + 2 * gap
    H = top + max(len(r) for *_, r in LAYOUTS) * rh + 72
    b = [eyebrow(40, 40, "WHAT /AI-WORKFLOW:SETUP-PROJECT LEAVES IN EACH LAYOUT", SOFT)]
    b.append(hair(52, 40, W - 40, strong=True))
    for p, (name, sub, rows) in enumerate(LAYOUTS):
        px = x0 + p * (pw + gap)
        b.append(eyebrow(px, 76, name, INK))
        b.append(t(px, 92, sub, 8, SOFT, MONO, anchor="start"))
        ys = [top + i * rh for i in range(len(rows))]
        xs = [px + 24 + d * 16 for d, *_ in rows]
        for i, (d, *_r) in enumerate(rows):  # one guide per parent, a tick per child
            kids = [j for j in range(i + 1, len(rows))
                    if rows[j][0] == d + 1 and all(rows[k][0] > d for k in range(i + 1, j + 1))]
            if not kids:
                continue
            gx = xs[i] + 4
            b.append(f'<line x1="{gx}" y1="{ys[i] + 8}" x2="{gx}" y2="{ys[kids[-1]]}" stroke="rgba(45,49,66,0.30)" stroke-width="1"/>')
            for j in kids:
                b.append(f'<line x1="{gx}" y1="{ys[j]}" x2="{xs[j] - 4}" y2="{ys[j]}" stroke="rgba(45,49,66,0.30)" stroke-width="1"/>')
        for i, (d, fname, note, src) in enumerate(rows):
            y = ys[i]
            f, st = CHIP[src]
            b.append(f'<rect x="{px}" y="{y - 8}" width="12" height="12" rx="2" fill="{f}" stroke="{st}" stroke-width="0.8"/>')
            b.append(t(xs[i], y + 4, fname, 12, INK, MONO, 600 if fname.endswith("/") else None, anchor="start"))
            if note:
                b.append(t(px + pw, y + 4, note, 8, MUTED, MONO, anchor="end"))
    for p in (1, 2):
        x = x0 + p * (pw + gap) - gap // 2
        b.append(f'<line x1="{x}" y1="{64}" x2="{x}" y2="{H - 64}" stroke="rgba(45,49,66,0.10)" stroke-width="1"/>')
    b.append(legend(H - 32, W, [("step", "ai-workflow setup-project"), ("matt", "mattpocock-skills"),
                                ("input", "your code")]))
    return svg("layouts", W, H, "Repo layouts after setup-project",
               "Three file trees. A single repo gets an ai-workflow block in CLAUDE.md and docs/work/INDEX.md with one folder per live feature, plus docs/agents/issue-tracker.md, Matt's glossary and ADRs when first needed and an optional verify skill written by setup-project. A monorepo adds GLOSSARY-MAP.md with one line per package and keeps one work index for all packages. A folder of several git repos becomes its own small workspace repo with a whitelist .gitignore, CLAUDE.md with a repo map, GLOSSARY-MAP.md, contracts/ and docs/work/, while each sub-repo keeps its own git and is ignored.",
               "\n".join(b))


PAGE = '''<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>{title}</title>
<link href="https://fonts.googleapis.com/css2?family=Instrument+Serif:ital@0;1&family=Geist:wght@400;500;600&family=Geist+Mono:wght@400;500;600&display=swap" rel="stylesheet">
<style>*{{box-sizing:border-box;margin:0;padding:0}}body{{background:{paper};padding:2rem}}svg{{display:block;width:100%;max-width:{w}px;margin:0 auto}}</style>
</head><body>{svg}</body></html>'''

if __name__ == "__main__":
    for slug, title, fn in (("setup", "ai-workflow setup", setup), ("routes", "ai-workflow routes", routes),
                           ("layouts", "ai-workflow repo layouts", layouts)):
        s = fn()
        w = s.split('viewBox="0 0 ')[1].split(" ")[0]
        with open(os.path.join(HERE, f"{slug}.html"), "w") as f:
            f.write(PAGE.format(title=e(title), paper=PAPER, w=w, svg=s))
        print("wrote", slug)
