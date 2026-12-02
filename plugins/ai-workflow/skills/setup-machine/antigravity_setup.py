#!/usr/bin/env python3
"""Prepare Antigravity CLI (`agy`) for ai-workflow: the core rules as an always-on rule, one subagent file per stage
from the model setting, and the three dependencies.

Antigravity's global customization root is `$HOME/.gemini/config` (checks-antigravity.md rows 0, 3, 4). This script
manages, under it:
- `rules/ai-workflow-core.md`: `core.md` with `trigger: always_on` frontmatter and a marker line that carries the
  plugin version. A plugin rule needs that frontmatter, and `core.md` is shared by every harness and carries none, so
  the rule is written here rather than shipped in the plugin.
- `agents/ai-workflow-<stage>.md` for every dispatched stage, with `model:` flash_lite, flash, pro or inherit as the model
  setting's `antigravity` section maps it. A subagent takes no effort (decision 8).
- mattpocock-skills, pstack and diagram-design, none of which has the root `plugin.json` that `agy plugin install`
  needs. Each missing one is cloned from the fixed DEPENDENCIES table into `ai-workflow-deps/<name>`, and its skill
  folders are registered as `entries` in `skills.json`, the documented way to load skills from another folder.
Every file this script writes holds its marker; a file of that name without it is never replaced. `skills.json` has
no room for a marker, so entries are only ever added to it, never removed or changed.

`plan` shows every change and each install command with its source, then a digest; it writes and installs nothing.
`apply --plan DIGEST` recomputes the plan and acts only if the digest still matches and nothing is refused. It writes
the rule and stage files, runs the installs in order and stops at the first failure, then writes `skills.json`.
`check` exits 0 only when the installed ai-workflow copy matches this one, the rule and every stage file match, and
every dependency is found; otherwise it prints one line per problem and exits 1. `plan` and `check` share one
function for each thing they report, so they never disagree.
"""
from __future__ import annotations

import argparse
import contextlib
import dataclasses
import importlib.util
import json
import os
import signal
import sys
from typing import Optional

SKILL = "ai-workflow:setup-machine"
HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_ROOT = os.path.realpath(os.path.join(HERE, "..", ".."))
# agy 1.0.5 reads only a root plugin.json (`agy plugin validate` refuses `.antigravity-plugin/plugin.json` alone).
MANIFEST_REL = "plugin.json"
SELF_NAME = "ai-workflow"
PLUGINS_REL = "plugins"
AGENTS_DIR = "agents"
RULE_TARGET = os.path.join("rules", "ai-workflow-core.md")
SKILLS_JSON = "skills.json"
DEPS_REL = "ai-workflow-deps"
AGENT_MARKER = "<!-- ai-workflow:stage-agent -->"
RULE_MARKER = "<!-- ai-workflow:core-rules"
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
Change = sm.Change
SetupError = sm.SetupError


@dataclasses.dataclass(frozen=True)
class Dependency:
    name: str
    repo: str
    probe: str  # a skill folder holding SKILL.md that only this dependency ships
    entries: tuple  # folders inside the clone that hold <skill>/SKILL.md, registered in skills.json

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


def agy_home() -> str:
    # agy builds ~/.gemini from the home directory (checks-antigravity.md row 0); it has no config-dir variable.
    return os.path.realpath(os.path.join(os.path.expanduser("~"), ".gemini", "config"))


def gemini_dir() -> str:
    return os.path.join(os.path.expanduser("~"), ".gemini")


def manifest_version(root: str, label: str) -> str:
    path = os.path.join(root, MANIFEST_REL)
    data = cs.read_json(path, label)
    version = data.get("version") if isinstance(data, dict) else None
    if not isinstance(version, str) or not cs.VERSION_FORM.fullmatch(version):
        raise SetupError(f"{label} {path} has no valid version (got {cs.show_value(version)})")
    return version


def plugin_version() -> str:
    """This copy's version. PLUGIN_ROOT is two folders up, which is the plugin only in a plugin install: in a
    skills-only install it is some other folder, whose plugin.json (if any) belongs to something else."""
    path = os.path.join(PLUGIN_ROOT, MANIFEST_REL)
    try:
        data = cs.read_json(path, "the Antigravity manifest")
    except FileNotFoundError:
        raise SetupError(f"the Antigravity manifest {path} is missing; install the plugin as the README's On Antigravity"
                         " section says")
    if not isinstance(data, dict) or data.get("name") != "ai-workflow":
        raise SetupError(f"{path} is not ai-workflow's Antigravity manifest, so this setup-machine is not running from an"
                         " Antigravity plugin install (a skills-only install has none); install the plugin as the"
                         " README's On Antigravity section says")
    return manifest_version(PLUGIN_ROOT, "the Antigravity manifest")


def outside_problem(home: str, rel_dir: str, name: str) -> Optional[str]:
    """Why <rel_dir>/<name> is not a folder of its own inside <rel_dir>, or None. A symlink whose target lies outside
    <rel_dir> would make agy read, and git clone write, somewhere this plan never showed."""
    path = os.path.join(home, rel_dir, name)
    if not os.path.islink(path):
        return None
    parent = os.path.realpath(os.path.join(home, rel_dir))
    target = os.path.realpath(path)
    if target == parent or not target.startswith(parent + os.sep):
        return f"is a symlink to {cs.show_value(target)}, outside {rel_dir}; replace it with a real folder"
    return None


def self_change(home: str, version: str) -> Change:
    """The copy agy loads, at plugins/ai-workflow under the config root. plan and check both read it here."""
    target = os.path.join(PLUGINS_REL, SELF_NAME)
    path = os.path.join(home, target)
    problem = outside_problem(home, PLUGINS_REL, SELF_NAME)
    if problem:
        return Change(target, "plugin", "refuse", problem, plugin_id=SELF_NAME)
    install = f"run `agy plugin install {cs.show_value(PLUGIN_ROOT)}` as the README's On Antigravity section says"
    try:
        installed = manifest_version(path, "the installed manifest")
    except FileNotFoundError:
        return Change(target, "plugin", "refuse", f"not installed for agy; {install}, then run plan again",
                      plugin_id=SELF_NAME)
    except SetupError as e:
        return Change(target, "plugin", "refuse", f"{e}; {FIX}", plugin_id=SELF_NAME)
    if installed != version:
        return Change(target, "plugin", "refuse", f"is v{installed} but this setup is v{version} (from {PLUGIN_ROOT}); "
                      f"{install}, then run plan again", plugin_id=SELF_NAME)
    return Change(target, "plugin", "unchanged", f"v{installed} installed", plugin_id=SELF_NAME)


def read_core() -> str:
    path = os.path.join(PLUGIN_ROOT, "rules", "core.md")
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError as e:
        raise SetupError(f"cannot read the core rules {path}: {e.strerror}")
    with os.fdopen(fd, "rb") as f:
        raw = f.read(sm.MAX_JSON_BYTES + 1)
    if len(raw) > sm.MAX_JSON_BYTES:
        raise SetupError(f"the core rules {path} are larger than {sm.MAX_JSON_BYTES} bytes")
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        raise SetupError(f"the core rules {path} are not valid UTF-8")


def render_rule(version: str, core: str) -> str:
    return (
        "---\n"
        "trigger: always_on\n"
        "description: ai-workflow core rules, loaded into every session.\n"
        "---\n"
        f"{RULE_MARKER} v{version}: written by the ai-workflow:setup-machine skill from the plugin's rules/core.md. "
        "Re-run that skill after a plugin update instead of editing this file. -->\n"
        "\n"
        f"{core if core.endswith(chr(10)) else core + chr(10)}"
    )


def owned_change(home_fd: int, target: str, after: str, owned, reason_new: str, reason_diff: str) -> Change:
    state = sm.read_target(home_fd, target)
    if state.problem:
        return Change(target, "file", "refuse", f"{state.problem}; {FIX}")
    if state.content is None:
        return Change(target, "file", "create", reason_new, None, after)
    if not owned(state.content):
        return Change(target, "file", "refuse", f"exists without the ai-workflow marker, so it is not ours; {FIX}")
    if state.content == after:
        return Change(target, "file", "unchanged", "up to date")
    return Change(target, "file", "replace", reason_diff, state.content, after, mode=state.mode)


def rule_change(home_fd: int, version: str) -> Change:
    owned = lambda text: any(line.startswith(RULE_MARKER) for line in text.splitlines())
    return owned_change(home_fd, RULE_TARGET, render_rule(version, read_core()), owned,
                        "absent; written from the plugin's core rules", "differs from this version's core rules")


def render_agent(stage: str, choice) -> str:
    return (
        "---\n"
        f"name: ai-workflow-{stage}\n"
        f"description: The ai-workflow {stage} stage. Use only when an ai-workflow orchestrator dispatches a brief "
        f"that starts with [ai-workflow stage: {stage}, never for other work.\n"
        f"model: {ms.HARNESSES['antigravity'].agent_model(choice.model)}\n"
        "---\n"
        f"{AGENT_MARKER}\n"
        "<!-- Written by the ai-workflow:setup-machine skill from your model setting. Change the setting with the "
        "ai-workflow:model-setting skill, not this file. -->\n"
        "\n"
        "You run one ai-workflow stage. Your task prompt is its brief, which starts with the stage marker. Follow the "
        "brief exactly under the ai-workflow core rules. Never orchestrate, and never start another stage.\n"
    )


def desired_agents() -> Optional[dict]:
    """stage -> file text, or None when the model setting has no usable antigravity section."""
    try:
        section = ms.load_section("antigravity")
    except ms.Invalid:
        return None
    return {stage: render_agent(stage, section.resolve(stage)) for stage in ms.STAGES}


def agent_change(home_fd: int, stage: str, after: str) -> Change:
    owned = lambda text: AGENT_MARKER in text.splitlines()
    return owned_change(home_fd, os.path.join(AGENTS_DIR, f"ai-workflow-{stage}.md"), after, owned,
                        "absent; written from the model setting", "differs from the model setting")


def read_skills_json(home_fd: int):
    """(FileState, parsed object or None, problem or None), via setup_machine's guarded JSON read: never
    follows a symlink, refuses a file over its size cap or nested past its depth cap."""
    state, data, problem = sm.read_json_object(home_fd, SKILLS_JSON)
    if problem:
        return state, None, problem
    entries = data.get("entries", [])
    if not isinstance(entries, list) or not all(isinstance(e, dict) for e in entries):
        return state, None, '"entries" is not a list of objects'
    return state, data, None


def registered(data: Optional[dict]) -> set:
    if not data:
        return set()
    return {e["path"] for e in data.get("entries", []) if isinstance(e.get("path"), str)}


def user_skills_dirs(home: str) -> list:
    """The three user skills folders (checks-antigravity.md row 3)."""
    return [os.path.join(home, "skills"), os.path.join(gemini_dir(), "antigravity-cli", "skills"),
            os.path.join(gemini_dir(), "skills")]


def has_top_skill(root: str, probe: str) -> bool:
    """`<root>/<probe>/SKILL.md`: agy loads a user skills folder only one level down, so a repo nested in it is not
    a loaded skill (Cursor's deeper has_skill fits plugin folders, not these)."""
    return os.path.isfile(os.path.join(root, probe, "SKILL.md"))


def found_standalone(home: str, dep: Dependency) -> bool:
    """Whether agy loads the dependency's skills without skills.json: an installed agy plugin of that name (unless it
    is a symlink out of plugins/), searched like a plugin, or the probe skill directly in a user skills folder."""
    if not outside_problem(home, PLUGINS_REL, dep.name) and cs.has_skill(os.path.join(home, PLUGINS_REL, dep.name),
                                                                         dep.probe):
        return True
    return any(has_top_skill(r, dep.probe) for r in user_skills_dirs(home))


@dataclasses.dataclass(frozen=True)
class DepState:
    status: str  # found, clone (absent: install), register (cloned, skills.json lacks an entry), refuse
    reason: str


def dependency_state(home: str, dep: Dependency, data: Optional[dict]) -> DepState:
    """The one reading of a dependency that plan and check both use."""
    if found_standalone(home, dep):
        return DepState("found", "found")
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
        return DepState("found", f"cloned in {clone}, registered in {SKILLS_JSON}")
    return DepState("register", f"cloned in {clone}; {SKILLS_JSON} gains its skill folders below")


def dependency_change(home: str, dep: Dependency, st: DepState) -> Change:
    if st.status == "clone":
        return Change(dep.name, "plugin", "install", st.reason, after=json.dumps(dep.commands(home)), plugin_id=dep.name)
    if st.status == "refuse":
        return Change(dep.name, "plugin", "refuse", st.reason, plugin_id=dep.name)
    return Change(dep.name, "plugin", "unchanged", st.reason, plugin_id=dep.name)


def dependency_plan(home: str, home_fd: int) -> tuple:
    """(DepState per dependency, the skills.json Change or None): the one reading that plan and check both use.
    skills.json matters only when a dependency needs an entry in it; then a skills.json agy can't read is refused."""
    state, data, problem = read_skills_json(home_fd)
    states = [dependency_state(home, d, data) for d in DEPENDENCIES]
    needed = [p for d, st in zip(DEPENDENCIES, states) if st.status in ("clone", "register") for p in d.entry_paths(home)]
    if not needed:
        return states, None
    if problem:
        return states, Change(SKILLS_JSON, "file", "refuse", f"{problem}; {FIX}")
    return states, skills_json_change(state, data, needed)


def skills_json_change(state, data: dict, needed: list) -> Optional[Change]:
    """Adds an entry for each needed path; never removes or rewrites one. None when every one is there."""
    missing = [p for p in needed if p not in registered(data)]
    if not missing:
        return None
    after_data = dict(data)
    after_data["entries"] = list(data.get("entries", [])) + [{"path": p} for p in missing]
    after = sm.dump_like(after_data, state.content)
    if state.content is None:
        return Change(SKILLS_JSON, "file", "create", "absent; lists the dependencies' skill folders", None, after)
    return Change(SKILLS_JSON, "file", "replace", "adds the dependencies' skill folders; existing entries kept",
                  state.content, after, mode=state.mode)


def open_home(home: str) -> Optional[int]:
    try:
        return os.open(home, os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise SetupError(f"cannot open the agy config folder {home}: {e.strerror}")


def build_plan(home: str, home_fd: Optional[int]) -> list:
    if home_fd is None:
        return [Change(".gemini/config", "file", "refuse",
                       f"the agy config folder {home} is absent: agy has not run on this machine; start it once, "
                       "then run plan again")]
    version = plugin_version()
    changes = [self_change(home, version), rule_change(home_fd, version)]
    agents = desired_agents()
    if agents is None:
        changes.append(Change(AGENTS_DIR, "file", "needs-setting",
                              "no usable antigravity model setting; run the ai-workflow:model-setting skill first"))
    else:
        changes += [agent_change(home_fd, stage, text) for stage, text in agents.items()]
    states, sj = dependency_plan(home, home_fd)
    deps = [dependency_change(home, d, st) for d, st in zip(DEPENDENCIES, states)]
    return changes + deps + ([sj] if sj else [])


def render_plan(home: str, changes: list) -> str:
    out = [f"agy config folder: {home}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if c.status in ("create", "replace"):
            out.append(sm.unified(c.target, c.before, c.after).rstrip("\n"))
        elif c.status == "install":
            dep = next(d for d in DEPENDENCIES if d.name == c.plugin_id)
            out.append(f"  source: {dep.source_url}")
            out.extend(f"  will run: {' '.join(argv)}" for argv in json.loads(c.after or "[]"))
    try:
        out.extend(ms.no_effect_lines(ms.HARNESSES["antigravity"], ms.load_section("antigravity")))
    except ms.Invalid:
        pass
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
    files = [c for c in todo if c.kind == "file" and c.target != SKILLS_JSON]
    if files:
        write_files(home, home_fd, files, "the rule and stage files")
    try:
        cs.run_installs([argv for c in todo if c.status == "install" for argv in json.loads(c.after)])
    except SetupError as e:
        raise SetupError(f"{e}. {SKILLS_JSON} was not changed")
    sj = [c for c in todo if c.target == SKILLS_JSON]
    if sj:
        write_files(home, home_fd, sj, SKILLS_JSON)
    if not todo:
        print("nothing to change")
    return 0


def check_problems(home: str, home_fd: Optional[int]) -> list:
    if home_fd is None:
        return [f"[missing] the agy config folder {home} is absent; start agy once"]
    problems = []
    version = plugin_version()
    me = self_change(home, version)
    if me.status != "unchanged":
        problems.append(f"[refuse] {me.target}: {me.reason}")

    def report(c: Change) -> None:
        if c.status == "create":
            problems.append(f"[missing] {c.target}: not written")
        elif c.status != "unchanged":
            problems.append(f"[{'stale' if c.status == 'replace' else c.status}] {c.target}: {c.reason}")

    report(rule_change(home_fd, version))
    agents = desired_agents()
    if agents is None:
        problems.append("[missing] model setting: no usable antigravity section; run the ai-workflow:model-setting skill")
    else:
        for stage, text in agents.items():
            report(agent_change(home_fd, stage, text))
    states, sj = dependency_plan(home, home_fd)
    if sj is not None and sj.status == "refuse":
        problems.append(f"[refuse] {SKILLS_JSON}: {sj.reason}")
    for dep, st in zip(DEPENDENCIES, states):
        if st.status == "clone":
            problems.append(f"[missing] {dep.name}: not found")
        elif st.status == "register":
            problems.append(f"[missing] {dep.name}: cloned but not registered in {SKILLS_JSON}")
        elif st.status == "refuse":
            problems.append(f"[missing] {dep.name}: not found; {st.reason}")
    return problems


def cmd_check(home: str, home_fd: Optional[int], args) -> int:
    problems = check_problems(home, home_fd)
    for p in problems:
        print(f"{p}; run the {SKILL} skill")
    if problems:
        return 1
    print("ready: ai-workflow installed, core rule and stage files match, dependencies found")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="antigravity_setup.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plan")
    sub.add_parser("check")
    sub.add_parser("apply").add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    commands = {"plan": cmd_plan, "apply": cmd_apply, "check": cmd_check}
    signal.signal(signal.SIGTERM, sm.raise_terminated)
    home = agy_home()
    try:
        home_fd = open_home(home)
        with contextlib.ExitStack() as stack:
            if home_fd is not None:
                stack.enter_context(sm.opened(home_fd))
            return commands[args.cmd](home, home_fd, args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"antigravity_setup: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"antigravity_setup: {sm.describe(e)}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except sm.Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
