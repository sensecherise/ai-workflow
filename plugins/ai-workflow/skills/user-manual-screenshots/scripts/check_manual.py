#!/usr/bin/env python3
"""check_manual.py — every image the manual references exists, and which screenshots are unused

Usage: python3 check_manual.py <book-dir> [--md manual-th.md] [--forbid "mock|e2e|localhost|/api/"]
Exit 1 on a missing image or a forbidden word in the manual text (end readers must not see code/test terms).
"""
import pathlib, re, sys

if len(sys.argv) < 2:
    sys.exit(__doc__)
book = pathlib.Path(sys.argv[1]).resolve()
md_name = sys.argv[sys.argv.index("--md") + 1] if "--md" in sys.argv else None
mds = [book / md_name] if md_name else sorted(book.glob("manual-*.md"))
forbid = re.compile(sys.argv[sys.argv.index("--forbid") + 1] if "--forbid" in sys.argv else r"\bmock\b|\be2e\b|localhost|/api/|\.tsx?\b|\(ทดสอบ\)", re.I)

bad = 0
refs: set[str] = set()
for md in mds:
    text = md.read_text(encoding="utf-8")
    for n, line in enumerate(text.splitlines(), 1):
        for src in re.findall(r"!\[[^\]]*\]\(([^)\s]+)\)|<img[^>]+src=\"([^\"]+)\"", line):
            s = src[0] or src[1]
            refs.add(s)
            if not (book / s).exists():
                print(f"MISSING  {md.name}:{n}  {s}"); bad += 1
        stripped = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", line)  # image paths are allowed to contain anything
        if (m := forbid.search(stripped)):
            print(f"FORBID   {md.name}:{n}  \"{m.group(0)}\"  {line.strip()[:90]}"); bad += 1

shots = book / "screenshots"
unused = sorted(p.name for p in shots.glob("*.png") if f"screenshots/{p.name}" not in refs) if shots.exists() else []
for u in unused:
    print(f"UNUSED   screenshots/{u}")
print(f"{len(refs)} images referenced · {len(unused)} unused · {bad} problem(s)")
sys.exit(1 if bad else 0)
