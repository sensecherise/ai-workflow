#!/usr/bin/env python3
"""
Surgically set two cells in an .xlsx, preserving everything openpyxl would destroy.

    python3 flip_cell.py book.xlsx Login TC_042 Pass "verified on dev" --expect Retest

Why not openpyxl: `load_workbook(...).save(...)` re-serialises the whole package from a lossy
model. Cross-sheet dropdowns are stored as `x14:dataValidation` inside the worksheet's <extLst>,
which openpyxl does not round-trip -- it writes the file back without them, silently. Charts,
images, conditional formatting and comments go the same way.

So: patch the one worksheet's XML, copy every other zip member through byte-for-byte, and assert
the data-validation count is unchanged.
"""
import argparse
import re
import shutil
import sys
import zipfile
from xml.sax.saxutils import escape
import xml.etree.ElementTree as ET

MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
RELS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
q = lambda ns, tag: f"{{{ns}}}{tag}"
norm = lambda s: " ".join((s or "").split())


def sheet_path(z: zipfile.ZipFile, sheet_name: str) -> str:
    """Tab order is not file order: 'Login' is often sheet2.xml. Resolve through the rels."""
    wb = ET.fromstring(z.read("xl/workbook.xml"))
    rid = next(s.get(q(RELS, "id")) for s in wb.iter(q(MAIN, "sheet")) if s.get("name") == sheet_name)
    rels = ET.fromstring(z.read("xl/_rels/workbook.xml.rels"))
    target = next(r.get("Target") for r in rels if r.get("Id") == rid)
    return target.lstrip("/") if target.startswith("/") else "xl/" + target.replace("../", "")


def shared_strings(z: zipfile.ZipFile) -> list[str]:
    if "xl/sharedStrings.xml" not in z.namelist():
        return []
    root = ET.fromstring(z.read("xl/sharedStrings.xml"))
    return ["".join(t.text or "" for t in si.iter(q(MAIN, "t"))) for si in root.findall(q(MAIN, "si"))]


def cell_text(c, shared: list[str]) -> str:
    t, v = c.get("t"), c.find(q(MAIN, "v"))
    if t == "s":
        return shared[int(v.text)] if v is not None else ""
    if t == "inlineStr":
        is_el = c.find(q(MAIN, "is"))
        return "".join(x.text or "" for x in is_el.iter(q(MAIN, "t"))) if is_el is not None else ""
    return v.text if v is not None else ""


def count_validations(path: str) -> int:
    """Both the plain block and the x14 extension block. This is the check that catches the kill."""
    n = 0
    with zipfile.ZipFile(path) as z:
        for m in z.namelist():
            if m.startswith("xl/worksheets/") and m.endswith(".xml"):
                xml = z.read(m).decode("utf-8", "replace")
                n += len(re.findall(r"<(?:x14:)?dataValidation\b", xml))
    return n


def col_letters(ref: str) -> str:
    return re.match(r"[A-Z]+", ref).group(0)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("xlsx"); ap.add_argument("sheet"); ap.add_argument("key")
    ap.add_argument("status"); ap.add_argument("remark")
    ap.add_argument("--key-header", default="Scenario ID")
    ap.add_argument("--status-header", default="Pass/ Not Pass")
    ap.add_argument("--remark-header", default="Remark")
    ap.add_argument("--expect", help="refuse unless the status cell currently reads this")
    ap.add_argument("--group", help="group header (e.g. a 'DEV' banner) bounding which column block to edit; "
                                    "required when the same header text repeats across blocks")
    a = ap.parse_args()

    backup = a.xlsx + ".bak"
    shutil.copy2(a.xlsx, backup)
    before = count_validations(a.xlsx)

    with zipfile.ZipFile(a.xlsx) as z:
        spath = sheet_path(z, a.sheet)
        shared = shared_strings(z)
        sheet_xml = z.read(spath).decode("utf-8")

    root = ET.fromstring(sheet_xml.encode())
    data = root.find(q(MAIN, "sheetData"))

    def cnum(letters: str) -> int:
        n = 0
        for ch in letters:
            n = n * 26 + (ord(ch) - 64)
        return n

    # A group banner ("DEV" / "SIT") sits above the header row and bounds a block of columns.
    # Without it, a repeated header like "Pass/ Not Pass" resolves to whichever block comes last.
    lo, hi = 0, 10**6
    if a.group:
        for row in data.findall(q(MAIN, "row")):
            cells = [(cnum(col_letters(c.get("r"))), norm(cell_text(c, shared))) for c in row.findall(q(MAIN, "c"))]
            hit = [n for n, t in cells if t == a.group]
            if hit:
                lo = hit[0]
                later = [n for n, t in cells if n > lo and t]
                hi = min(later) if later else hi
                break
        if not lo:
            sys.exit(f"group header {a.group!r} not found")

    # Header row: the one carrying the key header. Never assume row 1.
    # Keep the FIRST occurrence of each header inside the bounded block: the same text repeats
    # across blocks, and dict-overwrite would silently hand you the wrong column.
    hdr = {}
    for row in data.findall(q(MAIN, "row")):
        labels: dict[str, str] = {}
        for c in row.findall(q(MAIN, "c")):
            letters, text = col_letters(c.get("r")), norm(cell_text(c, shared))
            if not text or text in labels:
                continue
            n = cnum(letters)
            # the key column usually sits left of the group block; only bound the block-local headers
            if text in (a.status_header, a.remark_header) and not (lo <= n < hi):
                continue
            labels[text] = letters
        if a.key_header in labels:
            hdr = labels
            break
    for want in (a.key_header, a.status_header, a.remark_header):
        if want not in hdr:
            sys.exit(f"header {want!r} not found in block; saw {sorted(k for k in hdr if k)[:12]}")

    # Exactly one row may match the business key.
    matches = []
    for row in data.findall(q(MAIN, "row")):
        for c in row.findall(q(MAIN, "c")):
            if col_letters(c.get("r")) == hdr[a.key_header] and norm(cell_text(c, shared)) == a.key:
                matches.append(int(row.get("r")))
    if len(matches) != 1:
        sys.exit(f"expected exactly 1 row for {a.key!r}, found {len(matches)}: {matches}")
    r = matches[0]

    status_ref, remark_ref = f"{hdr[a.status_header]}{r}", f"{hdr[a.remark_header]}{r}"

    # Guard: refuse to flip a cell that is not what we think it is.
    if a.expect:
        cur = ""
        for row in data.findall(q(MAIN, "row")):
            if int(row.get("r")) == r:
                for c in row.findall(q(MAIN, "c")):
                    if c.get("r") == status_ref:
                        cur = norm(cell_text(c, shared))
        if cur != a.expect:
            sys.exit(f"refusing: {status_ref} reads {cur!r}, expected {a.expect!r}")

    # Reuse the existing shared-string index for the status word; never append to the table.
    if a.status not in shared:
        sys.exit(f"{a.status!r} is not in sharedStrings; add it in Excel once, or write it inline")
    idx = shared.index(a.status)

    def repl_cell(xml: str, ref: str, new: str) -> str:
        pat = re.compile(rf'<c r="{ref}"[^>]*?(?:/>|>.*?</c>)', re.S)
        if not pat.search(xml):
            sys.exit(f"cell {ref} not present in the sheet XML; refusing to invent it")
        return pat.sub(new, xml, count=1)

    # Preserve each cell's style index `s=` -- dropping it repaints the cell.
    def style_of(ref: str) -> str:
        m = re.search(rf'<c r="{ref}"([^>]*)>', sheet_xml) or re.search(rf'<c r="{ref}"([^>]*)/>', sheet_xml)
        s = re.search(r's="(\d+)"', m.group(1)) if m else None
        return f' s="{s.group(1)}"' if s else ""

    out_xml = sheet_xml
    out_xml = repl_cell(out_xml, status_ref, f'<c r="{status_ref}" t="s"{style_of(status_ref)}><v>{idx}</v></c>')
    out_xml = repl_cell(out_xml, remark_ref,
                        f'<c r="{remark_ref}" t="inlineStr"{style_of(remark_ref)}><is><t>{escape(a.remark)}</t></is></c>')

    # Re-zip: the edited sheet, everything else byte-for-byte.
    tmp = a.xlsx + ".tmp"
    with zipfile.ZipFile(a.xlsx) as zin, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            zout.writestr(item, out_xml.encode("utf-8") if item.filename == spath else zin.read(item.filename))
    shutil.move(tmp, a.xlsx)

    after = count_validations(a.xlsx)
    if after != before:
        shutil.copy2(backup, a.xlsx)
        sys.exit(f"validations {before} -> {after}: dropdowns destroyed. Restored from backup.")

    print(f"{a.sheet}!{status_ref} -> {a.status}; remark set. validations intact: {after}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
