"""Fail when a tracked file's path or text names a private term, a home folder or a personal webmail address.

Usage: python3 -I public-tree.py <repo root> <hash file>
Prints one "<file>:<line>: <kind> <match>" line per hit (line "path" for a hit in the file's path) and exits 1,
prints nothing and exits 0 when clean, or prints an error and exits 2 when <repo root> is not a git work tree.
A private term matches when the sha256 of a whole word, or of a run of consecutive words joined by "-", is in
<hash file>. Words come from runs of letters and digits joined by "-", "_" or ".", split again at camelCase
and letter-digit boundaries, and lowercased: "x-a-b-y", "A_B_DIR", "a.b" and "ABLock" all yield "a-b" or "a".
A segment of 7 or more hex digits, all lowercase or all uppercase, in which letters and digits alternate at least
twice (a letter run between digits, or a digit run between letters: a git SHA, a UUID's long groups) is one word
and is not split, so letters between its digits never read as a term; it is still matched whole, and as part of a
run. A name glued to a number ("name2025", "2025name") alternates only once, and a mixed-case run ("DeadBeef1a2")
is not one case, so both are still split and checked. A word made only of the letters a-f inside such a one-case,
alternating hex run is not checked: that is accepted, because this check catches accidents, not deliberate hiding
(spacing a term out or swapping in a lookalike letter already gets past it).
"""
import hashlib, re, subprocess, sys

MAX_WORDS = 4  # the longest term, in words, the check can match
root, hash_file = sys.argv[1], sys.argv[2]
digests = {l.strip() for l in open(hash_file) if l.strip() and not l.startswith("#")}
# Built in pieces so this file does not match itself. /Users/example and /home/example are the fake home paths allowed.
U = "Us" + "ers"
HOME = re.compile(r"(?:(?:\b[A-Za-z]:)?[\\/]" + U + r"[\\/](?!example\b)[^\\/\s'\"`]+"
                  r"|-" + U + r"-[A-Za-z]"
                  r"|/ho" + r"me/(?!example\b)[A-Za-z][\w.-]*)", re.I)
MAIL = re.compile(r"[\w.+-]+@(?:gmail|googlemail|hotmail|outlook|live|msn|yahoo|ymail|icloud|me|mac|aol"
                  r"|proton|protonmail|pm|gmx|yandex|mail|zoho|tutanota)\.[a-z]{2,}\b", re.I)
RUN = re.compile(r"[A-Za-z0-9]+(?:[-_.][A-Za-z0-9]+)*")
PART = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+")
HEX = re.compile(r"[0-9a-f]{7,}", re.I)
MIXED = re.compile(r"[0-9][a-f]+[0-9]|[a-f][0-9]+[a-f]", re.I)

def hex_id(seg):
    return HEX.fullmatch(seg) and (seg == seg.lower() or seg == seg.upper()) and MIXED.search(seg)

seen = {}

def private(term):
    if term not in seen:
        seen[term] = hashlib.sha256(term.encode()).hexdigest() in digests
    return seen[term]

def terms(text):
    for run in RUN.findall(text):
        words = []
        for seg in re.split(r"[-_.]", run):
            words += [seg.lower()] if hex_id(seg) else [w.lower() for w in PART.findall(seg)]
        for seg in re.split(r"[-_.]", run.lower()):  # the segment as written too, before the camelCase split
            if private(seg):
                yield seg
        for i in range(len(words)):
            for j in range(i + 1, min(i + MAX_WORDS, len(words)) + 1):
                if private("-".join(words[i:j])):
                    yield "-".join(words[i:j])

def hits(text):
    return [("private-term", t) for t in sorted(set(terms(text)))] + \
           [("home-path", m) for m in HOME.findall(text)] + [("webmail", m) for m in MAIL.findall(text)]

def decode(data):
    if data[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return data.decode("utf-16", "replace")
    if b"\0" in data[:8192]:
        return None  # binary
    return data.decode("utf-8", "replace")

ls = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True)
if ls.returncode:
    print(f"public-tree: {root} is not a git work tree ({ls.stderr.decode().strip()})", file=sys.stderr)
    sys.exit(2)
found = 0
for name in filter(None, ls.stdout.split(b"\0")):
    path = name.decode("utf-8", "replace")
    report = [("path", k, m) for k, m in hits(path)]
    try:
        text = decode(open(f"{root}/{path}", "rb").read())
    except (FileNotFoundError, IsADirectoryError):
        text = None
    for n, line in enumerate((text or "").splitlines(), 1):
        report += [(n, k, m) for k, m in hits(line)]
    for where, kind, match in report:
        print(f"{path}:{where}: {kind} {match}")
        found += 1
sys.exit(1 if found else 0)
