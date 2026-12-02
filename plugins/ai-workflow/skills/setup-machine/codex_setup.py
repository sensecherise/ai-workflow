#!/usr/bin/env python3
"""Prepare Codex for ai-workflow: the core rules block in the user AGENTS.md, plus the three dependency plugins.

The block lives in `${CODEX_HOME:-$HOME/.codex}/AGENTS.md` between
`<!-- ai-workflow:core-rules v<version> begin -->` and `<!-- ai-workflow:core-rules end -->`; text outside it is
never changed. Install commands come only from the fixed DEPENDENCIES table.

`plan` shows every change, each install command with its source, and a digest; it writes and installs nothing.
`apply --plan DIGEST` recomputes the plan and acts only if the digest still matches and nothing is refused. It writes
the block first, then runs the installs in order and stops at the first failure.
`check` exits 0 only when every dependency is installed and enabled and the block's version equals the installed
ai-workflow version; otherwise it prints one line per problem and exits 1.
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
AGENTS = "AGENTS.md"
HERE = os.path.dirname(os.path.abspath(__file__))
CORE_RULES = os.path.join(HERE, "..", "..", "rules", "core.md")
MANIFEST = os.path.join(HERE, "..", "..", ".codex-plugin", "plugin.json")
BEGIN = re.compile(r"<!-- ai-workflow:core-rules v(\S+) begin -->")
END = "<!-- ai-workflow:core-rules end -->"
VERSION_FORM = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.-]{1,40})?")
# The one ai-workflow entry the workflow reads, as harness/codex.md names it. Other ai-workflow@* entries are
# ignored while disabled and refused while enabled, since Codex would then load two copies of the skills.
SELF_ID = "ai-workflow@ai-workflow"
SELF_PREFIX = "ai-workflow@"
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f]")
CLI_TIMEOUT = 60
INSTALL_TIMEOUT = 300
FIX = "fix it or move it aside, then run plan again"
ACTIONABLE = {"create", "replace", "install"}
BLOCKING = {"refuse"}


def _load_setup_machine():
    name = "ai_workflow_setup_machine"
    if name in sys.modules:
        return sys.modules[name]
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, "setup_machine.py"))
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


sm = _load_setup_machine()
Change = sm.Change
SetupError = sm.SetupError


@dataclasses.dataclass(frozen=True)
class Dependency:
    plugin_id: str
    marketplace_source: str

    @property
    def marketplace(self) -> str:
        return self.plugin_id.split("@", 1)[1]

    @property
    def source_url(self) -> str:
        return f"https://github.com/{self.marketplace_source}"

    def commands(self, marketplace_known: bool) -> list:
        add_marketplace = [] if marketplace_known else [["codex", "plugin", "marketplace", "add", self.marketplace_source]]
        return add_marketplace + [["codex", "plugin", "add", self.plugin_id]]


# OWASP A08: the only source of install commands. Nothing read from user text, a file or the CLI reaches an argv.
DEPENDENCIES = (
    Dependency("mattpocock-skills@mattpocock", "mattpocock/skills"),
    Dependency("pstack@cursor-plugins", "cursor/plugins"),
    Dependency("diagram-design@diagram-design", "cathrynlavery/diagram-design"),
)


def show_value(value) -> str:
    """A value read from Codex or AGENTS.md, escaped. Anything but a scalar is named by its type, never dumped."""
    if isinstance(value, (str, int, float, bool)) or value is None:
        return json.dumps(value)
    return f"<{type(value).__name__}>"


def show_stderr(raw: bytes) -> str:
    """codex's stderr on one line, with control characters (terminal escapes, a forged second line) replaced."""
    text = " / ".join(line.strip() for line in raw.decode("utf-8", "replace").splitlines() if line.strip())
    text = CONTROL.sub("?", text)
    return text[:500] + ("..." if len(text) > 500 else "")


def show_version(version: str) -> str:
    """A version read from AGENTS.md is shown escaped unless it has the plain release form."""
    return f"v{version}" if VERSION_FORM.fullmatch(version) else f"v{show_value(version)}"


def codex_home() -> str:
    raw = os.environ.get("CODEX_HOME") or os.path.join(os.path.expanduser("~"), ".codex")
    return os.path.realpath(raw)


def plugin_version() -> str:
    try:
        with open(MANIFEST, "rb") as f:
            data = json.loads(f.read().decode("utf-8"))
    except OSError as e:
        raise SetupError(f"cannot read the Codex manifest {MANIFEST}: {e.strerror}; it is read only from a Codex plugin"
                         " install (a skills-only install has none), as the README's On Codex section says")
    except ValueError:
        raise SetupError(f"the Codex manifest {MANIFEST} is not valid JSON")
    if not isinstance(data, dict) or data.get("name") != "ai-workflow":
        raise SetupError(f"{MANIFEST} is not ai-workflow's Codex manifest, so this setup-machine is not running from a"
                         " Codex plugin install (a skills-only install has none); install the plugin as the"
                         " README's On Codex section says")
    version = data.get("version")
    if not isinstance(version, str) or not VERSION_FORM.fullmatch(version):
        raise SetupError(f"the Codex manifest {MANIFEST} has no valid version (got {show_value(version)})")
    return version


def core_rules() -> str:
    text = sm.read_text_file(CORE_RULES, "the core rules ")
    if not text.endswith("\n"):
        text += "\n"
    if any(BEGIN.fullmatch(line.strip()) or line.strip() == END for line in text.splitlines()):
        raise SetupError(f"{CORE_RULES} holds a core-rules marker line, so the block could not be found again")
    return text


def render_block(version: str, rules: str) -> str:
    return f"<!-- ai-workflow:core-rules v{version} begin -->\n{rules}{END}\n"


@dataclasses.dataclass(frozen=True)
class Block:
    """Where the marked block sits in AGENTS.md, as line indexes into splitlines(keepends=True)."""
    begin: int
    end: int
    version: str


def find_block(text: str) -> tuple:
    """(Block or None, problem or None). Two begins, a begin without an end, or an end without a begin is a problem."""
    lines = text.splitlines()
    # Whitespace around a marker is ignored, so a hand-edited marker is still found and never gets a second block.
    begins = [i for i, line in enumerate(lines) if BEGIN.fullmatch(line.strip())]
    ends = [i for i, line in enumerate(lines) if line.strip() == END]
    if not begins and not ends:
        return None, None
    if len(begins) > 1 or len(ends) > 1:
        return None, "holds more than one ai-workflow core-rules marker of a kind"
    if not ends:
        return None, "has an ai-workflow core-rules begin marker with no end marker"
    if not begins:
        return None, "has an ai-workflow core-rules end marker with no begin marker"
    if ends[0] < begins[0]:
        return None, "has the ai-workflow core-rules end marker before its begin marker"
    return Block(begins[0], ends[0], BEGIN.fullmatch(lines[begins[0]].strip()).group(1)), None


def agents_change(home_fd: Optional[int], block: str) -> Change:
    if home_fd is None:
        return Change(AGENTS, "file", "refuse", "the Codex home folder is absent: Codex has not run on this machine; start codex once, then run plan again")
    state = sm.read_target(home_fd, AGENTS)
    if state.problem:
        return Change(AGENTS, "file", "refuse", f"{state.problem}; {FIX}")
    if state.content is None:
        return Change(AGENTS, "file", "create", "file is absent; created with the core rules block", None, block)
    found, problem = find_block(state.content)
    if problem:
        return Change(AGENTS, "file", "refuse", f"{problem}; {FIX}")
    if found is None:
        sep = "\n" if state.content.endswith("\n") or not state.content else "\n\n"
        after = (state.content + sep if state.content else "") + block
        return Change(AGENTS, "file", "replace", "no core rules block; appended after your text, which is kept as is",
                      state.content, after, mode=state.mode)
    lines = state.content.splitlines(keepends=True)
    after = "".join(lines[:found.begin]) + block + "".join(lines[found.end + 1:])
    if after == state.content:
        return Change(AGENTS, "file", "unchanged", "core rules block is up to date")
    return Change(AGENTS, "file", "replace", f"core rules block {show_version(found.version)} differs; replaced between its markers",
                  state.content, after, mode=state.mode)


def run_cli(args: list, timeout: int = CLI_TIMEOUT) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(["codex", *args], capture_output=True, timeout=timeout)
    except FileNotFoundError:
        raise SetupError("the `codex` CLI is not on PATH; install Codex, then run this again")
    except subprocess.TimeoutExpired:
        raise SetupError(f"`codex {' '.join(args)}` timed out after {timeout}s")


def cli_json(args: list):
    res = run_cli(args)
    shown = f"`codex {' '.join(args)}`"
    if res.returncode != 0:
        raise SetupError(f"{shown} failed: {show_stderr(res.stderr)}")
    try:
        return json.loads(res.stdout.decode("utf-8"))
    except (UnicodeDecodeError, ValueError, RecursionError):
        raise SetupError(f"{shown} did not print JSON this script can read")


def installed_plugins() -> dict:
    """pluginId -> entry for every installed plugin."""
    data = cli_json(["plugin", "list", "--json"])
    if not isinstance(data, dict) or not isinstance(data.get("installed"), list):
        raise SetupError('`codex plugin list --json` did not print an object with an "installed" list')
    entries = [p for p in data["installed"] if isinstance(p, dict) and isinstance(p.get("pluginId"), str)]
    ids = [p["pluginId"] for p in entries]
    twice = sorted({i for i in ids if ids.count(i) > 1})
    if twice:
        raise SetupError(f"`codex plugin list --json` lists {', '.join(show_value(i) for i in twice)} more than once; "
                         "remove it with `codex plugin remove <id>` and install it again")
    return {p["pluginId"]: p for p in entries}


def self_change(installed: dict) -> Change:
    """The ai-workflow entry itself. plan and check both read it here, so they never disagree about it."""
    entry = installed.get(SELF_ID)
    others = sorted(pid for pid, p in installed.items()
                    if pid != SELF_ID and pid.startswith(SELF_PREFIX) and p.get("enabled") is True)
    if entry is None:
        reason = "not installed in Codex; install it as the README's On Codex section says, then run plan again"
    elif entry.get("enabled") is not True:
        reason = "installed but disabled; enable it in Codex, then run plan again"
    elif others:
        shown = ", ".join(show_value(o) for o in others)
        reason = (f"{shown} is enabled too, so Codex loads two copies of ai-workflow; "
                  "remove it with `codex plugin remove <id>`, then run plan again")
    else:
        return Change(SELF_ID, "plugin", "unchanged", "installed and enabled", plugin_id=SELF_ID)
    return Change(SELF_ID, "plugin", "refuse", reason, plugin_id=SELF_ID)


def known_marketplaces() -> set:
    # Codex 0.156.1 prints {"marketplaces": [{"name": ..., "root": ..., ...}]}; any other shape is refused, not guessed.
    data = cli_json(["plugin", "marketplace", "list", "--json"])
    data = data.get("marketplaces") if isinstance(data, dict) else None
    if not isinstance(data, list) or not all(isinstance(m, dict) and isinstance(m.get("name"), str) for m in data):
        raise SetupError("`codex plugin marketplace list --json` printed a shape this script does not know; "
                         "it expects {\"marketplaces\": [{\"name\": ...}]}")
    return {m["name"] for m in data}


def dependency_change(dep: Dependency, installed: dict, marketplaces: set) -> Change:
    entry = installed.get(dep.plugin_id)
    if entry is not None and entry.get("enabled") is True:
        return Change(dep.plugin_id, "plugin", "unchanged", "installed and enabled", plugin_id=dep.plugin_id)
    if entry is not None:
        return Change(dep.plugin_id, "plugin", "refuse",
                      "installed but disabled; enable it in Codex, then run plan again", plugin_id=dep.plugin_id)
    commands = dep.commands(dep.marketplace in marketplaces)
    reason = "not installed"
    if dep.marketplace in marketplaces:
        reason += f"; marketplace {dep.marketplace} is already configured, so it is not added again"
    return Change(dep.plugin_id, "plugin", "install", reason, after=json.dumps(commands), plugin_id=dep.plugin_id)


def open_home(home: str) -> Optional[int]:
    try:
        return os.open(home, os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise SetupError(f"cannot open the Codex home {home}: {e.strerror}")


def build_plan(home_fd: Optional[int]) -> list:
    block = render_block(plugin_version(), core_rules())
    installed = installed_plugins()
    missing = [d for d in DEPENDENCIES if d.plugin_id not in installed]
    marketplaces = known_marketplaces() if missing else set()
    return [self_change(installed), agents_change(home_fd, block),
            *(dependency_change(d, installed, marketplaces) for d in DEPENDENCIES)]


def render_plan(home: str, changes: list) -> str:
    out = [f"codex home: {home}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if c.status in ("create", "replace"):
            out.append(sm.unified(c.target, c.before, c.after).rstrip("\n"))
        elif c.status == "install":
            dep = next(d for d in DEPENDENCIES if d.plugin_id == c.plugin_id)
            out.append(f"  source: {dep.source_url}")
            out.extend(f"  will run: {' '.join(argv)}" for argv in json.loads(c.after))
    if not any(c.status in ACTIONABLE | BLOCKING for c in changes):
        out.append("nothing to change")
    out.append(f"plan digest: {sm.digest(changes, ACTIONABLE)}")
    return "\n".join(out) + "\n"


def cmd_plan(home: str, home_fd: Optional[int], args) -> int:
    changes = build_plan(home_fd)
    sys.stdout.write(render_plan(home, changes))
    return 2 if any(c.status in BLOCKING for c in changes) else 0


def write_agents(home: str, home_fd: int, c: Change) -> None:
    with contextlib.ExitStack() as stack:
        run = sm.Apply(home, home_fd, stack)
        try:
            run.file(c)
        except BaseException as e:
            for note in run.rollback():
                print(note)
            if isinstance(e, (OSError, SetupError)):
                raise SetupError(f"writing {AGENTS} failed: {sm.describe(e)}; nothing was installed")
            raise


def run_installs(commands: list) -> None:
    for n, argv in enumerate(commands):
        shown = " ".join(argv)
        try:
            res = subprocess.run(argv, capture_output=True, timeout=INSTALL_TIMEOUT)
            failure = None if res.returncode == 0 else f"exited {res.returncode}: {show_stderr(res.stderr)}"
        except FileNotFoundError:
            failure = "the `codex` CLI is not on PATH"
        except subprocess.TimeoutExpired:
            failure = f"timed out after {INSTALL_TIMEOUT}s"
        if failure is None:
            print(f"ran: {shown}")
            continue
        not_run = "; ".join(" ".join(a) for a in commands[n + 1:]) or "none"
        raise SetupError(
            f"`{shown}` failed ({failure}). Commands that ran before it stay done; installs cannot be rolled back. "
            f"Not run: {not_run}. The {AGENTS} block is written. Fix the cause, then run plan again"
        )


def cmd_apply(home: str, home_fd: Optional[int], args) -> int:
    changes = build_plan(home_fd)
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
    if not todo:
        print("nothing to change")
        return 0
    for c in todo:
        if c.kind == "file":
            write_agents(home, home_fd, c)
    run_installs([argv for c in todo if c.status == "install" for argv in json.loads(c.after)])
    return 0


def check_problems(home: str, home_fd: Optional[int]) -> list:
    problems = []
    try:
        installed = installed_plugins()
    except SetupError as e:
        return [f"[codex] {e}"]
    for dep in DEPENDENCIES:
        entry = installed.get(dep.plugin_id)
        if entry is None:
            problems.append(f"[missing] {dep.plugin_id}: not installed")
        elif entry.get("enabled") is not True:
            problems.append(f"[disabled] {dep.plugin_id}: installed but disabled; enable it in Codex")
    me = self_change(installed)
    if me.status != "unchanged":
        raw = installed.get(SELF_ID)
        label = "missing" if raw is None else "disabled" if raw.get("enabled") is not True else "refuse"
        problems.append(f"[{label}] {SELF_ID}: {me.reason}")
    entry = installed.get(SELF_ID) if me.status == "unchanged" else None
    if home_fd is None:
        problems.append(f"[missing] {AGENTS}: the Codex home {home} is absent; start codex once")
        return problems
    state = sm.read_target(home_fd, AGENTS)
    found, problem = (None, state.problem) if state.problem else find_block(state.content or "")
    if problem:
        problems.append(f"[refuse] {AGENTS}: {problem}")
    elif found is None:
        problems.append(f"[missing] {AGENTS}: no ai-workflow core rules block")
    elif entry is not None and entry.get("version") != found.version:
        problems.append(f"[stale] {AGENTS}: core rules block is {show_version(found.version)}; "
                        f"installed {SELF_ID} is {show_value(entry.get('version'))}")
    return problems


def cmd_check(home: str, home_fd: Optional[int], args) -> int:
    problems = check_problems(home, home_fd)
    for p in problems:
        print(f"{p}; run the {SKILL} skill")
    if problems:
        return 1
    print("ready: dependencies installed and enabled, core rules block matches the installed ai-workflow")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="codex_setup.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plan")
    sub.add_parser("check")
    sub.add_parser("apply").add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    commands = {"plan": cmd_plan, "apply": cmd_apply, "check": cmd_check}
    signal.signal(signal.SIGTERM, sm.raise_terminated)
    home = codex_home()
    try:
        home_fd = open_home(home)
        with contextlib.ExitStack() as stack:
            if home_fd is not None:
                stack.enter_context(sm.opened(home_fd))
            return commands[args.cmd](home, home_fd, args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"codex_setup: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"codex_setup: {sm.describe(e)}", file=sys.stderr)
        return 1
    except RecursionError:
        sys.stdout.flush()
        print("codex_setup: input nested too deeply to read", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except sm.Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
