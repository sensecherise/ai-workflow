#!/usr/bin/env python3
"""build_pdf.py — <book-dir>/manual-<lang>.md → HTML (images inlined) → PDF with headless Chrome

Usage: PYTHONUTF8=1 python3 build_pdf.py <book-dir> "<title>" [--md manual-th.md] [--out book.pdf] [--small] [--keep-html]
Needs: python `markdown` (pip install markdown), Pillow for --small, and Chrome/Chromium.
Chrome is found from $CHROME, the usual install paths, or Playwright's browser cache.
No Thai font installed = Thai renders as boxes: install Sarabun / Noto Sans Thai, or check pages after building.
"""
import base64, glob, io, os, pathlib, platform, re, shutil, subprocess, sys, tempfile

import markdown


def arg(flag, default=None):
    return sys.argv[sys.argv.index(flag) + 1] if flag in sys.argv else default


if len(sys.argv) < 3:
    sys.exit(__doc__)
BOOK = pathlib.Path(sys.argv[1]).resolve()
TITLE = sys.argv[2]
MD = BOOK / arg("--md", next((p.name for p in sorted(BOOK.glob("manual-*.md"))), "manual-th.md"))
OUT = pathlib.Path(arg("--out", str(BOOK / (MD.stem + ".pdf")))).resolve()


def find_chrome() -> str:
    if os.environ.get("CHROME"):
        return os.environ["CHROME"]
    cands = {
        "Darwin": ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                   "/Applications/Chromium.app/Contents/MacOS/Chromium",
                   "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"],
        "Windows": [r"C:\Program Files\Google\Chrome\Application\chrome.exe",
                    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"],
    }.get(platform.system(), [])
    cands += [shutil.which(n) or "" for n in ("google-chrome", "chromium", "chromium-browser", "chrome")]
    home = pathlib.Path.home()
    for cache in (home / "Library/Caches/ms-playwright", home / ".cache/ms-playwright", home / "AppData/Local/ms-playwright"):
        cands += sorted(glob.glob(str(cache / "chromium-*/chrome-*/**/Chromium")), reverse=True)
        cands += sorted(glob.glob(str(cache / "chromium-*/chrome-*/**/Google Chrome for Testing")), reverse=True)
        cands += sorted(glob.glob(str(cache / "chromium-*/chrome-*/chrome*")), reverse=True)
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    sys.exit("Chrome not found — set CHROME=/path/to/chrome")


def img_data_uri(p: pathlib.Path) -> str:
    if not p.exists():
        sys.exit(f"missing image: {p}")
    if "--small" not in sys.argv:
        return "data:image/png;base64," + base64.b64encode(p.read_bytes()).decode()
    # JPEG q82: Chrome embeds JPEG into the PDF as-is — several times smaller, screen text stays readable
    from PIL import Image
    buf = io.BytesIO()
    Image.open(p).convert("RGB").save(buf, "JPEG", quality=82, optimize=True)
    return "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode()


body = markdown.markdown(MD.read_text(encoding="utf-8"), extensions=["tables", "sane_lists", "toc"])
body = re.sub(r'src="([^":]+\.(?:png|jpe?g))"', lambda m: 'src="%s"' % img_data_uri(BOOK / m.group(1)), body)

CSS = """
@page { size: A4; margin: 18mm 16mm 20mm 16mm; @bottom-center { content: counter(page); font: 9pt 'Sarabun','Thonburi','Noto Sans Thai',sans-serif; color: #667; } }
html { font-family: 'Sarabun','IBM Plex Sans Thai','Thonburi','Noto Sans Thai','Leelawadee UI',sans-serif; font-size: 11.5pt; line-height: 1.65; color: #1b1f2a; }
h1 { font-size: 26pt; color: #1a2b5c; margin: 0 0 6pt; }
h2 { font-size: 17pt; color: #1a2b5c; border-bottom: 2px solid #1a2b5c; padding-bottom: 3pt; margin-top: 0; page-break-before: always; }
h3 { font-size: 13.5pt; color: #1a2b5c; margin: 18pt 0 6pt; page-break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 8pt 0 12pt; font-size: 10.5pt; }
tr { page-break-inside: avoid; }
th { background: #1a2b5c; color: #fff; text-align: left; padding: 5pt 7pt; }
td { border: 1px solid #d6d9e2; padding: 4pt 7pt; vertical-align: top; }
img { max-width: 100%; max-height: 120mm; border: 1px solid #d6d9e2; border-radius: 4px; display: block; margin: 8pt auto; page-break-inside: avoid; }
blockquote { margin: 8pt 0; padding: 6pt 12pt; background: #fff7e6; border-left: 4px solid #e8a317; }
blockquote p { margin: 0; }
hr { border: 0; border-top: 1px solid #d6d9e2; margin: 12pt 0; }
code { font-size: 10pt; }
"""
html = f'<!doctype html><html lang="th"><head><meta charset="utf-8"><title>{TITLE}</title><style>{CSS}</style></head><body>{body}</body></html>'
# the first h2 after the cover must not force a blank page
html = html.replace("<h2", '<h2 style="page-break-before:auto"', 1)
tmp = pathlib.Path(tempfile.mkdtemp()) / "manual.html"
tmp.write_text(html, encoding="utf-8")
if "--keep-html" in sys.argv:
    (BOOK / (MD.stem + ".html")).write_text(html, encoding="utf-8")
subprocess.run([find_chrome(), "--headless=new", "--no-sandbox", "--disable-gpu", "--no-pdf-header-footer",
                f"--print-to-pdf={OUT}", tmp.as_uri()], check=True, capture_output=True)
print("wrote", OUT, OUT.stat().st_size, "bytes")
