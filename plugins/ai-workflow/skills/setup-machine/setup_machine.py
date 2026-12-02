#!/usr/bin/env python3
"""Prepare a Claude Code profile for ai-workflow: pstack model rule, personal CLAUDE.md, superpowers off.
`--autoupdate-only` instead turns on auto-update for the ai-workflow marketplace in the user settings.json.
The core rules go to rules/ai-workflow-core.md only for a skills-only install (no ai-workflow plugin enabled outside
project or local scope), since the plugin's own SessionStart hook loads them otherwise; `--core-rules-only` plans that file alone.

Every pstack role is written as the claude-code default from the ai-workflow model setting (see
../model-setting/model_setting.py). With no valid setting the rule is `needs-setting` and nothing is applied.
`--rule-only` plans the pstack rule alone, for the model-setting skill to refresh it after a change.

`plan` shows every change and a digest. `apply --plan DIGEST` recomputes the plan and writes only
if the digest still matches and nothing is refused, backing up each file it replaces. A failure
part way through rolls back what this run already changed.
"""
from __future__ import annotations

import argparse
import contextlib
import dataclasses
import datetime
import difflib
import errno
import hashlib
import importlib.util
import json
import os
import re
import secrets
import signal
import stat
import subprocess
import sys
import urllib.parse
from typing import Literal

MARKER = "<!-- ai-workflow:personal-layer v1 -->"
BOM = "﻿"
PSTACK_ID = "pstack@cursor-plugins"
SUPERPOWERS_PREFIX = "superpowers@"
STEP5_HEADING = "### 5. Write the rule"
SECTION_END = re.compile(r"^(# |##)")
ROLE_NAME = re.compile(r"[A-Za-z][A-Za-z0-9 ,:._/()\-]{0,79}")
# pstack treats a rule without its `# defaults` line as stale; it is the one upstream comment copied.
DEFAULTS_LINE = re.compile(r"^# defaults: \d+$")
PLACEHOLDER = re.compile(r"\{\{.*?\}\}", re.S)
MAX_PERSONAL_BYTES = 8 * 1024
RULE_TITLE = (
    "# pstack model configuration, written by /ai-workflow:setup-machine. One line per role."
    " Delete a line to fall back to the skill default."
)
SETTING_LINE = (
    "# Every role follows the claude-code default in the ai-workflow model setting"
    " (${{XDG_CONFIG_HOME:-$HOME/.config}}/ai-workflow/model-setting.json): {model} {effort}."
    " Change it with /ai-workflow:model-setting."
)
BUDGET_LABELS = {"max": "unlimited", "xhigh": "large", "high": "medium", "medium": "small", "low": "small"}
NEEDS_SETTING = "no Claude Code model setting; run /ai-workflow:model-setting first"
ACTIONABLE = {"create", "replace", "disable", "remove"}
BLOCKING = {"refuse", "needs-setting"}
MODEL_SETTING_MODULE = "ai_workflow_model_setting"
SELF_MODULE = "ai_workflow_setup_machine"
CLI_TIMEOUT = 60
BACKUP_DIR = "ai-workflow-backups"
SETTINGS = "settings.json"
CORE_RULES_COPY = os.path.join(os.path.dirname(os.path.abspath(__file__)), "core-rules.md")
CORE_RULES_TARGET = "rules/ai-workflow-core.md"
CORE_COPY_HEADER = re.compile(r"<!-- ai-workflow:core-rules-copy v([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?): .*-->")
CORE_MARKER = "<!-- ai-workflow:core-rules v"
SELF_PLUGIN_PREFIX = "ai-workflow@"
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
MARKETPLACE = "ai-workflow"
MARKETPLACE_SOURCE = {"source": "github", "repo": "sensecherise/ai-workflow"}
KNOWN_MARKETPLACES = "plugins/known_marketplaces.json"
MAX_JSON_BYTES = 1 << 20
MAX_JSON_DEPTH = 64
AUTOUPDATE_KEY = f'extraKnownMarketplaces["{MARKETPLACE}"]'
SHOWN_SOURCE_FIELDS = ("source", "repo", "url", "ref")
SECRET_SOURCE_FIELDS = ("headers", "headersHelper")
SCP_LIKE = re.compile(r"[A-Za-z0-9._-]+@[A-Za-z0-9.-]+:[^@?#]*")  # user@host:path, as git reads it over ssh
SSH_SCHEMES = ("ssh", "git+ssh", "ssh+git")  # an ssh user name is never a secret; over https it can be a token
PLAIN_USER = re.compile(r"[A-Za-z0-9._-]+")
# user:password@ at the start, as in user:password@host:path. Anchored, and the first part can't hold a colon,
# so a long run of colons is read once (linear), never backtracked over.
SCP_PASSWORD = re.compile(r"[^/@:]*:[^/@]*@")
BAD_URL = "the `url` is not a valid URL"


class SetupError(Exception):
    pass


class Terminated(BaseException):
    """Raised from the SIGTERM handler so a kill takes the same rollback path as Ctrl-C."""


def raise_terminated(signum, frame) -> None:
    raise Terminated()


@dataclasses.dataclass(frozen=True)
class FileState:
    rel: str
    content: str | None
    mode: int | None
    problem: str | None


@dataclasses.dataclass(frozen=True)
class RuleSource:
    defaults_line: str | None
    roles: list[tuple[str, int]]


@dataclasses.dataclass(frozen=True)
class Change:
    target: str
    kind: str
    status: str
    reason: str
    before: str | None = None
    after: str | None = None
    plugin_id: str | None = None
    mode: int | None = None
    detail: tuple[str, ...] = ()


@dataclasses.dataclass(frozen=True)
class Undo:
    action: Literal["restore", "unlink", "rmdir", "enable", "recreate"]
    target: str
    content: str | None = None
    mode: int | None = None


def step5_block(skill_text: str) -> list[tuple[int, str]]:
    """(line number, line) pairs of the first fenced block inside step 5's own section."""
    lines = skill_text.splitlines()
    start = next((i for i, line in enumerate(lines) if line.rstrip() == STEP5_HEADING), None)
    if start is None:
        raise SetupError(f"setup-pstack SKILL.md has no '{STEP5_HEADING}' heading")
    block = None
    for i in range(start + 1, len(lines)):
        line = lines[i]
        if block is not None:
            if line.startswith("```"):
                return block
            block.append((i + 1, line))
        elif line.startswith("```"):
            block = []
        elif SECTION_END.match(line):
            break
    if block is not None:
        raise SetupError("setup-pstack step 5's fenced block is never closed")
    raise SetupError("setup-pstack step 5 has no fenced block")


def parse_rule_source(skill_text: str) -> RuleSource:
    """Role names, panel sizes and the `# defaults` line from setup-pstack step 5. Upstream values are never copied."""
    block = step5_block(skill_text)
    if block and block[0][1].rstrip() == "---":
        end = next((k for k in range(1, len(block)) if block[k][1].rstrip() == "---"), None)
        if end is None:
            raise SetupError("setup-pstack step 5's frontmatter is never closed")
        block = block[end + 1:]
    roles = []
    defaults_line = None
    for lineno, line in block:
        if not line.strip():
            continue
        if line[0].isspace():
            raise SetupError(f"setup-pstack SKILL.md line {lineno}: {line!r} is indented; expected 'role name: value'")
        if DEFAULTS_LINE.match(line):
            defaults_line = line
            continue
        if line.startswith("#"):
            continue
        name, sep, value = line.rpartition(": ")
        entries = [e for e in (v.strip() for v in value.split(",")) if e]
        if not sep or not ROLE_NAME.fullmatch(name) or not entries:
            raise SetupError(f"setup-pstack SKILL.md line {lineno}: {line!r} is not a 'role name: value' line")
        roles.append((name, len(entries)))
    if not roles:
        raise SetupError("no pstack roles parsed from setup-pstack step 5")
    return RuleSource(defaults_line, roles)


def budget_line(effort: str) -> str:
    return f"# budget: {BUDGET_LABELS[effort]} ({effort})"


def render_rule(source: RuleSource, model: str, effort: str) -> str:
    header = [
        RULE_TITLE,
        SETTING_LINE.format(model=model, effort=effort),
        *([source.defaults_line] if source.defaults_line else []),
        budget_line(effort),
    ]
    role = f"{model} {effort}"
    roles = [f"{name}: {', '.join([role] * size)}" for name, size in source.roles]
    return "\n".join(header + roles) + "\n"


def file_change(state: FileState, desired: str, reason: str = "content differs") -> Change:
    if state.problem:
        return Change(state.rel, "file", "refuse", state.problem)
    if state.content is None:
        return Change(state.rel, "file", "create", "file is absent", None, desired)
    if state.content == desired:
        return Change(state.rel, "file", "unchanged", "already up to date")
    return Change(state.rel, "file", "replace", reason, state.content, desired, mode=state.mode)


def rule_change(state: FileState, skill_text: str, default: tuple | None) -> Change:
    source = parse_rule_source(skill_text)
    if state.problem:
        return Change(state.rel, "file", "refuse", state.problem)
    if default is None:
        return Change(state.rel, "file", "needs-setting", NEEDS_SETTING)
    return file_change(state, render_rule(source, *default))


def model_setting_default() -> tuple | None:
    """(agent model, effort) of the claude-code default, or None when there is no valid setting."""
    module = sys.modules.get(MODEL_SETTING_MODULE)
    if module is None:
        # model_setting loads this file under SELF_MODULE; point that name at this copy so both share one SetupError.
        sys.modules.setdefault(SELF_MODULE, sys.modules[__name__])
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "model-setting", "model_setting.py")
        spec = importlib.util.spec_from_file_location(MODEL_SETTING_MODULE, path)
        module = importlib.util.module_from_spec(spec)
        sys.modules[MODEL_SETTING_MODULE] = module
        spec.loader.exec_module(module)
    return module.rule_default()


def starts_with_marker(text: str) -> bool:
    if text.startswith(BOM):
        text = text[len(BOM):]
    return text.split("\n", 1)[0].strip() == MARKER


def validate_personal(text: str) -> str | None:
    if not starts_with_marker(text):
        return f"proposal's first line must be {MARKER}"
    if PLACEHOLDER.search(text):
        return "proposal still has unfilled {{...}} placeholders"
    if len(text.encode("utf-8")) >= MAX_PERSONAL_BYTES:
        return f"proposal is {len(text.encode('utf-8'))} bytes; keep it under {MAX_PERSONAL_BYTES}"
    return None


def personal_change(state: FileState, proposal: str | None) -> Change:
    if state.problem:
        return Change(state.rel, "file", "refuse", state.problem)
    if state.content is not None and starts_with_marker(state.content):
        return Change(state.rel, "file", "skip", "already a personal layer; edit it by hand")
    if proposal is None:
        why = "absent" if state.content is None else "present without the personal-layer marker"
        return Change(state.rel, "file", "needs-proposal", f"CLAUDE.md is {why}; build a proposal and pass --personal")
    problem = validate_personal(proposal)
    if problem:
        return Change(state.rel, "file", "refuse", problem)
    if not proposal.endswith("\n"):
        proposal += "\n"
    reason = "content differs"
    if state.content is not None and state.content.startswith(BOM) and not proposal.startswith(BOM):
        proposal = BOM + proposal
        reason = "content differs; keeps the existing file's UTF-8 byte-order mark"
    return file_change(state, proposal, reason)


def superpowers_changes(plugins: list[dict]) -> list[Change]:
    changes = []
    for p in plugins:
        pid = str(p.get("id", ""))
        if not pid.startswith(SUPERPOWERS_PREFIX):
            continue
        scope = p.get("scope")
        target = SETTINGS if scope == "user" else f"plugin {pid}"
        if not p.get("enabled"):
            changes.append(Change(target, "plugin", "unchanged", f"disabled at {scope} scope", plugin_id=pid))
        elif scope == "user":
            changes.append(Change(target, "plugin", "disable", "enabled at user scope", plugin_id=pid))
        else:
            where = f" in {p['projectPath']}" if p.get("projectPath") else ""
            changes.append(Change(target, "plugin", "skip", f"enabled at {scope} scope{where}; not touched", plugin_id=pid))
    return changes


def digest(changes: list[Change], actionable: set[str] = ACTIONABLE) -> str:
    """Covers `before` too, so a file edited after the plan was shown cannot be overwritten unseen."""
    h = hashlib.sha256()
    for c in changes:
        if c.status in actionable:
            h.update(json.dumps([c.target, c.status, c.before, c.after, c.plugin_id]).encode("utf-8"))
    return h.hexdigest()[:16]


def unified(target: str, before: str | None, after: str | None) -> str:
    return "".join(
        difflib.unified_diff(
            (before or "").splitlines(keepends=True),
            (after or "").splitlines(keepends=True),
            f"a/{target}",
            f"b/{target}",
        )
    )


def render_plan(cfg: str, changes: list[Change]) -> str:
    out = [f"config dir: {cfg}"]
    for c in changes:
        label = c.target if c.kind != "plugin" else f"{c.target} ({c.plugin_id})"
        out.append(f"[{c.status}] {label}: {c.reason}")
        if c.kind == "settings":
            out.extend(c.detail if c.status in ("create", "replace") else ())
        elif c.status in ("create", "replace", "remove"):
            out.append(unified(c.target, c.before, c.after).rstrip("\n"))
        elif c.status == "disable":
            out.append(f"  will run: claude plugin disable {c.plugin_id} --scope user")
            out.append(f'  settings.json: enabledPlugins["{c.plugin_id}"]: true -> false')
            out.append("  the claude CLI rewrites all of settings.json in its own formatting (keys and values kept); the backup keeps the original")
    if not any(c.status in ACTIONABLE | BLOCKING for c in changes):
        out.append("nothing to change")
    out.append(f"plan digest: {digest(changes)}")
    return "\n".join(out) + "\n"


# Every config-dir file is reached through an fd opened with O_NOFOLLOW: a path check followed by a
# path write races with a concurrent symlink swap of rules/ and can write outside the config dir.


@contextlib.contextmanager
def opened(fd: int):
    try:
        yield fd
    finally:
        os.close(fd)


def open_dir(parent_fd: int, name: str) -> int:
    return os.open(name, DIR_FLAGS, dir_fd=parent_fd)


def make_dir(parent_fd: int, name: str, mode: int) -> bool:
    try:
        os.mkdir(name, mode, dir_fd=parent_fd)
        return True
    except FileExistsError:
        return False


def read_fd(fd: int) -> bytes:
    chunks = []
    while True:
        chunk = os.read(fd, 1 << 16)
        if not chunk:
            return b"".join(chunks)
        chunks.append(chunk)


def write_atomic(dir_fd: int, name: str, data: bytes, mode: int) -> None:
    tmp = f".ai-workflow-{secrets.token_hex(8)}.tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dir_fd)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.fchmod(f.fileno(), mode)
        os.rename(tmp, name, src_dir_fd=dir_fd, dst_dir_fd=dir_fd)
    except BaseException:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(tmp, dir_fd=dir_fd)
        raise


def config_dir() -> str:
    raw = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    return os.path.realpath(raw)


def open_config_dir(cfg: str) -> int:
    try:
        return os.open(cfg, os.O_RDONLY | os.O_DIRECTORY)
    except OSError as e:
        raise SetupError(f"cannot open config dir {cfg}: {e.strerror}")


def read_target(cfg_fd: int, rel: str) -> FileState:
    sub, name = os.path.split(rel)

    def refuse(why: str) -> FileState:
        return FileState(rel, None, None, why)

    with contextlib.ExitStack() as stack:
        dir_fd = cfg_fd
        if sub:
            try:
                st = os.stat(sub, dir_fd=cfg_fd, follow_symlinks=False)
            except FileNotFoundError:
                return FileState(rel, None, None, None)
            except OSError as e:
                return refuse(f"cannot inspect {sub}/: {e.strerror}")
            if stat.S_ISLNK(st.st_mode):
                return refuse(f"{sub}/ is a symlink; replacing files through it is unsafe")
            if not stat.S_ISDIR(st.st_mode):
                return refuse(f"{sub} exists but is not a directory")
            try:
                dir_fd = stack.enter_context(opened(open_dir(cfg_fd, sub)))
            except OSError as e:
                if e.errno == errno.ELOOP:
                    return refuse(f"{sub}/ is a symlink; replacing files through it is unsafe")
                return refuse(f"cannot open {sub}/: {e.strerror}")
        try:
            fd = stack.enter_context(opened(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)))
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                return refuse("target exists but is not a regular file")
            mode = os.fstat(fd).st_mode & 0o777
            raw = read_fd(fd)
        except FileNotFoundError:
            return FileState(rel, None, None, None)
        except OSError as e:
            if e.errno == errno.ELOOP:
                return refuse("target is a symlink; replacing it would break the link")
            return refuse(f"cannot read target: {e.strerror}")
    try:
        return FileState(rel, raw.decode("utf-8"), mode, None)
    except UnicodeDecodeError:
        return refuse("target is not UTF-8 text")


def run_cli(args: list[str]) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(["claude", *args], capture_output=True, timeout=CLI_TIMEOUT)
    except FileNotFoundError:
        raise SetupError("the `claude` CLI is not on PATH")
    except subprocess.TimeoutExpired:
        raise SetupError(f"`claude {' '.join(args)}` timed out after {CLI_TIMEOUT}s")


def cli_failure(args: list[str], res: subprocess.CompletedProcess) -> SetupError:
    return SetupError(f"`claude {' '.join(args)}` failed: {res.stderr.decode('utf-8', 'replace').strip()}")


def list_plugins() -> list[dict]:
    args = ["plugin", "list", "--json"]
    res = run_cli(args)
    if res.returncode != 0:
        raise cli_failure(args, res)
    try:
        data = json.loads(res.stdout.decode("utf-8"))
    except UnicodeDecodeError:
        raise SetupError("`claude plugin list --json` printed non-UTF-8 output")
    except json.JSONDecodeError:
        raise SetupError("`claude plugin list --json` did not print JSON")
    if not isinstance(data, list):
        raise SetupError("`claude plugin list --json` did not print a list")
    return [p for p in data if isinstance(p, dict)]


def read_text_file(path: str, label: str) -> str:
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8")
    except OSError as e:
        raise SetupError(f"cannot read {label}{path}: {e.strerror}")
    except UnicodeDecodeError:
        raise SetupError(f"{label}{path} is not UTF-8 text")


def pstack_skill_text(root: str | None, plugins: list[dict]) -> str:
    """setup-pstack's SKILL.md from the pstack plugin, else from a skills-only install in <config dir>/skills
    (`npx skills add cursor/plugins`), which keeps the same skills/setup-pstack/SKILL.md shape."""
    if root is None:
        entry = next((p for p in plugins if p.get("id") == PSTACK_ID), None)
        if entry and entry.get("installPath"):
            root = str(entry["installPath"])
        elif os.path.isfile(os.path.join(config_dir(), "skills", "setup-pstack", "SKILL.md")):
            root = config_dir()
        else:
            raise SetupError(f"{PSTACK_ID} is not installed, and no setup-pstack skill is in {config_dir()}/skills;"
                             " install pstack (README Install), then run this again")
    return read_text_file(os.path.join(root, "skills", "setup-pstack", "SKILL.md"), "")


def bundled_core_rules() -> tuple[str, str]:
    """(version, core rules) from this skill's core-rules.md, the copy sync-core-rules.sh writes."""
    text = read_text_file(CORE_RULES_COPY, "the core rules copy ")
    first, _, rules = text.partition("\n")
    m = CORE_COPY_HEADER.fullmatch(first)
    if not m or not rules.strip():
        raise SetupError(f"{CORE_RULES_COPY} has no ai-workflow:core-rules-copy first line; reinstall ai-workflow")
    return m.group(1), rules


def plugin_entries(plugins: list[dict]) -> list[dict]:
    return [p for p in plugins if str(p.get("id", "")).startswith(SELF_PLUGIN_PREFIX)]


def core_rules_change(state: FileState, plugins: list[dict]) -> Change:
    """The core rules for a skills-only install, as rules/ai-workflow-core.md, which Claude Code loads into every
    session. With an ai-workflow plugin enabled outside project or local scope (user, or synced from the account) the
    hook already loads them in every session, so a file of ours is removed instead and none is written. A disabled
    entry, or one enabled only at project or local scope, loads nothing outside that project, so it counts as a
    skills-only install. The scope is compared ignoring case, and an enabled entry that reports no scope counts as a
    plugin install. A file of that name without our marker is someone else's and is never touched."""
    ours = state.content is not None and state.content.lstrip(BOM).startswith(CORE_MARKER)
    enabled = [p for p in plugin_entries(plugins)
               if p.get("enabled") and str(p.get("scope") or "").lower() not in ("project", "local")]
    if state.problem:
        return Change(state.rel, "file", "refuse", state.problem)
    if enabled:
        scope = enabled[0].get("scope")
        how = f"enabled at {scope} scope" if scope else "enabled (scope not reported)"
        why = f"the {enabled[0].get('id')} plugin, {how}, loads the core rules through its SessionStart hook"
        if state.content is None:
            return Change(state.rel, "file", "unchanged", f"not written: {why}")
        if not ours:
            return Change(state.rel, "file", "unchanged", f"left alone: it has no ai-workflow marker, and {why}")
        return Change(state.rel, "file", "remove", f"{why}, so this file would load them twice", state.content, None,
                      mode=state.mode)
    version, rules = bundled_core_rules()
    desired = (f"{CORE_MARKER}{version}: written by the setup-machine skill for a skills-only install."
               f" Re-run that skill after you update the skills. -->\n{rules}")
    if state.content is not None and not ours:
        return Change(state.rel, "file", "refuse", "exists without the ai-workflow marker; move it aside, then run plan again")
    return file_change(state, desired, "content differs from this version's core rules")


def dump_like(data: dict, before: str | None) -> str:
    """JSON text in the layout of the file it replaces, so a diff shows little beyond the changed keys: the same
    indent (a compact file stays compact), the same final newline and CRLF line ends, non-ASCII kept as is. A new file gets two spaces."""
    if before is None:
        return json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    indent = re.search(r"\n([ \t]+)\S", before)
    if indent:
        text = json.dumps(data, indent=indent.group(1), ensure_ascii=False)
    elif "\n" in before.strip():
        text = json.dumps(data, indent=0, ensure_ascii=False)
    else:
        text = json.dumps(data, ensure_ascii=False)
    text += "\n" if before.endswith("\n") else ""
    return text.replace("\n", "\r\n") if "\r\n" in before else text


def json_depth(value) -> int:
    """Nesting depth without recursion, so a deep file is measured rather than crashing the measure."""
    depth, stack = 0, [(value, 1)]
    while stack:
        v, d = stack.pop()
        if isinstance(v, (dict, list)):
            depth = max(depth, d)
            stack.extend((c, d + 1) for c in (v.values() if isinstance(v, dict) else v))
    return depth


def read_json_object(cfg_fd: int, rel: str) -> tuple[FileState, dict | None, str | None]:
    """(state, parsed object or None, problem or None). Never follows a symlink; refuses a file over
    MAX_JSON_BYTES before reading it, and one nested deeper than MAX_JSON_DEPTH. An absent file is {}."""
    too_big = f"is larger than {MAX_JSON_BYTES} bytes"
    try:
        st = os.stat(rel, dir_fd=cfg_fd, follow_symlinks=False)
        if stat.S_ISREG(st.st_mode) and st.st_size > MAX_JSON_BYTES:
            return FileState(rel, None, None, too_big), None, too_big
    except OSError:
        pass  # read_target reports it
    state = read_target(cfg_fd, rel)
    if state.problem:
        return state, None, state.problem
    if state.content is None:
        return state, {}, None
    if len(state.content.encode("utf-8")) > MAX_JSON_BYTES:  # grew after the size check
        return state, None, too_big
    if state.content.startswith(BOM):
        return state, None, "starts with a byte-order mark"
    try:
        data = json.loads(state.content)
    except RecursionError:
        return state, None, "is nested too deeply"
    except ValueError:
        return state, None, "is not valid JSON"
    if not isinstance(data, dict):
        return state, None, "is not a JSON object"
    if json_depth(data) > MAX_JSON_DEPTH:
        return state, None, "is nested too deeply"
    return state, data, None


def url_invalid(source: dict) -> bool:
    """True when the source's string `url` is one urllib can't parse, such as an unclosed [ or a port over 65535."""
    url = source.get("url")
    if not isinstance(url, str) or SCP_LIKE.fullmatch(url):
        return False
    try:
        urllib.parse.urlsplit(url).port
    except ValueError:
        return True
    return False


def plain_locator(key: str, value: str) -> bool:
    """True when a `repo` or `url` holds no credential and shows exactly what is written. Neither may hold a
    query string or fragment. A repo holds no @. A url is user@host:path, a file:/// path, or a network URL
    (scheme and host) whose only userinfo is a plain user name over ssh. url_invalid has refused one that
    doesn't parse before this runs."""
    if "?" in value or "#" in value:
        return False
    if key == "repo":
        return "@" not in value
    if SCP_LIKE.fullmatch(value):
        return True
    parts = urllib.parse.urlsplit(value)
    if "@" in parts.path:
        return False
    if parts.scheme == "file" and not parts.netloc:
        return bool(parts.path)
    user, at, _ = parts.netloc.rpartition("@")
    plain_user = not at or parts.scheme in SSH_SCHEMES and bool(PLAIN_USER.fullmatch(user))
    return bool(parts.scheme and parts.netloc) and plain_user


def credential_form(value: str) -> bool:
    """True when a repo or url holds a form that carries a secret: a query string or fragment, a user:password@
    before a scp-like host, or, in a URL, a password or any user name over a scheme that isn't ssh (over https
    a token can be the user name). Linear in the length of the value."""
    if "?" in value or "#" in value or SCP_PASSWORD.match(value):
        return True
    try:
        parts = urllib.parse.urlsplit(value)  # a repo has not been through url_invalid
    except ValueError:
        return False
    if "@" not in parts.netloc:
        return False
    return parts.password is not None or parts.scheme not in SSH_SCHEMES


def source_problem(source: dict) -> str | None:
    """Why a source can't be copied into settings.json, or None when it can. It carries credentials when it holds
    request headers, a headers helper, or a repo or url in a credential_form; any other repo or url that isn't
    plain_locator can't be shown safely."""
    if any(k in source for k in SECRET_SOURCE_FIELDS):
        return "carries credentials, which are never copied"
    bad = [source[k] for k in ("repo", "url") if isinstance(source.get(k), str) and not plain_locator(k, source[k])]
    if any(credential_form(v) for v in bad):
        return "carries credentials, which are never copied"
    return "can't be shown safely, so it is not copied" if bad else None


def registered_source(cfg_fd: int) -> tuple[dict | None, str]:
    """The source Claude Code already registered for the marketplace, so a new settings entry never moves it
    (say, off `#develop`). Falls back to the released default when there is none or it can't be read. None, with
    the reason, when the registered source carries a secret or can't be shown, so it is never copied."""
    _, data, problem = read_json_object(cfg_fd, KNOWN_MARKETPLACES)
    entry = (data or {}).get(MARKETPLACE)
    source = entry.get("source") if isinstance(entry, dict) else None
    if isinstance(source, dict) and isinstance(source.get("source"), str):
        if url_invalid(source):
            return None, f"the source registered in {KNOWN_MARKETPLACES}: {BAD_URL}"
        refusal = source_problem(source)
        if refusal:
            return None, (f"the source registered in {KNOWN_MARKETPLACES} {refusal} into {SETTINGS};"
                          f" turn on auto-update in /plugin, Marketplaces, {MARKETPLACE} instead")
        return dict(source), f"the source already registered in {KNOWN_MARKETPLACES}"
    why = f"{KNOWN_MARKETPLACES}: {problem}" if problem else "no registered source found"
    return dict(MARKETPLACE_SOURCE), f"the released source ({why})"


def shown_locator(key: str, value: str) -> str:
    """A `repo` or `url` for the plan: a plain one as is; a url with only a query string or fragment, without
    them; anything else (an @ that isn't a plain ssh user, a url that isn't a network URL) as ***. url_invalid
    has refused a url that doesn't parse before this runs."""
    if plain_locator(key, value):
        return value
    if key == "url" and "@" not in value:
        parts = urllib.parse.urlsplit(value)
        if parts.scheme and parts.netloc:
            return urllib.parse.urlunsplit((parts.scheme, parts.netloc, parts.path, "", ""))
    return "***"


def shown_entry(entry: dict) -> str:
    """The entry as one JSON line for the plan. Only the source type, ref, autoUpdate and a repo or url that
    shown_locator passes are shown; every other value is ***, since a source can carry headers or tokens."""
    def source_view(source):
        if not isinstance(source, dict):
            return "***"
        view = {}
        for k, v in source.items():
            if k in SHOWN_SOURCE_FIELDS and isinstance(v, str):
                view[k] = shown_locator(k, v) if k in ("repo", "url") else v
            else:
                view[k] = "***"
        return view
    view = {}
    for k, v in entry.items():
        view[k] = source_view(v) if k == "source" else v if k == "autoUpdate" and isinstance(v, bool) else "***"
    return json.dumps(view, ensure_ascii=False)


def autoupdate_change(cfg_fd: int) -> Change:
    """Sets autoUpdate on the marketplace's settings entry. Other keys, their order, the entry's source and the
    file's indent and line ends are kept. The plan shows only this one key, through shown_entry: settings.json
    can hold env values, and a source can hold headers."""
    state, data, problem = read_json_object(cfg_fd, SETTINGS)
    if problem:
        return Change(SETTINGS, "settings", "refuse", problem)
    markets = data.setdefault("extraKnownMarketplaces", {})
    if not isinstance(markets, dict):
        return Change(SETTINGS, "settings", "refuse", '"extraKnownMarketplaces" is not a JSON object')
    absent = MARKETPLACE not in markets
    entry = markets.get(MARKETPLACE)
    if absent:
        source, origin = registered_source(cfg_fd)
        if source is None:
            return Change(SETTINGS, "settings", "refuse", origin)
        markets[MARKETPLACE] = {"source": source, "autoUpdate": True}
        reason = f"adds {AUTOUPDATE_KEY} with auto-update on, using {origin}"
    elif not isinstance(entry, dict):
        return Change(SETTINGS, "settings", "refuse", f"{AUTOUPDATE_KEY} is not a JSON object")
    elif not isinstance(entry.get("source"), dict):
        return Change(SETTINGS, "settings", "refuse", f"{AUTOUPDATE_KEY} has no source object")
    elif entry.get("autoUpdate") is True:
        return Change(SETTINGS, "settings", "unchanged", f"auto-update is already on for {AUTOUPDATE_KEY}")
    elif url_invalid(entry["source"]):
        return Change(SETTINGS, "settings", "refuse", f"{AUTOUPDATE_KEY}: {BAD_URL}")
    else:
        markets[MARKETPLACE] = {**entry, "autoUpdate": True}
        reason = f"turns on auto-update for {AUTOUPDATE_KEY}, keeping its source"
    if state.mode is not None and not state.mode & stat.S_IWUSR:
        return Change(SETTINGS, "settings", "refuse", "is read-only; nothing was changed")
    detail = (
        f"  {AUTOUPDATE_KEY}: {'absent' if absent else shown_entry(entry)}",
        f"  -> {shown_entry(markets[MARKETPLACE])}",
    )
    after = dump_like(data, state.content)
    if state.content is None:
        return Change(SETTINGS, "settings", "create", "file is absent; " + reason, None, after, mode=0o600, detail=detail)
    kept = ("  every other key and value is kept, in order, with the file's own indent and line ends;"
            " a one-line object may be spread over lines, and the backup keeps the original")
    return Change(SETTINGS, "settings", "replace", reason, state.content, after, mode=state.mode, detail=(*detail, kept))


def build_plan(cfg_fd: int, args) -> list[Change]:
    if args.autoupdate_only:
        return [autoupdate_change(cfg_fd)]
    plugins = list_plugins()
    if args.core_rules_only:
        return [core_rules_change(read_target(cfg_fd, CORE_RULES_TARGET), plugins)]
    skill = pstack_skill_text(args.pstack_root, plugins)
    rule = rule_change(read_target(cfg_fd, "rules/pstack-models.md"), skill, model_setting_default())
    if args.rule_only:
        return [rule]
    proposal = None if args.personal is None else read_text_file(args.personal, "--personal ")
    return [
        rule,
        core_rules_change(read_target(cfg_fd, CORE_RULES_TARGET), plugins),
        personal_change(read_target(cfg_fd, "CLAUDE.md"), proposal),
        *superpowers_changes(plugins),
    ]


def read_settings(cfg_fd: int) -> bytes | None:
    """Follows a symlinked settings.json: it is only read here, and the CLI writes through the link."""
    try:
        fd = os.open(SETTINGS, os.O_RDONLY | os.O_NONBLOCK, dir_fd=cfg_fd)
    except FileNotFoundError:
        return None
    with opened(fd):
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        return read_fd(fd)


def enabled_value(settings: str, plugin_id: str) -> str:
    """Only this key is shown: settings.json can hold env values that must not reach the transcript."""
    try:
        with open(settings, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return "unset"
    plugins = data.get("enabledPlugins") if isinstance(data, dict) else None
    if not isinstance(plugins, dict) or plugin_id not in plugins:
        return "unset"
    return json.dumps(plugins[plugin_id])


def needs_backup(cfg_fd: int, c: Change) -> bool:
    return c.status in ("replace", "remove") or (c.status == "disable" and read_settings(cfg_fd) is not None)


def preflight(cfg: str, cfg_fd: int, todo: list[Change]) -> None:
    """Every dir apply writes into must be writable before the first write."""
    dirs = {"."}
    for c in todo:
        sub = os.path.dirname(c.target) if c.kind == "file" else ""
        if sub and os.access(sub, os.F_OK, dir_fd=cfg_fd):
            dirs.add(sub)
    if any(needs_backup(cfg_fd, c) for c in todo) and os.access(BACKUP_DIR, os.F_OK, dir_fd=cfg_fd):
        dirs.add(BACKUP_DIR)
    for d in sorted(dirs):
        if not os.access(d, os.W_OK | os.X_OK, dir_fd=cfg_fd):
            path = cfg if d == "." else os.path.join(cfg, d)
            raise SetupError(f"{path} is not writable; nothing was changed")


class Backups:
    """One stamp dir per apply, created on the first save. Each file is saved at most once per apply."""

    def __init__(self, cfg: str, cfg_fd: int, stack: contextlib.ExitStack):
        self.cfg = cfg
        self.cfg_fd = cfg_fd
        self.stack = stack
        self.stamp: str | None = None
        self.stamp_fd: int | None = None
        self.saved: dict[str, str] = {}

    def _stamp_dir(self) -> int:
        if self.stamp_fd is not None:
            return self.stamp_fd
        make_dir(self.cfg_fd, BACKUP_DIR, 0o700)
        base = self.stack.enter_context(opened(open_dir(self.cfg_fd, BACKUP_DIR)))
        stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        for n in range(1000):
            name = stamp if n == 0 else f"{stamp}-{n}"
            if make_dir(base, name, 0o700):
                self.stamp = name
                self.stamp_fd = self.stack.enter_context(opened(open_dir(base, name)))
                return self.stamp_fd
        raise SetupError("could not create a fresh backup dir")

    def save(self, rel: str, data: bytes) -> str:
        if rel in self.saved:
            return self.saved[rel]
        sub, name = os.path.split(rel)
        with contextlib.ExitStack() as local:
            dir_fd = self._stamp_dir()
            if sub:
                make_dir(dir_fd, sub, 0o700)
                dir_fd = local.enter_context(opened(open_dir(dir_fd, sub)))
            fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dir_fd)
            with os.fdopen(fd, "wb") as f:
                f.write(data)
        self.saved[rel] = os.path.join(self.cfg, BACKUP_DIR, self.stamp, rel)
        return self.saved[rel]


class Apply:
    """Applies changes in order and logs an Undo for each, so a failure can be rolled back."""

    def __init__(self, cfg: str, cfg_fd: int, stack: contextlib.ExitStack, write_mode: int | None = None):
        self.cfg = cfg
        self.cfg_fd = cfg_fd
        self.stack = stack
        self.write_mode = write_mode
        self.dirs = {"": cfg_fd}
        self.undo: list[Undo] = []
        self.backups = Backups(cfg, cfg_fd, stack)

    def _dir(self, sub: str) -> int:
        if sub not in self.dirs:
            if make_dir(self.cfg_fd, sub, 0o777):
                self.undo.append(Undo("rmdir", sub))
            self.dirs[sub] = self.stack.enter_context(opened(open_dir(self.cfg_fd, sub)))
        return self.dirs[sub]

    def file(self, c: Change) -> None:
        sub, name = os.path.split(c.target)
        dir_fd = self._dir(sub)
        if c.status == "remove":
            print(f"backed up {c.target} -> {self.backups.save(c.target, c.before.encode('utf-8'))}")
            os.unlink(name, dir_fd=dir_fd)
            self.undo.append(Undo("recreate", c.target, c.before, c.mode))
            print(f"removed {os.path.join(self.cfg, c.target)}")
            return
        if c.status == "replace":
            print(f"backed up {c.target} -> {self.backups.save(c.target, c.before.encode('utf-8'))}")
        mode = self.write_mode if self.write_mode is not None else c.mode if c.mode is not None else 0o644
        write_atomic(dir_fd, name, c.after.encode("utf-8"), mode)
        self.undo.append(Undo("restore", c.target, c.before, c.mode) if c.status == "replace" else Undo("unlink", c.target))
        print(f"wrote {os.path.join(self.cfg, c.target)}")

    def plugin(self, c: Change) -> None:
        data = read_settings(self.cfg_fd)
        if data is not None:
            print(f"backed up {SETTINGS} -> {self.backups.save(SETTINGS, data)}")
        settings = os.path.join(self.cfg, SETTINGS)
        before = enabled_value(settings, c.plugin_id)
        args = ["plugin", "disable", c.plugin_id, "--scope", "user"]
        # Logged before the CLI runs: an interrupt can land after the CLI changed settings.json.
        self.undo.append(Undo("enable", c.plugin_id))
        res = run_cli(args)
        if res.returncode != 0:
            raise cli_failure(args, res)
        print(f"disabled {c.plugin_id}")
        print(f'settings.json: enabledPlugins["{c.plugin_id}"]: {before} -> {enabled_value(settings, c.plugin_id)}')

    def rollback(self) -> list[str]:
        notes = []
        for u in reversed(self.undo):
            sub, name = os.path.split(u.target)
            try:
                if u.action in ("restore", "recreate"):
                    write_atomic(self.dirs[sub], name, u.content.encode("utf-8"), u.mode if u.mode is not None else 0o644)
                    notes.append(f"rolled back: restored {u.target}")
                elif u.action == "unlink":
                    os.unlink(name, dir_fd=self.dirs[sub])
                    notes.append(f"rolled back: removed {u.target}")
                elif u.action == "rmdir":
                    os.rmdir(u.target, dir_fd=self.cfg_fd)
                    notes.append(f"rolled back: removed {u.target}/")
                elif not user_disabled(u.target):
                    notes.append(f"rolled back: {u.target} was still enabled")
                else:
                    args = ["plugin", "enable", u.target, "--scope", "user"]
                    res = run_cli(args)
                    if res.returncode != 0:
                        raise cli_failure(args, res)
                    notes.append(f"rolled back: re-enabled {u.target}")
            except (OSError, SetupError) as e:
                notes.append(f"could not roll back {u.action} {u.target}: {describe(e)}")
        return notes


def user_disabled(plugin_id: str) -> bool:
    return any(p.get("id") == plugin_id and p.get("scope") == "user" and not p.get("enabled") for p in list_plugins())


def describe(e: BaseException) -> str:
    if isinstance(e, OSError) and e.strerror:
        return f"{e.filename}: {e.strerror}" if e.filename else e.strerror
    return str(e)


def cmd_plan(cfg: str, cfg_fd: int, args) -> int:
    changes = build_plan(cfg_fd, args)
    sys.stdout.write(render_plan(cfg, changes))
    return 2 if any(c.status in BLOCKING for c in changes) else 0


def cmd_apply(cfg: str, cfg_fd: int, args) -> int:
    changes = build_plan(cfg_fd, args)
    if digest(changes) != args.plan:
        print("state changed since the plan you approved; run plan again", file=sys.stderr)
        return 3
    refused = [c for c in changes if c.status in BLOCKING]
    if refused:
        for c in refused:
            print(f"refused: {c.target}: {c.reason}")
        print("nothing was applied; fix each refusal and run plan again")
        return 2
    todo = sorted((c for c in changes if c.status in ACTIONABLE), key=lambda c: c.kind == "plugin")
    if not todo:
        print("nothing to change")
        return 0
    preflight(cfg, cfg_fd, todo)
    with contextlib.ExitStack() as stack:
        run = Apply(cfg, cfg_fd, stack)
        try:
            for c in todo:
                if c.kind != "plugin":
                    run.file(c)
                else:
                    run.plugin(c)
        except BaseException as e:
            # A second Ctrl-C or kill must not cut the rollback short.
            old = {s: signal.signal(s, signal.SIG_IGN) for s in (signal.SIGINT, signal.SIGTERM)}
            try:
                for note in run.rollback():
                    print(note)
            finally:
                for s, handler in old.items():
                    signal.signal(s, handler)
            stamp = run.backups.stamp
            kept = f"; backups kept in {os.path.join(cfg, BACKUP_DIR, stamp)}" if stamp else ""
            if isinstance(e, (OSError, SetupError)):
                raise SetupError(f"apply failed: {describe(e)}; rolled back the changes listed above{kept}")
            sys.stdout.flush()
            print(f"setup-machine: interrupted; rolled back the changes listed above{kept}", file=sys.stderr)
            raise
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="setup_machine.py", description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    for name in ("plan", "apply"):
        p = sub.add_parser(name)
        p.add_argument("--personal", metavar="PATH", help="proposed personal CLAUDE.md")
        p.add_argument("--pstack-root", metavar="PATH", help="pstack plugin root (default: from `claude plugin list`)")
        p.add_argument("--rule-only", action="store_true", help="plan only the pstack rule")
        p.add_argument("--core-rules-only", action="store_true",
                       help=f"plan only {CORE_RULES_TARGET}, the core rules for a skills-only install")
        p.add_argument("--autoupdate-only", action="store_true",
                       help=f"plan only turning on auto-update for the {MARKETPLACE} marketplace in settings.json")
        if name == "apply":
            p.add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    if args.rule_only and args.personal is not None:
        parser.error("--personal has no effect with --rule-only")
    if args.autoupdate_only and (args.rule_only or args.personal is not None):
        parser.error("--autoupdate-only takes neither --rule-only nor --personal")
    if args.core_rules_only and (args.rule_only or args.autoupdate_only or args.personal is not None):
        parser.error("--core-rules-only takes none of --rule-only, --autoupdate-only, --personal")
    cfg = config_dir()
    signal.signal(signal.SIGTERM, raise_terminated)
    try:
        with opened(open_config_dir(cfg)) as cfg_fd:
            return cmd_plan(cfg, cfg_fd, args) if args.cmd == "plan" else cmd_apply(cfg, cfg_fd, args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"setup-machine: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"setup-machine: {describe(e)}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
