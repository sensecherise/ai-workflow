#!/usr/bin/env python3
"""Prepare Pi (the `pi` coding agent) for ai-workflow: the core rules block in Pi's user AGENTS.md, plus the three
dependencies.

Pi's agent folder is `$PI_CODING_AGENT_DIR`, else `~/.pi/agent` (checks-pi.md rows 1, 2). This script manages, under it:
- A marked block in `AGENTS.md`, between `<!-- ai-workflow:core-rules v<version> begin -->` and
  `<!-- ai-workflow:core-rules end -->`, which Pi loads into every session in every folder (checks-pi.md row 3). Text outside the
  block is never changed.
- mattpocock-skills, pstack and diagram-design. Pi packages can't declare other Pi packages as dependencies, and none
  of the three ships a Pi manifest (checks-pi.md rows 6, 7). So each missing one is cloned from the fixed DEPENDENCIES table into
  `ai-workflow-deps/<name>`, and its skill folders are added to the `skills` list of `settings.json`, the documented
  way to load skills from another folder (row 2). Existing settings are kept; our paths are only ever added.
ai-workflow itself is a Pi package (the repo's root `package.json`), installed with `pi install`. This script never
installs it: `plan` refuses until `pi list` shows exactly one copy, at this script's version.
No stage subagent files: the orchestrator starts each stage as its own `pi -p` process with the stage's model and
thinking level on the command line (harness/pi.md, Dispatch).

`plan` shows every change and each install command with its source, then a digest; it writes and installs nothing.
`apply --plan DIGEST` recomputes the plan and acts only if the digest still matches and nothing is refused. It writes
the block, runs the installs in order and stops at the first failure, then writes `settings.json`.
`check` exits 0 only when the installed ai-workflow copy matches this one, the block matches, every dependency is
found and the model setting has a `pi` section; otherwise it prints one line per problem and exits 1. `plan` and
`check` share one function for each thing they report, so they never disagree.
"""
from __future__ import annotations

import argparse
import contextlib
import dataclasses
import importlib.util
import json
import os
import signal
import subprocess
import sys
from typing import Optional

SKILL = "ai-workflow:setup-machine"
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_ROOT = os.path.realpath(os.path.join(HERE, "..", ".."))
# The Pi package root is the repo root, two folders above the plugin: `pi install git:...` clones the whole repo.
PACKAGE_ROOT = os.path.realpath(os.path.join(PLUGIN_ROOT, "..", ".."))
MANIFEST_REL = "package.json"
SKILLS_ENTRY = "./plugins/ai-workflow/skills"
SELF_NAME = "ai-workflow"
SELF_SOURCE = "git:github.com/sensecherise/ai-workflow"
AGENTS = "AGENTS.md"
SETTINGS = "settings.json"
DEPS_REL = "ai-workflow-deps"
CLI_TIMEOUT = 60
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
ms = _load(sm.MODEL_SETTING_MODULE, os.path.join(HERE, "..", "model-setting", "model_setting.py"))
# Shared with the Cursor setup: JSON reads that refuse a symlink, error text with control characters replaced, the
# skill probe, and installs run without a shell or a prompt.
cs = _load("ai_workflow_cursor_setup", os.path.join(HERE, "cursor_setup.py"))
# Shared with the Codex setup: the core-rules block, its markers and how it is found again.
cx = _load("ai_workflow_codex_setup", os.path.join(HERE, "codex_setup.py"))
Change = sm.Change
SetupError = sm.SetupError


@dataclasses.dataclass(frozen=True)
class Dependency:
    name: str
    repo: str
    probe: str  # a skill folder holding SKILL.md that only this dependency ships
    entries: tuple  # folders inside the clone that hold its skills, added to settings.json `skills`

    @property
    def source_url(self) -> str:
        return f"https://github.com/{self.repo}"

    def clone_dir(self, home: str) -> str:
        return os.path.join(home, DEPS_REL, self.name)

    def entry_paths(self, home: str) -> list:
        return [os.path.join(self.clone_dir(home), e) for e in self.entries]

    def commands(self, home: str) -> list:
        return [["git", "clone", "--depth", "1", f"{self.source_url}.git", self.clone_dir(home)]]


# OWASP A08: the only source of install commands. Nothing read from user text, a file or a CLI reaches an argv.
DEPENDENCIES = (
    Dependency("mattpocock-skills", "mattpocock/skills", "grill-with-docs",
               (os.path.join("skills", "engineering"), os.path.join("skills", "productivity"))),
    Dependency("pstack", "cursor/plugins", "poteto-mode", (os.path.join("pstack", "skills"),)),
    Dependency("diagram-design", "cathrynlavery/diagram-design", "diagram-design", ("skills",)),
)


def pi_home() -> str:
    """Pi's agent folder: PI_CODING_AGENT_DIR when set (Pi expands a leading ~), else ~/.pi/agent (row 1)."""
    env = os.environ.get("PI_CODING_AGENT_DIR", "").strip()
    base = os.path.expanduser(env) if env else os.path.join(os.path.expanduser("~"), ".pi", "agent")
    return os.path.realpath(base)


def read_manifest(root: str, label: str):
    """(name, version, has our skills entry) from <root>/package.json; raises FileNotFoundError or SetupError."""
    data = cs.read_json(os.path.join(root, MANIFEST_REL), label)
    if not isinstance(data, dict):
        return None, None, False
    pi = data.get("pi")
    skills = pi.get("skills") if isinstance(pi, dict) else None
    ours = isinstance(skills, list) and SKILLS_ENTRY in skills
    return data.get("name"), data.get("version"), ours


def plugin_version() -> str:
    """This copy's version, from the Pi manifest at the repo root. PACKAGE_ROOT is four folders up, which is the Pi
    package only in a Pi install or a checkout: in a skills-only install it is some other folder."""
    path = os.path.join(PACKAGE_ROOT, MANIFEST_REL)
    try:
        name, version, ours = read_manifest(PACKAGE_ROOT, "the Pi manifest")
    except FileNotFoundError:
        raise SetupError(f"the Pi manifest {path} is missing; install the package as the README's On Pi section says")
    if name != SELF_NAME or not ours:
        raise SetupError(f"{path} is not ai-workflow's Pi manifest, so this setup-machine is not running from a Pi"
                         " package install (a skills-only install has none); install the package as the README's"
                         " On Pi section says")
    if not isinstance(version, str) or not cs.VERSION_FORM.fullmatch(version):
        raise SetupError(f"the Pi manifest {path} has no valid version (got {cs.show_value(version)})")
    return version


def pi_list() -> list:
    """(source, folder) for each user-scope package that `pi list` prints (row 5). Project packages are left out:
    they load only in their own project. Raises SetupError when the CLI can't run."""
    try:
        res = subprocess.run(["pi", "list"], capture_output=True, timeout=CLI_TIMEOUT, stdin=subprocess.DEVNULL,
                             cwd=pi_home() if os.path.isdir(pi_home()) else None)
    except FileNotFoundError:
        raise SetupError("`pi` is not on PATH; install Pi first, then run plan again")
    except subprocess.TimeoutExpired:
        raise SetupError(f"`pi list` timed out after {CLI_TIMEOUT}s")
    if res.returncode != 0:
        raise SetupError(f"`pi list` exited {res.returncode}: {cs.show_stderr(res.stderr)}")
    out, section, source = [], None, None
    for line in res.stdout.decode("utf-8", "replace").splitlines():
        if line and not line.startswith(" "):
            section, source = line.strip(), None
        elif section != "User packages:" or not line.strip():
            continue
        elif line.startswith("    ") and source is not None:
            out.append((source, line.strip()))
            source = None
        elif line.startswith("  "):
            source = line.strip()
    return out


def is_ours(folder: str) -> bool:
    try:
        name, _, ours = read_manifest(folder, "a Pi package manifest")
    except (FileNotFoundError, SetupError):
        return False
    return name == SELF_NAME and ours


def self_change(version: str) -> Change:
    """The copy Pi loads: the one user package whose folder holds ai-workflow's Pi manifest."""
    install = f"run `pi install {SELF_SOURCE}` as the README's On Pi section says"
    copies = [(s, f) for s, f in pi_list() if is_ours(f)]
    if not copies:
        return Change(SELF_NAME, "plugin", "refuse", f"not installed for Pi; {install}, then run plan again",
                      plugin_id=SELF_NAME)
    if len(copies) > 1:
        shown = "; ".join(f"{cs.show_value(s)} at {cs.show_value(f)}" for s, f in copies)
        return Change(SELF_NAME, "plugin", "refuse", f"Pi loads {len(copies)} copies ({shown}), so every skill would "
                      "collide; keep one with `pi remove <source>`, then run plan again", plugin_id=SELF_NAME)
    source, folder = copies[0]
    try:
        _, installed, _ = read_manifest(folder, "the installed Pi manifest")
    except SetupError as e:
        return Change(SELF_NAME, "plugin", "refuse", f"{e}; {FIX}", plugin_id=SELF_NAME)
    if installed != version:
        return Change(SELF_NAME, "plugin", "refuse",
                      f"{cs.show_value(folder)} is v{cs.show_value(installed)} but this setup is v{version} (from "
                      f"{PACKAGE_ROOT}); run `pi update {cs.show_value(source)}` (or `pi install` again for a local "
                      "path), then run plan again", plugin_id=SELF_NAME)
    return Change(SELF_NAME, "plugin", "unchanged", f"v{installed} installed from {cs.show_value(source)}",
                  plugin_id=SELF_NAME)


def agents_change(home_fd: int, block: str) -> Change:
    state = sm.read_target(home_fd, AGENTS)
    if state.problem:
        return Change(AGENTS, "file", "refuse", f"{state.problem}; {FIX}")
    if state.content is None:
        return Change(AGENTS, "file", "create", "file is absent; created with the core rules block", None, block)
    found, problem = cx.find_block(state.content)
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
    return Change(AGENTS, "file", "replace",
                  f"core rules block {cx.show_version(found.version)} differs; replaced between its markers",
                  state.content, after, mode=state.mode)


def core_block(version: str) -> str:
    return cx.render_block(version, cx.core_rules())


def read_settings(home_fd: int):
    """(FileState, parsed object or None, problem or None), via setup_machine's guarded JSON read: never follows a
    symlink, refuses a file over its size cap or nested past its depth cap. An absent file is {}."""
    state, data, problem = sm.read_json_object(home_fd, SETTINGS)
    if problem:
        return state, None, problem
    skills = data.get("skills", [])
    if not isinstance(skills, list) or not all(isinstance(s, str) for s in skills):
        return state, None, '"skills" is not a list of strings'
    return state, data, None


def registered(data: Optional[dict]) -> set:
    return set(data.get("skills", [])) if data else set()


def user_skills_dirs(home: str) -> list:
    """The user skills folders Pi always loads, recursively (row 4)."""
    return [os.path.join(home, "skills"), os.path.join(os.path.expanduser("~"), ".agents", "skills")]


def found_standalone(home: str, dep: Dependency) -> bool:
    """Whether Pi loads the dependency's skills without a settings entry: its probe skill in a user skills folder."""
    return any(cs.has_skill(r, dep.probe) for r in user_skills_dirs(home))


def outside_problem(home: str, rel_dir: str, name: str) -> Optional[str]:
    """Why <rel_dir>/<name> is not a folder of its own inside <rel_dir>, or None. A symlink whose target lies outside
    <rel_dir> would make Pi read, and git clone write, somewhere this plan never showed."""
    path = os.path.join(home, rel_dir, name)
    if not os.path.islink(path):
        return None
    parent = os.path.realpath(os.path.join(home, rel_dir))
    target = os.path.realpath(path)
    if target == parent or not target.startswith(parent + os.sep):
        return f"is a symlink to {cs.show_value(target)}, outside {rel_dir}; replace it with a real folder"
    return None


@dataclasses.dataclass(frozen=True)
class DepState:
    status: str  # found, clone (absent: install), register (cloned, settings.json lacks a path), refuse
    reason: str


def dependency_state(home: str, dep: Dependency, data: Optional[dict]) -> DepState:
    """The one reading of a dependency that plan and check both use."""
    if found_standalone(home, dep):
        return DepState("found", "found in a user skills folder")
    clone = dep.clone_dir(home)
    deps_dir = os.path.join(home, DEPS_REL)
    if os.path.islink(deps_dir):
        return DepState("refuse", f"{deps_dir} is a symlink; replace it with a real folder, then run plan again")
    problem = outside_problem(home, DEPS_REL, dep.name)
    if problem:
        return DepState("refuse", f"{clone} {problem}")
    if not os.path.lexists(clone):
        return DepState("clone", "not found")
    if not os.path.isdir(clone) or not cs.has_skill(clone, dep.probe):
        return DepState("refuse", f"{clone} exists but holds no {dep.probe} skill; {FIX}")
    if all(p in registered(data) for p in dep.entry_paths(home)):
        return DepState("found", f"cloned in {clone}, listed in {SETTINGS}")
    return DepState("register", f"cloned in {clone}; {SETTINGS} gains its skill folders below")


def dependency_change(home: str, dep: Dependency, st: DepState) -> Change:
    if st.status == "clone":
        return Change(dep.name, "plugin", "install", st.reason, after=json.dumps(dep.commands(home)), plugin_id=dep.name)
    if st.status == "refuse":
        return Change(dep.name, "plugin", "refuse", st.reason, plugin_id=dep.name)
    return Change(dep.name, "plugin", "unchanged", st.reason, plugin_id=dep.name)


def dependency_plan(home: str, home_fd: int) -> tuple:
    """(DepState per dependency, the settings.json Change or None): the one reading that plan and check both use.
    settings.json matters only when a dependency needs a path in it; then a settings.json Pi can't read is refused."""
    state, data, problem = read_settings(home_fd)
    states = [dependency_state(home, d, data) for d in DEPENDENCIES]
    needed = [p for d, st in zip(DEPENDENCIES, states) if st.status in ("clone", "register") for p in d.entry_paths(home)]
    if not needed:
        return states, None
    if problem:
        return states, Change(SETTINGS, "file", "refuse", f"{problem}; {FIX}")
    return states, settings_change(state, data, needed)


def settings_change(state, data: dict, needed: list) -> Optional[Change]:
    """Adds each needed path to `skills`; never removes or rewrites one, nor any other key. None when all are there."""
    missing = [p for p in needed if p not in registered(data)]
    if not missing:
        return None
    after_data = dict(data)
    after_data["skills"] = list(data.get("skills", [])) + missing
    after = sm.dump_like(after_data, state.content)
    if state.content is None:
        return Change(SETTINGS, "file", "create", "absent; lists the dependencies' skill folders", None, after)
    return Change(SETTINGS, "file", "replace", "adds the dependencies' skill folders to skills; everything else kept",
                  state.content, after, mode=state.mode)


def setting_change() -> Optional[Change]:
    try:
        ms.load_section("pi")
    except ms.Invalid:
        return Change("model setting", "file", "needs-setting",
                      "no usable pi section; run the ai-workflow:model-setting skill first")
    return None


def open_home(home: str) -> Optional[int]:
    try:
        return os.open(home, os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise SetupError(f"cannot open Pi's agent folder {home}: {e.strerror}")


def absent(home: str) -> Change:
    return Change(".pi/agent", "file", "refuse", f"Pi's agent folder {home} is absent: Pi has not run on this machine; "
                  "start pi once, then run plan again")


def build_plan(home: str, home_fd: Optional[int]) -> list:
    version = plugin_version()  # first: a skills-only copy is refused before anything else is read
    if home_fd is None:
        return [absent(home)]
    changes = [self_change(version), agents_change(home_fd, core_block(version))]
    needs = setting_change()
    if needs:
        changes.append(needs)
    states, st = dependency_plan(home, home_fd)
    deps = [dependency_change(home, d, s) for d, s in zip(DEPENDENCIES, states)]
    return changes + deps + ([st] if st else [])


def render_plan(home: str, changes: list) -> str:
    out = [f"Pi agent folder: {home}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if c.status in ("create", "replace"):
            out.append(sm.unified(c.target, c.before, c.after).rstrip("\n"))
        elif c.status == "install":
            dep = next(d for d in DEPENDENCIES if d.name == c.plugin_id)
            out.append(f"  source: {dep.source_url}")
            out.extend(f"  will run: {' '.join(argv)}" for argv in json.loads(c.after or "[]"))
    if not any(c.status in ACTIONABLE | BLOCKING for c in changes):
        out.append("nothing to change")
    out.append(f"plan digest: {sm.digest(changes, ACTIONABLE)}")
    return "\n".join(out) + "\n"


def cmd_plan(home: str, home_fd: Optional[int], args) -> int:
    changes = build_plan(home, home_fd)
    sys.stdout.write(render_plan(home, changes))
    return 2 if any(c.status in BLOCKING for c in changes) else 0


def write_files(home: str, home_fd: int, todo: list, what: str) -> None:
    with contextlib.ExitStack() as stack:
        run = sm.Apply(home, home_fd, stack)
        try:
            for c in todo:
                run.file(c)
        except BaseException as e:
            for note in run.rollback():
                print(note)
            if isinstance(e, (OSError, SetupError)):
                raise SetupError(f"writing {what} failed: {sm.describe(e)}; rolled back")
            raise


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
    agents = [c for c in todo if c.target == AGENTS]
    if agents:
        write_files(home, home_fd, agents, AGENTS)
    try:
        cs.run_installs([argv for c in todo if c.status == "install" for argv in json.loads(c.after)])
    except SetupError as e:
        raise SetupError(f"{e}. {SETTINGS} was not changed")
    st = [c for c in todo if c.target == SETTINGS]
    if st:
        write_files(home, home_fd, st, SETTINGS)
    if not todo:
        print("nothing to change")
    return 0


def check_problems(home: str, home_fd: Optional[int]) -> list:
    version = plugin_version()
    if home_fd is None:
        return [f"[missing] Pi's agent folder {home} is absent; start pi once"]
    problems = []
    me = self_change(version)
    if me.status != "unchanged":
        problems.append(f"[refuse] {me.target}: {me.reason}")
    block = agents_change(home_fd, core_block(version))
    if block.status == "create" or (block.status == "replace" and block.reason.startswith("no core rules block")):
        problems.append(f"[missing] {AGENTS}: no core rules block")
    elif block.status == "replace":
        problems.append(f"[stale] {AGENTS}: {block.reason}")
    elif block.status != "unchanged":
        problems.append(f"[{block.status}] {AGENTS}: {block.reason}")
    if setting_change() is not None:
        problems.append("[missing] model setting: no usable pi section; run the ai-workflow:model-setting skill")
    states, st = dependency_plan(home, home_fd)
    if st is not None and st.status == "refuse":
        problems.append(f"[refuse] {SETTINGS}: {st.reason}")
    for dep, s in zip(DEPENDENCIES, states):
        if s.status == "clone":
            problems.append(f"[missing] {dep.name}: not found")
        elif s.status == "register":
            problems.append(f"[missing] {dep.name}: cloned but not listed in {SETTINGS}")
        elif s.status == "refuse":
            problems.append(f"[missing] {dep.name}: not found; {s.reason}")
    return problems


def cmd_check(home: str, home_fd: Optional[int], args) -> int:
    problems = check_problems(home, home_fd)
    for p in problems:
        print(f"{p}; run the {SKILL} skill")
    if problems:
        return 1
    print("ready: ai-workflow installed, core rules block matches, model setting found, dependencies found")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="pi_setup.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plan")
    sub.add_parser("check")
    sub.add_parser("apply").add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    commands = {"plan": cmd_plan, "apply": cmd_apply, "check": cmd_check}
    signal.signal(signal.SIGTERM, sm.raise_terminated)
    home = pi_home()
    try:
        home_fd = open_home(home)
        with contextlib.ExitStack() as stack:
            if home_fd is not None:
                stack.enter_context(sm.opened(home_fd))
            return commands[args.cmd](home, home_fd, args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"pi_setup: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"pi_setup: {sm.describe(e)}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except sm.Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
