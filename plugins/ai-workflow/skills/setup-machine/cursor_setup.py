#!/usr/bin/env python3
"""Prepare Cursor for ai-workflow: one subagent file per stage from the model setting, plus the three dependencies.

Cursor reads user subagents from `$HOME/.cursor/agents/`. This script writes `ai-workflow-<stage>.md` there for every
dispatched stage, with `model: <model>[effort=<effort>]` from the model setting's `cursor` section (the model as is when
it already holds a `[...]` variant). Each file's body holds the marker line; a file of that name without it is never
replaced. The core rules need no file: the plugin's own sessionStart hook adds them to every session.

mattpocock-skills and diagram-design are installed by `git clone` into `$HOME/.cursor/plugins/local/<name>`, where the
editor loads local plugins. pstack is in Cursor's own marketplace, so it is a manual step in the editor. Install
commands come only from the fixed DEPENDENCIES table.

`plan` shows every change and each install command with its source, then a digest; it writes and installs nothing.
`apply --plan DIGEST` recomputes the plan and acts only if the digest still matches and nothing is refused. It writes
the stage files first, then runs the installs in order and stops at the first failure.
`check` exits 0 only when the installed ai-workflow copy matches this one, every stage file matches the model setting
and every dependency is found; otherwise it prints one line per problem and exits 1.
"""
from __future__ import annotations

import argparse
import contextlib
import dataclasses
import importlib.util
import json
import os
import re
import signal
import subprocess
import sys
from typing import Optional

SKILL = "ai-workflow:setup-machine"
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_ROOT = os.path.realpath(os.path.join(HERE, "..", ".."))
MANIFEST_REL = os.path.join(".cursor-plugin", "plugin.json")
SELF_NAME = "ai-workflow"
AGENTS_DIR = "agents"
LOCAL_REL = os.path.join("plugins", "local")
CACHE_REL = os.path.join("plugins", "cache")
MARKER = "<!-- ai-workflow:stage-agent -->"
VERSION_FORM = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.-]{1,40})?")
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f]")
THIRD_PARTY = "Include third-party Plugins, Skills, and other configs"
SEARCH_DEPTH = 6
INSTALL_TIMEOUT = 300
FIX = "fix it or move it aside, then run plan again"
ACTIONABLE = {"create", "replace", "install"}
BLOCKING = {"refuse", "needs-setting"}


def _load(name: str, path: str):
    if name in sys.modules:
        return sys.modules[name]
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


sm = _load("ai_workflow_setup_machine", os.path.join(HERE, "setup_machine.py"))
MAX_JSON_BYTES = sm.MAX_JSON_BYTES
ms = _load(sm.MODEL_SETTING_MODULE, os.path.join(HERE, "..", "model-setting", "model_setting.py"))
Change = sm.Change
SetupError = sm.SetupError


@dataclasses.dataclass(frozen=True)
class Dependency:
    name: str
    repo: str
    probe: str  # a skill folder holding SKILL.md that only this dependency ships
    route: str  # "clone" or "marketplace"

    @property
    def source_url(self) -> str:
        return f"https://github.com/{self.repo}"

    def commands(self, home: str) -> list:
        if self.route != "clone":
            return []
        return [["git", "clone", "--depth", "1", f"{self.source_url}.git", os.path.join(home, LOCAL_REL, self.name)]]


# OWASP A08: the only source of install commands. Nothing read from user text, a file or a CLI reaches an argv.
DEPENDENCIES = (
    Dependency("mattpocock-skills", "mattpocock/skills", "grill-with-docs", "clone"),
    Dependency("pstack", "cursor/plugins", "poteto-mode", "marketplace"),
    Dependency("diagram-design", "cathrynlavery/diagram-design", "diagram-design", "clone"),
)
MARKETPLACE_STEP = ("not found; install it in the Cursor editor from Cursor's own marketplace "
                    "(Settings, Plugins, search pstack), then run plan again")


def show_value(value) -> str:
    if isinstance(value, (str, int, float, bool)) or value is None:
        return json.dumps(value)
    return f"<{type(value).__name__}>"


def show_stderr(raw: bytes) -> str:
    text = " / ".join(line.strip() for line in raw.decode("utf-8", "replace").splitlines() if line.strip())
    text = CONTROL.sub("?", text)
    return text[:500] + ("..." if len(text) > 500 else "")


def cursor_home() -> str:
    # Cursor builds every user path from the home directory (checks-cursor.md row 0); it has no config-dir variable.
    return os.path.realpath(os.path.join(os.path.expanduser("~"), ".cursor"))


def read_json(path: str, label: str):
    """Parsed JSON, or raises SetupError. A symlinked or oversized file is refused."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        raise
    except OSError as e:
        raise SetupError(f"cannot read {label} {path}: {e.strerror}")
    with os.fdopen(fd, "rb") as f:
        raw = f.read(MAX_JSON_BYTES + 1)
    if len(raw) > MAX_JSON_BYTES:
        raise SetupError(f"{label} {path} is larger than {MAX_JSON_BYTES} bytes")
    try:
        return json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, ValueError, RecursionError):
        raise SetupError(f"{label} {path} is not valid JSON")


def manifest_version(root: str, label: str) -> str:
    path = os.path.join(root, MANIFEST_REL)
    data = read_json(path, label)
    version = data.get("version") if isinstance(data, dict) else None
    if not isinstance(version, str) or not VERSION_FORM.fullmatch(version):
        raise SetupError(f"{label} {path} has no valid version (got {show_value(version)})")
    return version


def plugin_version() -> str:
    """This copy's version. PLUGIN_ROOT is two folders up, which is the plugin only in a plugin install: in a
    skills-only install it is some other folder, whose plugin.json (if any) belongs to something else."""
    path = os.path.join(PLUGIN_ROOT, MANIFEST_REL)
    try:
        data = read_json(path, "the Cursor manifest")
    except FileNotFoundError:
        raise SetupError(f"the Cursor manifest {path} is missing; install the plugin as the README's On Cursor section says")
    if not isinstance(data, dict) or data.get("name") != "ai-workflow":
        raise SetupError(f"{path} is not ai-workflow's Cursor manifest, so this setup-machine is not running from a"
                         " Cursor plugin install (a skills-only install has none); install the plugin as the"
                         " README's On Cursor section says")
    return manifest_version(PLUGIN_ROOT, "the Cursor manifest")


def local_problem(home: str, name: str) -> Optional[str]:
    """Why Cursor would skip plugins/local/<name>, or None. Cursor accepts a symlink there only when its target is
    inside plugins/local (checks-cursor row 1), so a link out of it is a plugin Cursor never loads."""
    path = os.path.join(home, LOCAL_REL, name)
    if not os.path.islink(path):
        return None
    local = os.path.realpath(os.path.join(home, LOCAL_REL))
    target = os.path.realpath(path)
    if target == local or not target.startswith(local + os.sep):
        return (f"is a symlink to {show_value(target)}, outside {LOCAL_REL}, which Cursor ignores; "
                "replace it with a copy as the README's On Cursor section says")
    return None


def self_change(home: str, version: str) -> Change:
    """The copy Cursor's editor loads, at plugins/local/ai-workflow. plan and check both read it here."""
    target = os.path.join(LOCAL_REL, SELF_NAME)
    path = os.path.join(home, target)
    problem = local_problem(home, SELF_NAME)
    if problem:
        return Change(target, "plugin", "refuse", problem, plugin_id=SELF_NAME)
    try:
        installed = manifest_version(path, "the installed manifest")
    except FileNotFoundError:
        return Change(target, "plugin", "refuse", "not installed for Cursor; copy it there as the README's "
                      "On Cursor section says, then run plan again", plugin_id=SELF_NAME)
    except SetupError as e:
        return Change(target, "plugin", "refuse", f"{e}; {FIX}", plugin_id=SELF_NAME)
    if installed != version:
        return Change(target, "plugin", "refuse", f"is v{installed} but this setup is v{version} (from {PLUGIN_ROOT}); "
                      "update the copy as the README's On Cursor section says, then run plan again", plugin_id=SELF_NAME)
    return Change(target, "plugin", "unchanged", f"v{installed} installed", plugin_id=SELF_NAME)


def stage_variant(choice) -> str:
    return choice.model if "[" in choice.model else f"{choice.model}[effort={choice.effort}]"


def render_agent(stage: str, choice) -> str:
    return (
        "---\n"
        f"name: ai-workflow-{stage}\n"
        f"description: The ai-workflow {stage} stage. Use only when an ai-workflow orchestrator dispatches a brief "
        f"that starts with [ai-workflow stage: {stage}, never for other work.\n"
        f"model: {stage_variant(choice)}\n"
        "---\n"
        f"{MARKER}\n"
        "<!-- Written by the ai-workflow:setup-machine skill from your model setting. Change the setting with the "
        "ai-workflow:model-setting skill, not this file. -->\n"
        "\n"
        "You run one ai-workflow stage. Your task prompt is its brief, which starts with the stage marker. Follow the "
        "brief exactly under the ai-workflow core rules. Never orchestrate, and never start another stage.\n"
    )


def desired_agents() -> Optional[dict]:
    """stage -> file text, or None when the model setting has no usable cursor section."""
    try:
        section = ms.load_section("cursor")
    except ms.Invalid:
        return None
    return {stage: render_agent(stage, section.resolve(stage)) for stage in ms.STAGES}


def agent_target(stage: str) -> str:
    return os.path.join(AGENTS_DIR, f"ai-workflow-{stage}.md")


def agent_change(home_fd: int, stage: str, after: str) -> Change:
    target = agent_target(stage)
    state = sm.read_target(home_fd, target)
    if state.problem:
        return Change(target, "file", "refuse", f"{state.problem}; {FIX}")
    if state.content is None:
        return Change(target, "file", "create", "absent; written from the model setting", None, after)
    if MARKER not in state.content.splitlines():
        return Change(target, "file", "refuse", f"exists without the ai-workflow marker, so it is not ours; {FIX}")
    if state.content == after:
        return Change(target, "file", "unchanged", "matches the model setting")
    return Change(target, "file", "replace", "differs from the model setting", state.content, after, mode=state.mode)


def has_skill(root: str, probe: str) -> bool:
    """A `<probe>/SKILL.md` within SEARCH_DEPTH levels of root. Symlinked folders are not followed."""
    if not os.path.isdir(root):
        return False
    base = root.rstrip(os.sep).count(os.sep)
    for dirpath, dirnames, filenames in os.walk(root):
        if os.path.basename(dirpath) == probe and "SKILL.md" in filenames:
            return True
        if dirpath.count(os.sep) - base >= SEARCH_DEPTH:
            dirnames[:] = []
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d != "node_modules"]
    return False


def dependency_roots(home: str, dep: Dependency) -> list:
    """Where Cursor would load the dependency from: the local plugin folder, a complete marketplace cache entry, and
    the user skills folders. The cache layout is plugins/cache/<marketplace>/<plugin>/<version>/ (checks-cursor 14).
    The local folder counts only for a clone dependency, whose repo root holds a manifest Cursor reads, and only when
    Cursor would not skip it as a symlink out of plugins/local. pstack's folder has no such manifest (row 14)."""
    roots = []
    if dep.route == "clone" and not local_problem(home, dep.name):
        roots.append(os.path.join(home, LOCAL_REL, dep.name))
    cache = os.path.join(home, CACHE_REL)
    with contextlib.suppress(OSError):
        for market in sorted(os.listdir(cache)):
            plugin_dir = os.path.join(cache, market, dep.name)
            with contextlib.suppress(OSError):
                for version in sorted(os.listdir(plugin_dir)):
                    if os.path.isfile(os.path.join(plugin_dir, version, ".cache-complete")):
                        roots.append(os.path.join(plugin_dir, version))
    # The user's home, not dirname(home): home is realpath'd, and ~/.cursor may be a symlink into a dotfiles folder.
    roots += [os.path.join(os.path.expanduser("~"), ".agents", "skills"), os.path.join(home, "skills")]
    return roots


def dependency_found(home: str, dep: Dependency) -> bool:
    return any(has_skill(r, dep.probe) for r in dependency_roots(home, dep))


def dependency_change(home: str, dep: Dependency) -> Change:
    if dependency_found(home, dep):
        return Change(dep.name, "plugin", "unchanged", "found", plugin_id=dep.name)
    if dep.route == "marketplace":
        return Change(dep.name, "plugin", "manual", MARKETPLACE_STEP, plugin_id=dep.name)
    target = os.path.join(home, LOCAL_REL, dep.name)
    problem = local_problem(home, dep.name)
    if problem:
        return Change(dep.name, "plugin", "refuse", f"{target} {problem}", plugin_id=dep.name)
    if os.path.lexists(target):
        return Change(dep.name, "plugin", "refuse", f"{target} exists but holds no {dep.probe} skill; {FIX}",
                      plugin_id=dep.name)
    return Change(dep.name, "plugin", "install", "not found", after=json.dumps(dep.commands(home)), plugin_id=dep.name)


def claude_code_copies() -> list:
    """Ids of ai-workflow and its three dependencies that Claude Code has enabled. Cursor loads those too while its
    third-party setting is on (checks-cursor 3b), which this script can't read, so they are a note, never "found".
    Unreadable or odd files give no note; they never block."""
    path = os.path.join(os.path.expanduser("~"), ".claude", "settings.json")
    try:
        data = read_json(path, "Claude Code's settings")
    except (FileNotFoundError, SetupError):
        return []
    enabled = data.get("enabledPlugins") if isinstance(data, dict) else None
    if not isinstance(enabled, dict):
        return []
    prefixes = tuple(f"{name}@" for name in (SELF_NAME, *(d.name for d in DEPENDENCIES)))
    return sorted(k for k, v in enabled.items() if isinstance(k, str) and k.startswith(prefixes) and v is True)


def note_lines() -> list:
    copies = claude_code_copies()
    if not copies:
        return []
    shown = ", ".join(show_value(c) for c in copies)
    return [f"[note] Claude Code has {shown} enabled. Cursor also loads Claude Code's enabled plugins while "
            f"\"{THIRD_PARTY}\" is on in Cursor's settings, so it would load a second copy of each one installed "
            "here. Turn that setting off, or accept both"]


def open_home(home: str) -> Optional[int]:
    try:
        return os.open(home, os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise SetupError(f"cannot open the Cursor home {home}: {e.strerror}")


def build_plan(home: str, home_fd: Optional[int]) -> list:
    if home_fd is None:
        return [Change(".cursor", "file", "refuse",
                       f"the Cursor home {home} is absent: Cursor has not run on this machine; start it once, then run plan again")]
    changes = [self_change(home, plugin_version())]
    agents = desired_agents()
    if agents is None:
        changes.append(Change(AGENTS_DIR, "file", "needs-setting",
                              "no usable cursor model setting; run the ai-workflow:model-setting skill first"))
    else:
        changes += [agent_change(home_fd, stage, text) for stage, text in agents.items()]
    return changes + [dependency_change(home, d) for d in DEPENDENCIES]


def render_plan(home: str, changes: list) -> str:
    out = [f"cursor home: {home}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if c.status in ("create", "replace"):
            out.append(sm.unified(c.target, c.before, c.after).rstrip("\n"))
        elif c.status in ("install", "manual"):
            dep = next(d for d in DEPENDENCIES if d.name == c.plugin_id)
            out.append(f"  source: {dep.source_url}")
            out.extend(f"  will run: {' '.join(argv)}" for argv in json.loads(c.after or "[]"))
    out.extend(note_lines())
    if not any(c.status in ACTIONABLE | BLOCKING | {"manual"} for c in changes):
        out.append("nothing to change")
    out.append(f"plan digest: {sm.digest(changes, ACTIONABLE)}")
    return "\n".join(out) + "\n"


def cmd_plan(home: str, home_fd: Optional[int], args) -> int:
    changes = build_plan(home, home_fd)
    sys.stdout.write(render_plan(home, changes))
    return 2 if any(c.status in BLOCKING for c in changes) else 0


def write_agents(home: str, home_fd: int, todo: list) -> None:
    with contextlib.ExitStack() as stack:
        run = sm.Apply(home, home_fd, stack)
        try:
            for c in todo:
                run.file(c)
        except BaseException as e:
            for note in run.rollback():
                print(note)
            if isinstance(e, (OSError, SetupError)):
                raise SetupError(f"writing the stage files failed: {sm.describe(e)}; nothing was installed")
            raise


def run_installs(commands: list) -> None:
    # No prompt can wait on a person: git and ssh fail instead of asking for a login or a host key.
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_SSH_COMMAND="ssh -o BatchMode=yes")
    for n, argv in enumerate(commands):
        shown = " ".join(argv)
        try:
            res = subprocess.run(argv, capture_output=True, timeout=INSTALL_TIMEOUT, env=env, stdin=subprocess.DEVNULL)
            failure = None if res.returncode == 0 else f"exited {res.returncode}: {show_stderr(res.stderr)}"
        except FileNotFoundError:
            failure = f"`{argv[0]}` is not on PATH"
        except subprocess.TimeoutExpired:
            failure = f"timed out after {INSTALL_TIMEOUT}s"
        if failure is None:
            print(f"ran: {shown}")
            continue
        not_run = "; ".join(" ".join(a) for a in commands[n + 1:]) or "none"
        raise SetupError(
            f"`{shown}` failed ({failure}). Commands that ran before it stay done; installs cannot be rolled back. "
            f"Not run: {not_run}. The stage files are written. Fix the cause, then run plan again"
        )


def cmd_apply(home: str, home_fd: Optional[int], args) -> int:
    changes = build_plan(home, home_fd)
    if sm.digest(changes, ACTIONABLE) != args.plan:
        print("state changed since the plan you approved; run plan again", file=sys.stderr)
        return 3
    refused = [c for c in changes if c.status in BLOCKING]
    if refused:
        for c in refused:
            print(f"refused: {c.target}: {c.reason}")
        print("nothing was applied; fix each refusal and run plan again")
        return 2
    todo = [c for c in changes if c.status in ACTIONABLE]
    files = [c for c in todo if c.kind == "file"]
    if files:
        write_agents(home, home_fd, files)
    run_installs([argv for c in todo if c.status == "install" for argv in json.loads(c.after)])
    for c in changes:
        if c.status == "manual":
            print(f"still to do by hand: {c.target}: {c.reason}")
    if not todo:
        print("nothing to change")
    return 0


def check_problems(home: str, home_fd: Optional[int]) -> list:
    if home_fd is None:
        return [f"[missing] the Cursor home {home} is absent; start Cursor once"]
    problems = []
    me = self_change(home, plugin_version())
    if me.status != "unchanged":
        problems.append(f"[refuse] {me.target}: {me.reason}")
    agents = desired_agents()
    if agents is None:
        problems.append("[missing] model setting: no usable cursor section; run the ai-workflow:model-setting skill")
    else:
        for stage, text in agents.items():
            c = agent_change(home_fd, stage, text)
            if c.status == "create":
                problems.append(f"[missing] {c.target}: not written")
            elif c.status != "unchanged":
                problems.append(f"[{'stale' if c.status == 'replace' else c.status}] {c.target}: {c.reason}")
    for dep in DEPENDENCIES:
        if not dependency_found(home, dep):
            problem = local_problem(home, dep.name) if dep.route == "clone" else None
            why = f"not found; {LOCAL_REL}/{dep.name} {problem}" if problem else "not found"
            problems.append(f"[missing] {dep.name}: {why}")
    return problems


def cmd_check(home: str, home_fd: Optional[int], args) -> int:
    problems = check_problems(home, home_fd)
    for p in problems:
        print(f"{p}; run the {SKILL} skill")
    for note in note_lines():
        print(note)
    if problems:
        return 1
    print("ready: ai-workflow installed, stage files match the model setting, dependencies found")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="cursor_setup.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plan")
    sub.add_parser("check")
    sub.add_parser("apply").add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    commands = {"plan": cmd_plan, "apply": cmd_apply, "check": cmd_check}
    signal.signal(signal.SIGTERM, sm.raise_terminated)
    home = cursor_home()
    try:
        home_fd = open_home(home)
        with contextlib.ExitStack() as stack:
            if home_fd is not None:
                stack.enter_context(sm.opened(home_fd))
            return commands[args.cmd](home, home_fd, args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"cursor_setup: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"cursor_setup: {sm.describe(e)}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except sm.Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
