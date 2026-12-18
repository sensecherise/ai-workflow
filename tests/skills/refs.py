#!/usr/bin/env python3
"""Finds every path an ai-workflow skill names outside its own folder, and fails on any not allowed.

`npx skills add` copies only each skill's own folder, into <skills dir>/<name>, so a skill may name:
- a file in its own folder, or
- a file in a sibling ai-workflow skill (`<skill dir>/../<skill>/...`), which resolves the same way in the plugin
  (plugins/ai-workflow/skills/) and in a skills-only install (<skills dir>/), since every folder is named after its
  skill (checked here) and the README installs them all.
Anything else outside the skill (rules/, templates/, scripts/, hooks/, a manifest) exists only in the plugin, so it
needs an ALLOWED entry naming the file, the literal it holds, and why that skill still works without it.

References found:
- `../` paths, from the skill folder (`<skill dir>/`, SKILL.md and other .md files) or from the file's own folder
  (scripts: `$SELF_DIR`, `$HERE`, `HERE`);
- `${CLAUDE_PLUGIN_ROOT}/...`, `$CLAUDE_PLUGIN_ROOT/...`, `$PLUGIN_ROOT/...` (braced or not) and `<installPath>/...`,
  all the plugin root;
- `os.path.join(BASE, "...", ...)` in Python with only string-literal parts, BASE one of HERE, PLUGIN_ROOT or
  `os.path.dirname(...)` of `__file__` (bare, abspath or realpath, nested dirnames counted as folders up).
  A join with a variable part, `pathlib`, or a path built some other way is not found.
Each found path must also exist (a `<placeholder>` part matches any name), except an ALLOWED one in a template, which
is a path in the user's project, or any ALLOWED one under --installed.

Usage: refs.py <skills dir> [--installed]
  <skills dir>: plugins/ai-workflow/skills, or the folder a skills-only install wrote.
  --installed: the tree is a skills-only install: an ALLOWED plugin-only path need not exist there.
Exit 1 and one line per problem, else exit 0 and a summary.
"""
from __future__ import annotations

import glob
import os
import re
import sys

# (file relative to the skills dir, literal in that file) -> why it may point outside the skill folder.
ALLOWED = {
    ("setup-machine/codex_setup.py", '"..", "..", ".codex-plugin", "plugin.json"'):
        "Codex setup runs only from a Codex plugin install; without ai-workflow's manifest it stops and says so",
    ("setup-machine/codex_setup.py", '"..", "..", "rules", "core.md"'):
        "read only after the Codex manifest check above passed, so only in a plugin install",
    ("setup-machine/cursor_setup.py", '"..", ".."'):
        "PLUGIN_ROOT, for the Cursor manifest: plugin_version() refuses unless it is ai-workflow's",
    ("setup-machine/antigravity_setup.py", '"..", ".."'):
        "PLUGIN_ROOT, for the Antigravity manifest: plugin_version() refuses unless it is ai-workflow's",
    ("setup-machine/antigravity_setup.py", 'PLUGIN_ROOT, "rules", "core.md"'):
        "read only after plugin_version() found ai-workflow's Antigravity manifest, so only in a plugin install",
    ("setup-machine/pi_setup.py", '"..", ".."'):
        "PLUGIN_ROOT, two folders up: the Pi manifest's version and core rules are read only after plugin_version() found it",
    ("setup-machine/pi_setup.py", 'PLUGIN_ROOT, "..", ".."'):
        "PACKAGE_ROOT, for the Pi manifest at the repo root: plugin_version() refuses unless it is ai-workflow's",
    ("orchestrate/harness/antigravity.md", "<installPath>/NAME/SKILL.md"):
        "a dependency's skill in a user skills folder (pstack, Matt, diagram-design), not an ai-workflow file",
    ("user-manual-screenshots/assets/run.template.sh", "$HERE/../../shared"):
        "a template copied into the user's project; the path is in that project",
    ("user-manual-screenshots/assets/run.template.sh", "$HERE/../screenshots"):
        "a template copied into the user's project; the path is in that project",
    ("user-manual-screenshots/assets/manual-shots.template.spec.ts", "../fixtures"):
        "a template copied into the user's project; the path is in that project",
}

TEXT = (".md", ".py", ".sh", ".ts", ".json", ".txt")
SEG = r"[A-Za-z0-9_.<>*-]+"
# A `../` path with an optional base in front. The first part after the last ../ must start like a name.
DOTDOT = re.compile(r"(?P<base><skill dir>/|\$\{?SELF_DIR\}?/|\$\{?HERE\}?/)?(?P<ups>(?:\.\./)+)(?P<rest>[A-Za-z0-9_<$][A-Za-z0-9_.<>*-]*(?:/" + SEG + r")*)")
PLUGIN_ROOT_REF = re.compile(r"(?:\$\{?(?:CLAUDE_)?PLUGIN_ROOT\}?|<installPath>)/(?P<rest>" + SEG + r"(?:/" + SEG + r")*)")
# BASE: HERE, PLUGIN_ROOT, or one or more os.path.dirname( around __file__, optionally inside abspath( or realpath(.
# Each dirname( past the first is one folder up.
JOIN = re.compile(r"os\.path\.join\(\s*(?P<base>HERE|PLUGIN_ROOT|(?P<dirs>(?:os\.path\.dirname\(\s*)+)"
                  r"(?:os\.path\.(?:abspath|realpath)\(\s*)?__file__\s*\)(?:\s*\))*)\s*,(?P<args>[^)]*)\)")
NAME = re.compile(r"^name:[ \t]*(.+?)[ \t]*$", re.M)


def sanitize(name: str) -> str:
    """The folder name `npx skills` gives a skill (skills CLI 1.10.0 sanitizeName)."""
    s = re.sub(r"[^a-z0-9._]+", "-", name.lower())
    return re.sub(r"^[.\-]+|[.\-]+$", "", s)[:255] or "unnamed-skill"


def exists(path: str) -> bool:
    pattern = re.sub(r"<[^>]*>", "*", path)
    return bool(glob.glob(pattern)) if pattern != path else os.path.exists(path)


def main(argv: list[str]) -> int:
    if not argv or argv[0].startswith("-"):
        print(__doc__)
        return 2
    skills = os.path.realpath(argv[0])
    installed = "--installed" in argv[1:]
    plugin_root = os.path.dirname(skills)
    names = sorted(d for d in os.listdir(skills) if os.path.isfile(os.path.join(skills, d, "SKILL.md")))
    problems: list[str] = []
    refs = 0
    used: set[tuple[str, str]] = set()

    for skill in names:
        head = open(os.path.join(skills, skill, "SKILL.md"), encoding="utf-8").read().split("\n---", 1)[0]
        m = NAME.search(head)
        if not m:
            problems.append(f"{skill}/SKILL.md: no name: in its frontmatter")
        elif sanitize(m.group(1)) != skill:
            problems.append(f"{skill}/SKILL.md: name {m.group(1)!r} installs as {sanitize(m.group(1))!r}, not {skill!r},"
                            " so sibling paths would break in a skills-only install")

    def judge(rel_file: str, literal: str, target: str, skill: str) -> None:
        nonlocal refs
        refs += 1
        if (rel_file, literal) in ALLOWED:
            used.add((rel_file, literal))
            # Plugin-only paths must still exist in the plugin; a template's paths are in the user's project.
            if not installed and "template" not in rel_file and "<installPath>/NAME" not in literal \
                    and not exists(os.path.normpath(target)):
                problems.append(f"{rel_file}: {literal!r} (allowed) names {os.path.relpath(target, plugin_root)}, which does not exist")
            return
        target = os.path.normpath(target)
        own = os.path.join(skills, skill)
        inside_skills = target == skills or target.startswith(skills + os.sep)
        if target.startswith(own + os.sep) or target == own:
            where = "own"
        elif target == skills:
            where = "skills folder"  # <installPath>/skills: the harness file names its skills-only form
        elif inside_skills and target[len(skills) + 1:].split(os.sep)[0] in names:
            where = "sibling"
        elif inside_skills:
            problems.append(f"{rel_file}: {literal!r} names {os.path.relpath(target, skills)}, which is no ai-workflow skill")
            return
        else:
            problems.append(f"{rel_file}: {literal!r} reaches outside the skill folders "
                            f"({os.path.relpath(target, plugin_root)}), which a skills-only install does not copy")
            return
        if not exists(target):
            problems.append(f"{rel_file}: {literal!r} ({where}) names {os.path.relpath(target, skills)}, which does not exist")

    for skill in names:
        for dirpath, dirnames, filenames in os.walk(os.path.join(skills, skill)):
            dirnames[:] = [d for d in dirnames if d not in (".git", "__pycache__", "node_modules")]
            for fn in filenames:
                if not fn.endswith(TEXT):
                    continue
                path = os.path.join(dirpath, fn)
                rel_file = os.path.relpath(path, skills)
                here = dirpath
                own = os.path.join(skills, skill)
                try:
                    text = open(path, encoding="utf-8").read()
                except UnicodeDecodeError:
                    continue
                for m in DOTDOT.finditer(text):
                    base = m.group("base") or ""
                    if base.startswith("<skill dir>") or (not base and fn.endswith(".md")):
                        start = own
                    else:
                        start = here
                    literal = m.group(0)
                    judge(rel_file, literal, os.path.join(start, m.group("ups"), m.group("rest")), skill)
                for m in PLUGIN_ROOT_REF.finditer(text):
                    judge(rel_file, m.group(0), os.path.join(plugin_root, m.group("rest")), skill)
                if fn.endswith(".py"):
                    for m in JOIN.finditer(text):
                        parts = [p.strip() for p in m.group("args").split(",") if p.strip()]
                        if not all(re.fullmatch(r'"[^"]*"', p) for p in parts):
                            continue  # a join with a variable part is not a fixed path
                        strs = [p[1:-1] for p in parts]
                        base = plugin_root if m.group("base") == "PLUGIN_ROOT" else here
                        if m.group("dirs"):
                            strs = [".."] * (m.group("dirs").count("dirname") - 1) + strs
                        if m.group("base") != "PLUGIN_ROOT" and ".." not in strs:
                            continue  # inside the file's own folder
                        literal = (f'{m.group("base")}, ' if m.group("base") == "PLUGIN_ROOT" else "") + ", ".join(parts)
                        judge(rel_file, literal, os.path.join(base, *strs), skill)

    if not installed:
        for key in sorted(set(ALLOWED) - used):
            problems.append(f"ALLOWED entry no longer found, remove it: {key[0]}: {key[1]!r}")
    for p in problems:
        print(f"refs: {p}")
    if problems:
        return 1
    print(f"refs: {len(names)} skills, {refs} references outside a file's own folder, all inside the skills or allowed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
