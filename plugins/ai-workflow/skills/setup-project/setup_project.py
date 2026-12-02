#!/usr/bin/env python3
"""Prepare one repo (single repo, monorepo or multi-repo workspace) for the ai-workflow layout.

`detect` reports what is there. `plan --answers FILE` shows every change and a digest.
`apply --answers FILE --plan DIGEST` recomputes the plan and writes only if the digest still matches,
backing up each file it replaces under the git common dir.
"""
from __future__ import annotations

import argparse
import dataclasses
import datetime
import difflib
import enum
import fnmatch
import functools
import glob
import hashlib
import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
from typing import Callable
from urllib.parse import quote, urlparse

TEMPLATES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "templates")
GIT_TIMEOUT = 30
ACTIONABLE = {"create", "replace"}
ISSUE_TRACKER = "docs/agents/issue-tracker.md"
AGENT_SKILLS_HEADING = "## Agent skills"
ANSWERS_LINE = re.compile(r"^<!-- ai-workflow:answers (.*) -->$")
PLACEHOLDER = re.compile(r"\{\{(\w+)\}\}")
BRANCH = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._/-]{0,99}$")
CONTROL = re.compile("[\x00-\x1f\x7f\x85  ]")
FORBIDDEN = ("<!--", "-->", "`")
MAX_TEXT = 200
MAX_VERIFY_ITEM = 300
INITIAL_COMMIT = "Set up workspace repo (ai-workflow setup-project)"
# A redirected GIT_DIR or work tree would make `git -C root` act on some other repo.
GIT_ENV_DROP = {"GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY"}


class SetupError(Exception):
    exit_code = 1


class Refused(SetupError):
    exit_code = 2


class Layout(str, enum.Enum):
    SINGLE = "single"
    MONOREPO = "monorepo"
    WORKSPACE = "workspace"


@dataclasses.dataclass(frozen=True)
class Context:
    name: str
    path: str
    scope: str


@dataclasses.dataclass(frozen=True)
class SharedStack:
    """Facts about the one running stack every worktree shares (the shared-stack skill reads them)."""
    start: str
    stop: str
    gate: str
    images: str | None
    exclusive: str | None
    limits: str | None

    def as_dict(self) -> dict:
        return dataclasses.asdict(self)


@dataclasses.dataclass(frozen=True)
class Answers:
    layout: Layout
    stack: str
    verify: tuple
    base_branch: str
    create_develop: bool
    ui_widths: tuple
    verify_skill: str | None
    contexts: tuple
    git_init: bool
    # None: never asked (a block from before 0.7.0). False: asked, no shared stack. A SharedStack: its facts.
    shared_stack: "SharedStack | bool | None" = None

    def as_dict(self) -> dict:
        d = {
            "layout": self.layout.value,
            "stack": self.stack,
            "verify": list(self.verify),
            "base_branch": self.base_branch,
            "create_develop": self.create_develop,
            "ui_widths": list(self.ui_widths),
            "verify_skill": self.verify_skill,
            "contexts": [dataclasses.asdict(c) for c in self.contexts],
            "git_init": self.git_init,
        }
        # Left out when never asked, so a block written before 0.7.0 re-renders byte for byte.
        if self.shared_stack is False:
            d["shared_stack"] = None
        elif self.shared_stack is not None:
            d["shared_stack"] = self.shared_stack.as_dict()
        return d


@dataclasses.dataclass(frozen=True)
class Change:
    target: str
    kind: str
    status: str
    reason: str
    before: str | None = None
    after: str | None = None
    mode: int | None = None


@dataclasses.dataclass(frozen=True)
class FileState:
    rel: str
    content: str | None
    mode: int | None
    problem: str | None


@dataclasses.dataclass(frozen=True)
class Markers:
    begin: str
    end: str
    markdown: bool = False


@dataclasses.dataclass(frozen=True)
class GitState:
    is_repo: bool
    toplevel: str | None
    has_commits: bool
    default_branch: str
    current_branch: str | None
    develop_local: bool
    develop_remote: bool
    remote_host: str | None

    def as_dict(self) -> dict:
        d = dataclasses.asdict(self)
        del d["toplevel"]
        return d


def no_prefix(root: str) -> str:
    return ""


def no_notes(text: str, answers: Answers) -> list:
    return []


@dataclasses.dataclass(frozen=True)
class Target:
    path: str
    kind: str
    render: Callable[[Answers], str]
    markers: Markers | None = None
    on_top: bool = False
    create_prefix: Callable[[str], str] = no_prefix
    notes: Callable[[str, Answers], list] = no_notes
    # For a block file: adds text outside the block after the merge, such as the Agent skills section.
    tail: Callable[[str], str] = lambda text: text



def _text(value, field: str, limit: int = MAX_TEXT) -> str:
    if not isinstance(value, str):
        raise Refused(f"answers: {field} must be a string")
    if not value or len(value) > limit:
        raise Refused(f"answers: {field} must be 1..{limit} characters")
    if CONTROL.search(value):
        raise Refused(f"answers: {field} must be one line with no control characters")
    for bad in FORBIDDEN:
        if bad in value:
            raise Refused(f"answers: {field} must not contain {bad!r}")
    return value


def _bool(value, field: str) -> bool:
    if not isinstance(value, bool):
        raise Refused(f"answers: {field} must be true or false")
    return value


def _list(value, field: str, lo: int, hi: int) -> list:
    if not isinstance(value, list) or not lo <= len(value) <= hi:
        raise Refused(f"answers: {field} must be a list of {lo}..{hi} items")
    return value


def path_problem(p: str) -> str | None:
    """The one rule for context paths, shared by detect and plan, so plan accepts whatever detect returns."""
    if not p or len(p) > MAX_TEXT or CONTROL.search(p) or any(bad in p for bad in FORBIDDEN):
        return f"must be 1..{MAX_TEXT} characters on one line, without control characters, '<!--', '-->' or '`'"
    if "\\" in p:
        return "must not contain a backslash"
    if p.startswith("/") or p == "." or posixpath.normpath(p) != p or ".." in p.split("/"):
        return "must be a normalized relative path inside the repo"
    return None


def _path(value, field: str, root: str) -> str:
    p = _text(value, field)
    problem = path_problem(p)
    if problem:
        raise Refused(f"answers: {field} {problem}")
    full = os.path.realpath(os.path.join(root, *p.split("/")))
    if not full.startswith(root + os.sep):
        raise Refused(f"answers: {field} resolves outside the repo")
    return p


def _branch(value) -> str:
    b = _text(value, "base_branch")
    if not BRANCH.match(b) or ".." in b or "//" in b or b.endswith("/") or b.endswith(".lock"):
        raise Refused("answers: base_branch is not a valid branch name")
    return b


ANSWER_KEYS = {"layout", "stack", "verify", "base_branch", "create_develop", "ui_widths", "verify_skill", "contexts", "git_init"}
OPTIONAL_KEYS = {"shared_stack"}
CONTEXT_KEYS = {"name", "path", "scope"}
STACK_COMMANDS = ("start", "stop", "gate")
STACK_NOTES = ("images", "exclusive", "limits")


def parse_shared_stack(raw):
    """Absent: never asked. null: asked, no shared stack. An object: the stack facts."""
    if raw is None:
        return False
    if not isinstance(raw, dict) or set(raw) != set(STACK_COMMANDS + STACK_NOTES):
        raise Refused(f"answers: shared_stack must be null or an object with exactly the keys {', '.join(STACK_COMMANDS + STACK_NOTES)}")
    facts = {k: _text(raw[k], f"shared_stack.{k}", MAX_VERIFY_ITEM) for k in STACK_COMMANDS}
    for k in STACK_NOTES:
        facts[k] = None if raw[k] is None else _text(raw[k], f"shared_stack.{k}", MAX_VERIFY_ITEM)
    return SharedStack(**facts)


def parse_answers(raw, root: str) -> Answers:
    if not isinstance(raw, dict):
        raise Refused("answers: top level must be a JSON object")
    unknown, missing = set(raw) - ANSWER_KEYS - OPTIONAL_KEYS, ANSWER_KEYS - set(raw)
    if unknown:
        raise Refused(f"answers: unknown keys {sorted(unknown)}")
    if missing:
        raise Refused(f"answers: missing keys {sorted(missing)}")
    try:
        layout = Layout(raw["layout"])
    except ValueError:
        raise Refused("answers: layout must be single, monorepo or workspace")
    verify = [_text(v, f"verify[{i}]", MAX_VERIFY_ITEM) for i, v in enumerate(_list(raw["verify"], "verify", 1, 10))]
    widths = _list(raw["ui_widths"], "ui_widths", 1, 6)
    for w in widths:
        if not isinstance(w, int) or isinstance(w, bool) or not 240 <= w <= 7680:
            raise Refused("answers: every ui_widths item must be an integer from 240 to 7680")
    vs = raw["verify_skill"]
    contexts = []
    for i, c in enumerate(_list(raw["contexts"], "contexts", 0, 200)):
        if not isinstance(c, dict) or set(c) != CONTEXT_KEYS:
            raise Refused(f"answers: contexts[{i}] must have exactly the keys name, path, scope")
        name = _text(c["name"], f"contexts[{i}].name")
        contexts.append(Context(name, _path(c["path"], f"contexts[{i}].path", root), _text(c["scope"], f"contexts[{i}].scope")))
    if layout is Layout.SINGLE and contexts:
        raise Refused("answers: contexts must be empty for a single repo")
    if layout is Layout.WORKSPACE and not contexts:
        raise Refused("answers: contexts must not be empty for a workspace")
    if len({c.path for c in contexts}) != len(contexts):
        raise Refused("answers: contexts paths must be unique")
    return Answers(
        layout=layout,
        stack=_text(raw["stack"], "stack"),
        verify=tuple(verify),
        base_branch=_branch(raw["base_branch"]),
        create_develop=_bool(raw["create_develop"], "create_develop"),
        ui_widths=tuple(widths),
        verify_skill=None if vs is None else _path(vs, "verify_skill", root),
        contexts=tuple(contexts),
        git_init=_bool(raw["git_init"], "git_init"),
        shared_stack=parse_shared_stack(raw["shared_stack"]) if "shared_stack" in raw else None,
    )


def load_answers(path: str, root: str) -> Answers:
    try:
        with open(path, "rb") as f:
            raw = json.loads(f.read().decode("utf-8"))
    except OSError as e:
        raise Refused(f"cannot read --answers {path}: {e.strerror}")
    except (UnicodeDecodeError, ValueError):
        raise Refused(f"--answers {path} is not UTF-8 JSON")
    return parse_answers(raw, root)



@functools.lru_cache(maxsize=None)
def template(name: str) -> str:
    try:
        with open(os.path.join(TEMPLATES, name), "rb") as f:
            return f.read().decode("utf-8")
    except (OSError, UnicodeDecodeError):
        raise SetupError(f"cannot read template {name}; is the plugin install complete?")


def fill(name: str, values: dict) -> str:
    tpl = template(name)
    unknown = set(PLACEHOLDER.findall(tpl)) - set(values)
    if unknown:
        raise SetupError(f"template {name} has unknown placeholders {sorted(unknown)}")
    # A placeholder alone on its line with an empty value takes its line with it.
    tpl = re.sub(r"^\{\{(\w+)\}\}\n", lambda m: "" if values[m.group(1)] == "" else m.group(0), tpl, flags=re.M)
    return PLACEHOLDER.sub(lambda m: values[m.group(1)], tpl)


LAYOUT_TEXT = {
    Layout.SINGLE: "single repo",
    Layout.MONOREPO: "monorepo (one git, many packages). Ticket file names start with the package: `tickets/NN-<package>-<slug>.md`.",
    Layout.WORKSPACE: (
        "multi-repo workspace. This folder is its own small git repo that tracks only `CLAUDE.md`, `AGENTS.md`, `.claude/`,"
        " `GLOSSARY-MAP.md`, `README.md`, `contracts/` and `docs/`; each sub-repo keeps its own git and its own CLAUDE.md."
    ),
}
CONTEXTS_TEXT = {
    Layout.MONOREPO: ("- **Packages:**", "  - `{path}/`: {scope}"),
    Layout.WORKSPACE: ("- **Repos:**", "  - `{path}/`: {scope}. Run `/ai-workflow:setup-project` inside it too."),
}


def answers_json(answers: Answers) -> str:
    return json.dumps(answers.as_dict(), sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def render_shared_stack(s) -> str:
    """Empty when there is no shared stack, so the template drops the line. The skill and the orchestrator
    look for the `- **Shared stack:**` line to decide whether the project has one."""
    if not isinstance(s, SharedStack):
        return ""
    rows = [
        "- **Shared stack:** one running copy for every worktree. Load `ai-workflow:shared-stack` before you use it.",
        f"  - Start: `{s.start}`",
        f"  - Stop: `{s.stop}`",
        f"  - Gate (real-stack run, under the stack lock): `{s.gate}`",
    ]
    for label, value in (("Image naming", s.images), ("Exclusive specs", s.exclusive), ("Machine limits", s.limits)):
        if value:
            rows.append(f"  - {label}: {value}")
    return "\n".join(rows)


def render_claude_block(a: Answers) -> str:
    contexts = ""
    if a.layout in CONTEXTS_TEXT:
        head, row = CONTEXTS_TEXT[a.layout]
        contexts = "\n".join([head] + [row.format(path=c.path, scope=c.scope) for c in a.contexts])
    return fill(
        "claude-block.md",
        {
            "layout": LAYOUT_TEXT[a.layout],
            "stack": a.stack,
            "verify": "\n".join(f"  - `{v}`" for v in a.verify),
            "base_branch": a.base_branch,
            "ui_widths": ", ".join(str(w) for w in a.ui_widths),
            "verify_skill": f"`{a.verify_skill}`" if a.verify_skill else "none yet. Re-run `/ai-workflow:setup-project` to create one.",
            "contexts": contexts,
            "shared_stack": render_shared_stack(a.shared_stack),
            "answers_json": answers_json(a),
        },
    )


def glossary_target(path: str) -> str:
    return f"./{quote(path, safe='/._-~')}/GLOSSARY.md"


def render_glossary_map(a: Answers) -> str:
    def line(c: Context) -> str:
        name = re.sub(r"([\\\[\]])", r"\\\1", c.name)
        return f"- [{name}]({glossary_target(c.path)}): {c.scope}\n"
    return template("GLOSSARY-MAP.md") + "".join(line(c) for c in a.contexts)


MAP_ENTRY = re.compile(r"^\s*-\s*\[(?:\\.|[^\]\\])*\]\(([^)\s]+)\)")


def glossary_notes(text: str, a: Answers) -> list:
    linked = {m.group(1) for m in map(MAP_ENTRY.match, text.splitlines()) if m}
    linked |= {t[2:] for t in linked if t.startswith("./")}
    return [
        f"GLOSSARY-MAP.md has no line for {c.path}; add one"
        for c in a.contexts
        if not {glossary_target(c.path), glossary_target(c.path)[2:], f"./{c.path}/GLOSSARY.md"} & linked
    ]


def agents_prefix(root: str) -> str:
    return "@AGENTS.md\n\n" if os.path.isfile(os.path.join(root, "AGENTS.md")) else ""


def static(name: str) -> Callable[[Answers], str]:
    return lambda a: template(name)


def tracker_notes(text: str, a: Answers) -> list:
    if "docs/work/" in text:
        return []
    return [f"{ISSUE_TRACKER} does not point work at docs/work/; ai-workflow's stages keep tickets there."
            " Replace it with the setup-project skill's templates/issue-tracker-docs-work.md by hand if you want them to"]


CLAUDE_MARKERS = Markers("<!-- ai-workflow:project begin -->", "<!-- ai-workflow:project end -->", markdown=True)
GITIGNORE_MARKERS = Markers("# ai-workflow:workspace begin", "# ai-workflow:workspace end")


def agent_skills_tail(text: str) -> str:
    """Appends the Agent skills section after everything else, outside the ai-workflow block, once."""
    if heading_outside_block(text, CLAUDE_MARKERS, AGENT_SKILLS_HEADING):
        return text
    return text.rstrip("\n") + "\n\n" + template("agent-skills-section.md").rstrip("\n") + "\n"


COMMON = [
    Target("CLAUDE.md", "block", render_claude_block, CLAUDE_MARKERS, create_prefix=agents_prefix, tail=agent_skills_tail),
    Target("docs/work/INDEX.md", "seed", static("INDEX.md")),
    Target(ISSUE_TRACKER, "seed", static("issue-tracker-docs-work.md"), notes=tracker_notes),
]
MULTI = [Target("GLOSSARY-MAP.md", "seed", render_glossary_map, notes=glossary_notes)]
WORKSPACE_ONLY = [
    # The whitelist `/*` must precede the user's own lines, so this block goes on top.
    Target(".gitignore", "block", static("workspace.gitignore"), GITIGNORE_MARKERS, on_top=True),
    Target("contracts/README.md", "seed", static("contracts-README.md")),
]
REGISTRY = {
    Layout.SINGLE: COMMON,
    Layout.MONOREPO: COMMON + MULTI,
    Layout.WORKSPACE: COMMON + MULTI + WORKSPACE_ONLY,
}



def unfenced(lines: list):
    """Indexes of lines outside fenced code blocks, and the index of a fence left open at the end (or None)."""
    out, fence, opened = [], None, None
    for i, line in enumerate(lines):
        m = re.match(r"^ {0,3}(`{3,}|~{3,})", line)
        if m and m.group(1)[0] == "`" and "`" in line.strip()[len(m.group(1)):]:
            m = None  # CommonMark: a backtick fence's info string has no backtick, so this is inline code
        if fence is None and m:
            fence, opened = m.group(1), i
        elif fence is not None and m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not line.strip()[len(m.group(1)):]:
            fence = None
        elif fence is None:
            out.append(i)
    return out, (opened if fence is not None else None)


def find_block(text: str, markers: Markers):
    """Returns (state, lines, begin_index, end_index); state is absent, present, malformed or unclosed.

    An unclosed fence is refused: an appended block would land inside it and be appended again on every run."""
    lines = text.splitlines(keepends=True)
    if markers.markdown:
        live, open_fence = unfenced(lines)
        if open_fence is not None:
            return "unclosed", lines, open_fence, None
    else:
        live = range(len(lines))
    begins = [i for i in live if lines[i].rstrip("\r\n") == markers.begin]
    ends = [i for i in live if lines[i].rstrip("\r\n") == markers.end]
    if not begins and not ends:
        return "absent", lines, None, None
    if len(begins) == 1 and len(ends) == 1 and begins[0] < ends[0]:
        return "present", lines, begins[0], ends[0]
    return "malformed", lines, None, None


def merge_block(text: str, block: str, markers: Markers, on_top: bool) -> str | None:
    state, lines, b, e = find_block(text, markers)
    if state in ("malformed", "unclosed"):
        return None
    if state == "present":
        if not lines[e].endswith("\n"):
            block = block.rstrip("\n")
        return "".join(lines[:b]) + block + "".join(lines[e + 1 :])
    if not text:
        return block
    if on_top:
        return block + ("" if text.startswith(("\n", "\r\n")) else "\n") + text
    gap = "" if text.endswith(("\n\n", "\n\r\n")) else ("\n" if text.endswith("\n") else "\n\n")
    return text + gap + block


def block_body(text: str, markers: Markers) -> list | None:
    state, lines, b, e = find_block(text, markers)
    return [line.rstrip("\r\n") for line in lines[b + 1 : e]] if state == "present" else None


def previous_answers(text: str) -> dict | None:
    for line in block_body(text, CLAUDE_MARKERS) or []:
        m = ANSWERS_LINE.match(line)
        if m:
            try:
                data = json.loads(m.group(1))
            except ValueError:
                return None
            return data if isinstance(data, dict) else None
    return None


def heading_outside_block(text: str, markers: Markers, heading: str) -> bool:
    state, lines, b, e = find_block(text, markers)
    outside = lines if state != "present" else lines[:b] + lines[e + 1 :]
    return any(line.rstrip() == heading for line in outside)



def inside(root: str, path: str) -> bool:
    return path == root or path.startswith(root + os.sep)


def read_target(root: str, rel: str) -> FileState:
    parts = rel.split("/")
    cur = root
    for i, part in enumerate(parts):
        cur = os.path.join(cur, part)
        if os.path.islink(cur):
            return FileState(rel, None, None, f"{rel} is a symlink; edit it by hand")
        if not os.path.lexists(cur):
            break
        if i < len(parts) - 1 and not os.path.isdir(cur):
            return FileState(rel, None, None, f"{'/'.join(parts[: i + 1])} is not a directory")
    path = os.path.join(root, *parts)
    if not inside(root, os.path.realpath(os.path.dirname(path))):
        return FileState(rel, None, None, f"{rel} resolves outside the repo")
    if not os.path.lexists(path):
        return FileState(rel, None, None, None)
    if not os.path.isfile(path):
        return FileState(rel, None, None, f"{rel} exists but is not a regular file")
    with open(path, "rb") as f:
        raw = f.read()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return FileState(rel, None, None, f"{rel} is not UTF-8 text")
    return FileState(rel, text, os.stat(path).st_mode & 0o777, None)


def ensure_dir(root: str, rel_dir: str) -> str:
    cur = root
    for part in [p for p in rel_dir.split("/") if p]:
        cur = os.path.join(cur, part)
        if not os.path.lexists(cur):
            try:
                os.mkdir(cur, 0o755)
            except FileExistsError:
                pass
        if os.path.islink(cur) or not os.path.isdir(cur):
            raise SetupError(f"{os.path.relpath(cur, root)} is a symlink or not a directory; refusing to write through it")
    return cur


def write_atomic(root: str, rel: str, text: str, mode: int) -> str:
    d = ensure_dir(root, posixpath.dirname(rel))
    path = os.path.join(d, posixpath.basename(rel))
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".ai-workflow-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode("utf-8"))
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        if os.path.islink(path):
            raise SetupError(f"{rel} became a symlink; not written")
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    return path



def git(root: str, *args: str) -> subprocess.CompletedProcess:
    env = {k: v for k, v in os.environ.items() if k not in GIT_ENV_DROP}
    env["GIT_TERMINAL_PROMPT"] = "0"
    try:
        return subprocess.run(["git", "-C", root, *args], capture_output=True, text=True, errors="replace", timeout=GIT_TIMEOUT, env=env)
    except FileNotFoundError:
        raise SetupError("git is not on PATH")
    except subprocess.TimeoutExpired:
        raise SetupError(f"`git {' '.join(args)}` timed out after {GIT_TIMEOUT}s")


def git_ok(root: str, *args: str) -> str | None:
    res = git(root, *args)
    return res.stdout.strip() if res.returncode == 0 else None


def remote_host(url: str | None) -> str | None:
    """Host only: a remote URL can carry a user and token, which must never be printed."""
    if not url:
        return None
    if "://" in url:
        try:
            return urlparse(url).hostname
        except ValueError:
            return None
    m = re.match(r"^(?:[^@/]+@)?([^:/]+):", url)
    return m.group(1) if m else None


def git_state(root: str) -> GitState:
    top = git_ok(root, "rev-parse", "--show-toplevel")
    toplevel = os.path.realpath(top) if top else None
    if toplevel != root:
        return GitState(False, toplevel, False, "main", None, False, False, None)
    current = git_ok(root, "symbolic-ref", "--short", "-q", "HEAD") or None
    origin_head = git_ok(root, "symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD")
    default = origin_head[len("origin/") :] if origin_head and origin_head.startswith("origin/") else (current or "main")
    return GitState(
        is_repo=True,
        toplevel=toplevel,
        has_commits=git_ok(root, "rev-parse", "--verify", "-q", "HEAD^{commit}") is not None,
        default_branch=default,
        current_branch=current,
        develop_local=git_ok(root, "show-ref", "--verify", "-q", "refs/heads/develop") is not None,
        develop_remote=git_ok(root, "show-ref", "--verify", "-q", "refs/remotes/origin/develop") is not None,
        remote_host=remote_host(git_ok(root, "remote", "get-url", "origin")),
    )


def git_refusal(layout: Layout, g: GitState) -> str | None:
    if g.is_repo:
        return None
    if g.toplevel:
        return f"root is inside the git repo at {g.toplevel}, not its top; run from the top"
    if layout is Layout.WORKSPACE:
        return None
    return "not a git repository"


def git_init_change(layout: Layout, g: GitState, answers: Answers) -> Change | None:
    problem = git_refusal(layout, g)
    if problem:
        return Change(".git", "git-init", "refuse", problem)
    if g.is_repo:
        return None
    if not answers.git_init:
        return Change(".git", "git-init", "refuse", "a workspace repo needs git init; answer git_init yes")
    return Change(".git", "git-init", "create", "workspace folder is not a git repo yet", after="git init")


def branch_change(root: str, g: GitState, answers: Answers, init_planned: bool) -> Change | None:
    if answers.base_branch != "develop" or not answers.create_develop:
        return None
    if g.develop_local:
        return Change("develop", "branch", "unchanged", "local develop exists")
    if g.develop_remote:
        return Change("develop", "branch", "create", "track origin/develop", after="origin/develop")
    if init_planned or not g.has_commits:
        return Change("develop", "branch", "skip", "no commits yet; create develop after the first commit")
    for start in (g.default_branch, f"origin/{g.default_branch}"):
        if git_ok(root, "rev-parse", "--verify", "-q", f"{start}^{{commit}}") is not None:
            return Change("develop", "branch", "create", f"branch from {start}", after=start)
    return Change("develop", "branch", "skip", f"default branch {g.default_branch} has no local or origin ref")



def child_dirs(root: str, rel: str) -> list:
    base = os.path.join(root, *[p for p in rel.split("/") if p])
    if os.path.islink(base) or not os.path.isdir(base):
        return []
    out = []
    for entry in os.scandir(base):
        if not entry.name.startswith(".") and entry.is_dir(follow_symlinks=False):
            out.append(posixpath.join(rel, entry.name) if rel else entry.name)
    return out


def whitelist_names(gitignore: str) -> set:
    """Top-level names a `!` line keeps tracked under the workspace's `/*`."""
    out = set()
    for line in gitignore.splitlines():
        s = line.strip()
        if s.startswith("!"):
            name = s[1:].lstrip("/").rstrip("/")
            if name and "/" not in name and not any(ch in name for ch in "*?["):
                out.add(name)
    return out


def owned_names() -> set:
    """Names the managed whitelist keeps; a sub-repo may not take one, in any case."""
    return whitelist_names(template("workspace.gitignore"))


def kept_names(root: str) -> set:
    """Everything the root's whitelist keeps: the managed block plus `!/<name>` lines the user added."""
    return owned_names() | whitelist_names(read_small(root, ".gitignore") or "")


def submodule_paths(root: str) -> set:
    if not os.path.isfile(os.path.join(root, ".gitmodules")):
        return set()
    listed = git_ok(root, "config", "-f", ".gitmodules", "--get-regexp", r"^submodule\..*\.path$") or ""
    return {line.split(" ", 1)[1] for line in listed.splitlines() if " " in line}


def block_ignores() -> list:
    """Plain name patterns the managed block ignores (.env, *.pem, .DS_Store...): junk, never a repo's own file."""
    out = []
    for line in template("workspace.gitignore").splitlines():
        s = line.strip()
        if s and s[0] not in "#!" and "/" not in s:
            out.append(s)
    return out


def junk(name: str) -> bool:
    return any(fnmatch.fnmatchcase(name, pat) for pat in block_ignores())


def repo_tops(root: str) -> set:
    """Top-level names the root repo tracks or would add (untracked and not ignored); empty when root is not a repo."""
    if not os.path.lexists(os.path.join(root, ".git")):
        return set()
    tops = set()
    for args in (("ls-files", "-z"), ("ls-files", "-z", "-o", "--exclude-standard", "--directory", "--no-empty-directory")):
        res = git(root, *args)
        if res.returncode != 0:
            raise SetupError(f"`git {' '.join(args)}` failed, so the repo's own files are unknown: {res.stderr.strip()[:200]}")
        tops |= {p.split("/", 1)[0] for p in res.stdout.split("\0") if p}
    return {t for t in tops if not junk(t)}


def nested_repos(root: str) -> list:
    """Child dirs holding their own git repo. Submodules named in .gitmodules belong to the root repo."""
    subs = submodule_paths(root)
    return sorted(p for p in child_dirs(root, "") if p not in subs and os.path.lexists(os.path.join(root, p, ".git")))


def own_tracked(root: str, repos: list) -> list:
    """Files the root repo tracks or would add that its whitelist would hide: the sign of an ordinary repo."""
    return sorted(repo_tops(root) - kept_names(root) - set(repos))


def clashing(repos: list) -> list:
    owned = {n.lower() for n in owned_names()}
    return sorted(r for r in repos if r.split("/", 1)[0].lower() in owned)


def hidden_by_whitelist(root: str, repos: list) -> list:
    """Top-level items of a plain folder that the new workspace .gitignore will ignore."""
    if os.path.lexists(os.path.join(root, ".git")):
        return []
    keep = kept_names(root) | set(repos)
    return sorted(n for n in os.listdir(root) if not n.startswith(".") and n not in keep)


def read_small(root: str, rel: str) -> str | None:
    state = read_target(root, rel)
    return state.content if not state.problem else None


def quoted_items(text: str) -> list:
    return [a or b or c for a, b, c in re.findall(r"""'([^']*)'|"([^"]*)"|([^\s,'"\[\]]+)""", text)]


def pnpm_patterns(text: str | None) -> list:
    if text is None:
        return []
    out, in_packages = [], False
    for line in text.splitlines():
        s = line.split("#", 1)[0].rstrip()
        if not s.strip():
            continue
        if not line[0].isspace() and not s.startswith("-"):
            key, _, rest = s.partition(":")
            in_packages = key.strip() == "packages"
            if in_packages and rest.strip().startswith("["):
                out.extend(quoted_items(rest.strip()[1:].split("]", 1)[0]))
                in_packages = False
            continue
        if in_packages and s.strip().startswith("-"):
            out.append(s.strip()[1:].strip().strip("'\""))
    return out


def package_json_patterns(text: str | None) -> list | None:
    if text is None:
        return None
    try:
        ws = json.loads(text).get("workspaces")
    except (ValueError, AttributeError):
        return None
    if isinstance(ws, dict):
        ws = ws.get("packages")
    return [p for p in ws if isinstance(p, str)] if isinstance(ws, list) else None


def lerna_patterns(text: str | None, npm_workspaces: bool) -> list | None:
    """lerna's `packages`; with useWorkspaces, or npm workspaces and no `packages`, lerna defers to package.json."""
    if text is None:
        return None
    try:
        conf = json.loads(text)
    except ValueError:
        conf = {}
    conf = conf if isinstance(conf, dict) else {}
    if conf.get("useWorkspaces") or ("packages" not in conf and npm_workspaces):
        return None
    pk = conf.get("packages", ["packages/*"])
    return [p for p in pk if isinstance(p, str)] if isinstance(pk, list) else ["packages/*"]


def go_work_patterns(text: str | None) -> list | None:
    if text is None:
        return None
    body = re.sub(r"//[^\n]*", "", text)
    out = []
    for block in re.findall(r"^use\s*\((.*?)\)", body, re.M | re.S):
        out.extend(quoted_items(block))
    out.extend(m.strip().strip('"') for m in re.findall(r"^use\s+([^\s(][^\n]*)$", body, re.M))
    return out


def cargo_patterns(text: str | None) -> list | None:
    if text is None:
        return None
    m = re.search(r"^\[workspace\]\s*$(.*?)(?=^\[|\Z)", text, re.M | re.S)
    if not m:
        return None
    section, out = m.group(1), []
    for key, prefix in (("members", ""), ("exclude", "!")):
        km = re.search(rf"^{key}\s*=\s*\[(.*?)\]", section, re.M | re.S)
        if km:
            out.extend(prefix + p for p in quoted_items(re.sub(r"#[^\n]*", "", km.group(1))))
    return out


def clean_pattern(pat: str) -> str | None:
    pat = pat.strip()
    while pat.startswith("./"):
        pat = pat[2:]
    pat = pat.rstrip("/")
    if not pat or pat == "." or pat.startswith("/") or ".." in pat.split("/"):
        return None
    return pat


def glob_dirs(root: str, pat: str, manifest: str) -> set:
    out = set()
    for hit in glob.glob(os.path.join(glob.escape(root), *pat.split("/")), recursive=True):
        rel = os.path.relpath(hit, root).replace(os.sep, "/")
        parts = rel.split("/")
        if rel == "." or "node_modules" in parts or any(p.startswith(".") for p in parts):
            continue
        if os.path.islink(hit) or not os.path.isdir(hit) or not inside(root, os.path.realpath(hit)):
            continue
        if not os.path.isfile(os.path.join(hit, manifest)):
            continue
        out.add(rel)
    return out


def expand(root: str, patterns: list, manifest: str) -> set:
    """Package dirs matched by the patterns that hold the ecosystem's manifest, minus `!` excludes."""
    include, exclude = set(), set()
    for raw in patterns:
        neg = raw.strip().startswith("!")
        pat = clean_pattern(raw.strip()[1:] if neg else raw)
        if pat:
            (exclude if neg else include).update(glob_dirs(root, pat, manifest))
    return include - exclude


def monorepo_sources(root: str) -> dict:
    """Each monorepo signal found, mapped to (package patterns, the manifest a package dir must hold)."""
    pnpm = read_small(root, "pnpm-workspace.yaml")
    npm = package_json_patterns(read_small(root, "package.json"))
    sources = {
        "pnpm-workspace.yaml": (None if pnpm is None else pnpm_patterns(pnpm), "package.json"),
        "package.json workspaces": (npm, "package.json"),
        "lerna.json": (lerna_patterns(read_small(root, "lerna.json"), npm is not None), "package.json"),
        "go.work": (go_work_patterns(read_small(root, "go.work")), "go.mod"),
        "Cargo.toml [workspace]": (cargo_patterns(read_small(root, "Cargo.toml")), "Cargo.toml"),
    }
    return {k: v for k, v in sources.items() if v[0] is not None}


def matt_offers_multi_context(root: str) -> bool:
    """Mirrors the monorepo signals Matt's setup skill checks before it offers multi-context. setup-project's steps no
    longer run that skill (ADR 0010); detect keeps the key so older callers still get it."""
    if os.path.isfile(os.path.join(root, "pnpm-workspace.yaml")):
        return True
    try:
        if "workspaces" in json.loads(read_small(root, "package.json") or "{}"):
            return True
    except (ValueError, TypeError):
        pass
    return any(os.path.isdir(os.path.join(root, p, "src")) for p in child_dirs(root, "packages"))


@dataclasses.dataclass(frozen=True)
class Detected:
    layout: Layout
    contexts: list
    notes: list
    clashes: list


def detect_layout(root: str) -> Detected:
    repos = nested_repos(root)
    notes = []
    if len(repos) >= 2:
        own = own_tracked(root, repos)
        if not own:
            bad = [r for r in repos if path_problem(r)]
            if bad:
                notes.append(f"sub-repos left out of the contexts because setup-project cannot write their names: {', '.join(bad)};"
                             " the workspace .gitignore still ignores them")
            good = [r for r in repos if r not in bad]
            return Detected(Layout.WORKSPACE, good, notes, clashing(repos))
        notes.append(
            f"nested git repos {', '.join(repos)} found, but this repo tracks its own files ({', '.join(own[:3])});"
            " treated as a single repo or monorepo, not a workspace"
        )
    sources = monorepo_sources(root)
    if sources:
        found = set()
        for patterns, manifest in sources.values():
            found |= expand(root, patterns, manifest)
        bad = sorted(p for p in found if path_problem(p))
        if bad:
            notes.append(f"package paths left out because setup-project cannot write them: {', '.join(bad)}")
        contexts = sorted(found - set(bad))
        if not contexts:
            notes.append(
                f"monorepo signals ({', '.join(sources)}) list no package that holds its manifest;"
                " ask which packages there are, or use single if this repo is one package"
            )
        return Detected(Layout.MONOREPO, contexts, notes, [])
    return Detected(Layout.SINGLE, [], notes, [])


def clash_problem(names: list) -> str:
    return (
        f"sub-repo {', '.join(n + '/' for n in names)} has the name of a path the workspace repo tracks"
        f" ({', '.join(sorted(owned_names()))}, in any letter case); rename or move it first"
    )


def verify_skills(root: str) -> list:
    if os.path.islink(os.path.join(root, ".claude")):
        return []
    found = [p for p in child_dirs(root, ".claude/skills") if posixpath.basename(p).startswith("verify-")]
    return sorted(p for p in found if os.path.isfile(os.path.join(root, *p.split("/"), "SKILL.md")))


def root_problems(root: str) -> list:
    home = os.path.realpath(os.path.expanduser("~"))
    configs = {os.path.realpath(os.path.join(home, ".claude"))}
    if os.environ.get("CLAUDE_CONFIG_DIR"):
        configs.add(os.path.realpath(os.environ["CLAUDE_CONFIG_DIR"]))
    if not os.path.isdir(root):
        return [f"{root} is not a directory"]
    if root == os.sep:
        return ["root is /; run inside a repo"]
    if root == home:
        return ["root is your home directory; run inside a repo"]
    if any(inside(c, root) for c in configs):
        return ["root is the Claude config dir or inside it; run inside a repo"]
    if ".git" in root.split(os.sep) or git_ok(root, "rev-parse", "--is-inside-git-dir") == "true":
        return ["root is inside a .git directory; run from the repo's top folder"]
    return []


def file_refusals(root: str, layout: Layout) -> list:
    out = []
    for t in REGISTRY[layout]:
        state = read_target(root, t.path)
        if state.problem:
            out.append(state.problem)
        elif t.markers and state.content is not None and block_problem(t.path, state.content, t.markers):
            out.append(block_problem(t.path, state.content, t.markers))
    return out


def block_problem(rel: str, text: str, markers: Markers) -> str | None:
    state, _, b, _ = find_block(text, markers)
    if state == "unclosed":
        return f"{rel} has a code fence opened at line {b + 1} that never closes; close it by hand"
    if state == "malformed":
        return f"{rel} has unbalanced or duplicate ai-workflow markers; fix by hand"
    return None


def cmd_detect(root: str) -> int:
    try:
        return detect_json(root)
    except SetupError as e:
        print(json.dumps({"root": root, "error": f"setup-project: {e}", "refuse": [str(e)]}, indent=2, ensure_ascii=False))
        print(f"setup-project: {e}", file=sys.stderr)
        return e.exit_code


def detect_json(root: str) -> int:
    problems = root_problems(root)
    if problems:
        print(json.dumps({"root": root, "refuse": problems}, indent=2))
        return 0
    det = detect_layout(root)
    layout, contexts = det.layout, det.contexts
    g = git_state(root)
    claude_path = os.path.join(root, "CLAUDE.md")
    claude = read_target(root, "CLAUDE.md")
    text = claude.content or ""
    tracker = read_target(root, ISSUE_TRACKER)
    refuse = file_refusals(root, layout)
    if det.clashes:
        refuse.append(clash_problem(det.clashes))
    git_problem = git_refusal(layout, g)
    if git_problem:
        refuse.append(git_problem)
    out = {
        "root": root,
        "layout_detected": layout.value,
        "contexts_detected": [{"name": posixpath.basename(p), "path": p} for p in contexts],
        "layout_notes": det.notes,
        "matt_offers_multi_context": matt_offers_multi_context(root),
        "git": g.as_dict(),
        "claude_md": "symlink" if os.path.islink(claude_path) else ("file" if os.path.lexists(claude_path) else "absent"),
        "agents_md": os.path.isfile(os.path.join(root, "AGENTS.md")),
        "block": find_block(text, CLAUDE_MARKERS)[0],
        "previous_answers": previous_answers(text),
        "shared_stack_asked": "shared_stack" in (previous_answers(text) or {}),
        "agent_skills_outside_block": heading_outside_block(text, CLAUDE_MARKERS, AGENT_SKILLS_HEADING),
        "matt_setup": {
            "issue_tracker_exists": tracker.content is not None or tracker.problem is not None,
            "points_at_docs_work": "docs/work/" in (tracker.content or ""),
        },
        "verify_skills": verify_skills(root),
        "refuse": refuse,
    }
    print(json.dumps(out, indent=2, ensure_ascii=False))
    return 0



def target_changes(root: str, t: Target, answers: Answers) -> list:
    state = read_target(root, t.path)
    if state.problem:
        return [Change(t.path, t.kind, "refuse", state.problem)]
    desired = t.render(answers)
    if t.kind == "seed":
        if state.content is None:
            return [Change(t.path, "seed", "create", "file is absent", None, desired)]
        notes = [Change(t.path, "seed", "note", n) for n in t.notes(state.content, answers)]
        return [Change(t.path, "seed", "keep", "exists; seeds are never rewritten")] + notes
    if state.content is None:
        return [Change(t.path, "block", "create", "file is absent", None, t.tail(t.create_prefix(root) + desired))]
    merged = merge_block(state.content, desired, t.markers, t.on_top)
    if merged is None:
        return [Change(t.path, "block", "refuse", block_problem(t.path, state.content, t.markers))]
    block_only = merged
    merged = t.tail(merged)
    if merged == state.content:
        return [Change(t.path, "block", "unchanged", "block is up to date")]
    present = find_block(state.content, t.markers)[0] == "present"
    reason = "block differs; replaced in place" if present else ("block added at the top" if t.on_top else "block appended")
    if block_only == state.content:
        reason = "Agent skills section appended after the block"
    return [Change(t.path, "block", "replace", reason, state.content, merged, state.mode)]


def layout_changes(root: str, answers: Answers, det: Detected) -> list:
    out = [Change("layout", "layout", "note", n) for n in det.notes]
    if answers.layout is Layout.WORKSPACE:
        own = own_tracked(root, [c.path for c in answers.contexts])
        if own:
            out.append(Change("layout", "layout", "refuse",
                              f"this repo tracks its own files ({', '.join(own[:3])}); a workspace .gitignore would hide them"))
        clashes = sorted(set(clashing([c.path for c in answers.contexts])) | set(det.clashes))
        if clashes:
            out.append(Change("layout", "layout", "refuse", clash_problem(clashes)))
        hidden = hidden_by_whitelist(root, [c.path.split("/", 1)[0] for c in answers.contexts])
        if hidden:
            out.append(Change(".gitignore", "block", "note", f"the workspace .gitignore will ignore these top-level items: {', '.join(hidden)}"))
    if answers.layout is Layout.MONOREPO and not answers.contexts:
        out.append(Change("GLOSSARY-MAP.md", "seed", "note", "no packages listed: the map is seeded with no lines; add one per package"))
    return out


def ignored_outputs(root: str, changes: list) -> list:
    """Files setup writes that the merged .gitignore would ignore, checked by git itself in a scratch repo."""
    merged = next((c.after for c in changes if c.target == ".gitignore" and c.after is not None), None)
    if merged is None:
        merged = read_small(root, ".gitignore") or ""
    files = [t.path for t in REGISTRY[Layout.WORKSPACE]]
    with tempfile.TemporaryDirectory(prefix="setup-project-") as tmp:
        if git(tmp, "init", "-q").returncode != 0:
            raise SetupError("could not create a scratch repo to check the merged .gitignore")
        with open(os.path.join(tmp, ".gitignore"), "w", encoding="utf-8") as f:
            f.write(merged)
        res = git(tmp, "check-ignore", "--no-index", "--", *files)
    if res.returncode not in (0, 1):
        raise SetupError(f"`git check-ignore` failed on the merged .gitignore: {res.stderr.strip()[:200]}")
    return [p for p in res.stdout.splitlines() if p]


def build_plan(root: str, answers: Answers) -> list:
    g = git_state(root)
    changes = layout_changes(root, answers, detect_layout(root))
    init = git_init_change(answers.layout, g, answers)
    if init:
        changes.append(init)
    for t in REGISTRY[answers.layout]:
        changes.extend(target_changes(root, t, answers))
    if answers.layout is Layout.WORKSPACE:
        ignored = ignored_outputs(root, changes)
        if ignored:
            changes.append(Change(".gitignore", "block", "refuse",
                                  f"files setup writes would be ignored by the merged .gitignore: {', '.join(ignored)}"
                                  " (a rule of yours after the managed block, such as /*, hides them);"
                                  " add !/<name> lines for them or merge the block by hand"))
    init_planned = init is not None and init.status == "create"
    wants_develop = answers.base_branch == "develop" and answers.create_develop
    no_commit_yet = init_planned or (g.is_repo and not g.has_commits)
    if answers.layout is Layout.WORKSPACE and wants_develop and no_commit_yet:
        # Also on a re-run after a failed initial commit, so develop is never silently left missing.
        files = [t.path for t in REGISTRY[answers.layout]]
        changes.append(Change("initial commit", "commit", "create",
                              "a new repo has no commit to branch develop from, so commit the files above first",
                              after="\0".join(files)))
        changes.append(Change("develop", "branch", "create", "branch from the initial commit", after="HEAD"))
        return changes
    branch = branch_change(root, g, answers, init_planned)
    if branch:
        changes.append(branch)
    return changes


def digest(answers: Answers, changes: list) -> str:
    """Covers `before` too, so a file edited after the plan was shown cannot be overwritten unseen."""
    payload = {
        "answers": answers.as_dict(),
        "changes": [[c.target, c.kind, c.status, c.before, c.after] for c in changes],
    }
    blob = json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(blob.encode("utf-8")).hexdigest()


def is_action(c: Change) -> bool:
    return c.status in ACTIONABLE


def unified(target: str, before: str | None, after: str | None) -> str:
    return "".join(
        difflib.unified_diff(
            (before or "").splitlines(keepends=True),
            (after or "").splitlines(keepends=True),
            "/dev/null" if before is None else f"a/{target}",
            f"b/{target}",
        )
    )


def render_plan(root: str, answers: Answers, changes: list) -> str:
    out = [f"root: {root}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if not is_action(c):
            continue
        if c.kind == "git-init":
            out.append(f"  will run: git -C {root} init")
        elif c.kind == "commit":
            out.append(f"  will run: git -C {root} add -- <the files above>, then git commit -m \"{INITIAL_COMMIT}\"")
        elif c.kind == "branch":
            out.append(f"  will run: git -C {root} branch develop {c.after}")
        else:
            out.append(unified(c.target, c.before, c.after).rstrip("\n"))
    if not any(is_action(c) for c in changes):
        out.append("nothing to change")
    out.append(f"digest: {digest(answers, changes)}")
    return "\n".join(out) + "\n"


def refusal_error(changes: list) -> Refused:
    reasons = "; ".join(f"{c.target}: {c.reason}" for c in changes if c.status == "refuse")
    return Refused(f"refused, nothing written: {reasons}")


def cmd_plan(root: str, answers: Answers) -> int:
    changes = build_plan(root, answers)
    sys.stdout.write(render_plan(root, answers, changes))
    if any(c.status == "refuse" for c in changes):
        raise refusal_error(changes)
    return 0



class Backups:
    """One stamp dir per apply under the git common dir, created only when something is replaced."""

    def __init__(self, root: str):
        self.root = root
        self.stamp_dir = None

    def _dir(self) -> str:
        if self.stamp_dir:
            return self.stamp_dir
        common = git_ok(self.root, "rev-parse", "--git-common-dir")
        if not common:
            raise SetupError("cannot find the git common dir for backups")
        common = os.path.realpath(common if os.path.isabs(common) else os.path.join(self.root, common))
        base = os.path.join(common, "ai-workflow", "backups")
        os.makedirs(base, mode=0o700, exist_ok=True)
        stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        for n in range(1000):
            candidate = os.path.join(base, stamp if n == 0 else f"{stamp}-{n}")
            try:
                os.mkdir(candidate, 0o700)
                self.stamp_dir = candidate
                return candidate
            except FileExistsError:
                continue
        raise SetupError("could not create a fresh backup dir")

    def save(self, rel: str) -> str:
        dest = os.path.join(self._dir(), *rel.split("/"))
        os.makedirs(os.path.dirname(dest), mode=0o700, exist_ok=True)
        with open(os.path.join(self.root, *rel.split("/")), "rb") as f:
            data = f.read()
        fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        return dest


def run_git_action(root: str, *args: str) -> None:
    res = git(root, *args)
    if res.returncode != 0:
        raise SetupError(f"`git -C {root} {' '.join(args)}` failed: {res.stderr.strip()}")
    print(f"ran git -C {root} {' '.join(args)}")


def cmd_apply(root: str, answers: Answers, plan_digest: str) -> int:
    changes = build_plan(root, answers)
    if digest(answers, changes) != plan_digest:
        print("setup-project: state changed since plan; run plan again", file=sys.stderr)
        return 3
    if any(c.status == "refuse" for c in changes):
        raise refusal_error(changes)
    actions = [c for c in changes if is_action(c)]
    if not actions:
        print("nothing to change")
        return 0
    for c in actions:
        if c.kind == "git-init":
            run_git_action(root, "init", "-q")
    backups = Backups(root)
    for c in actions:
        if c.status == "replace":
            print(f"backed up {c.target} -> {backups.save(c.target)}")
    for c in actions:
        if c.kind in ("block", "seed"):
            path = write_atomic(root, c.target, c.after, c.mode if c.mode is not None else 0o644)
            print(f"wrote {path}")
    for c in actions:
        if c.kind == "commit":
            files = c.after.split("\0")
            run_git_action(root, "add", "--", *files)
            run_git_action(root, "commit", "-q", "-m", INITIAL_COMMIT, "--", *files)
    for c in actions:
        if c.kind == "branch":
            run_git_action(root, "branch", "develop", c.after)
    return 0



def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="setup_project.py", description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    for name in ("detect", "plan", "apply"):
        p = sub.add_parser(name)
        p.add_argument("--root", metavar="DIR", help="repo root (default: current directory)")
        if name != "detect":
            p.add_argument("--answers", required=True, metavar="FILE", help="answers JSON file")
        if name == "apply":
            p.add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    root = os.path.realpath(args.root or os.getcwd())
    try:
        if args.cmd == "detect":
            return cmd_detect(root)
        problems = root_problems(root)
        if problems:
            raise Refused(problems[0])
        answers = load_answers(args.answers, root)
        return cmd_plan(root, answers) if args.cmd == "plan" else cmd_apply(root, answers, args.plan)
    except SetupError as e:
        print(f"setup-project: {e}", file=sys.stderr)
        return e.exit_code
    except OSError as e:
        where = os.path.relpath(e.filename, root) if isinstance(e.filename, str) else "a file"
        print(f"setup-project: {e.strerror or type(e).__name__}: {where}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
