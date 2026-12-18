#!/usr/bin/env python3
"""Per-machine model setting for ai-workflow: a default model and effort per harness, plus per-stage overrides.

The setting is `model-setting.json` under `${XDG_CONFIG_HOME:-$HOME/.config}/ai-workflow/` (file 0600, folder 0700).

`show` prints the setting. `notes HARNESS` prints one `[note]` line per saved value a stage subagent on that harness
ignores (Antigravity: every effort, and every model other than flash_lite, flash or pro; none on Pi). `resolve HARNESS STAGE|default` prints `model=`, `effort=` and `agent_model=` lines,
or exits 1 naming the ai-workflow:model-setting skill when there is no valid setting for that harness.
`plan HARNESS --model M --effort E [--override STAGE.FIELD=VALUE ...]` shows the change to that harness's whole
section and a digest; it writes nothing. `apply ... --plan DIGEST` recomputes the plan and writes only if the
digest still matches and nothing is refused, backing up a replaced file. A failure part way rolls back.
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
import stat
import sys
from typing import Callable, Optional

SKILL = "ai-workflow:model-setting"
DIR_NAME = "ai-workflow"
FILE_NAME = "model-setting.json"
FILE_REL = f"{DIR_NAME}/{FILE_NAME}"
FILE_MODE = 0o600
DIR_MODE = 0o700
VERSION = 1
# fullmatch, not ^...$: `$` also matches before a trailing newline, which would let a line into the pstack rule.
MODEL_CHARS = re.compile(r"[A-Za-z0-9._:/\[\]=-]{1,80}")
STAGES = ("spec", "implement", "verify", "fix-round", "pr", "tidy", "repro-fix")
NOT_STAGES = {"grill": "grill runs in the orchestrator, not a dispatched stage"}
FIELDS = ("model", "effort")
ACTIONABLE = {"create", "replace", "chmod"}
BLOCKING = {"refuse"}


def _load_setup_machine():
    name = "ai_workflow_setup_machine"
    if name in sys.modules:
        return sys.modules[name]
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "setup-machine", "setup_machine.py")
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


sm = _load_setup_machine()
Change = sm.Change
SetupError = sm.SetupError


class Invalid(Exception):
    """A value from the CLI or the file that the setting does not accept; the message is the reason."""


@dataclasses.dataclass(frozen=True)
class Harness:
    id: str
    efforts: tuple
    model_form: re.Pattern
    model_form_text: str
    agent_model: Callable[[str], str]
    # The values a stage subagent on this harness does not honour (decision 8): reported, never refused.
    no_effect: Optional[Callable[["Section"], list]] = None


# A subagent file's `model` on Antigravity takes only these besides `inherit` (checks-antigravity.md row 8).
ANTIGRAVITY_SUBAGENT_MODELS = ("flash_lite", "flash", "pro")


def _antigravity_agent_model(model: str) -> str:
    return model if model in ANTIGRAVITY_SUBAGENT_MODELS else "inherit"


def _antigravity_no_effect(section: "Section") -> list:
    """One line per value with no effect on an Antigravity stage subagent: every effort, and every model other than
    flash_lite, flash or pro, which runs as `inherit`, the orchestrator session's own model and effort."""
    named = ", ".join(ANTIGRAVITY_SUBAGENT_MODELS[:-1]) + " or " + ANTIGRAVITY_SUBAGENT_MODELS[-1]
    out = [f"default effort {section.default.effort}: a subagent takes no effort; it applies only as the effort you "
           "start the agy session on"]
    if section.default.model not in ANTIGRAVITY_SUBAGENT_MODELS:
        out.append(f"default model {section.default.model}: a subagent takes only {named}, so stages without a model "
                   "override run as inherit, on the agy session's own model; start agy on this model")
    for name in STAGES:
        o = section.stages.get(name)
        if o is None:
            continue
        if o.effort is not None:
            out.append(f"{name}.effort {o.effort}: a subagent takes no effort")
        if o.model is not None and o.model not in ANTIGRAVITY_SUBAGENT_MODELS:
            out.append(f"{name}.model {o.model}: a subagent takes only {named}; {name} runs as inherit")
    return out


def _claude_code_agent_model(model: str) -> str:
    m = CLAUDE_CODE_FORM.fullmatch(model)
    return m.group("alias") or m.group("family")


CLAUDE_CODE_FORM = re.compile(r"(?P<alias>[a-z]+)|claude-(?P<family>[a-z]+)-.+")
HARNESSES = {
    "claude-code": Harness(
        "claude-code",
        ("low", "medium", "high", "xhigh", "max"),
        CLAUDE_CODE_FORM,
        "an alias such as sonnet, or a full id such as claude-sonnet-4-6",
        _claude_code_agent_model,
    ),
    "codex": Harness(
        "codex",
        ("low", "medium", "high", "xhigh", "max", "ultra"),
        MODEL_CHARS,
        "a Codex model slug, such as one `codex debug models` lists",
        lambda model: model,
    ),
    # Effort set from the Cursor 3.10.17 bundle (checks-cursor.md row 9), provisional until a live run confirms it.
    # cursor_setup.py writes the model as `<model>[effort=<effort>]`, or as is when it already holds a `[...]` variant.
    "cursor": Harness(
        "cursor",
        ("low", "medium", "high", "xhigh", "extra-high", "max"),
        re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]*(?:\[[A-Za-z0-9._:/-]+=[A-Za-z0-9._:/-]+\])?"),
        "a Cursor model id, such as one the model picker lists, or a full variant such as <model>[reasoning=high]",
        lambda model: model,
    ),
    # Effort set from Antigravity's docs (checks-antigravity.md row 9); agy 1.0.5 itself has no --effort flag.
    # The default is carried by the agy session; a stage subagent takes only flash_lite, flash, pro or inherit (decision 8).
    "antigravity": Harness(
        "antigravity",
        ("low", "medium", "high", "xhigh", "max"),
        MODEL_CHARS,
        "flash_lite, flash or pro for a stage subagent, or the model slug you start agy on, such as one `agy models` lists",
        _antigravity_agent_model,
        _antigravity_no_effect,
    ),
    # Thinking levels from Pi's `--thinking` (checks-pi.md row 9); Pi clamps a level to what the model offers.
    # Each stage runs as its own `pi -p --model <model> --thinking <effort>`, so every value applies.
    "pi": Harness(
        "pi",
        ("off", "minimal", "low", "medium", "high", "xhigh", "max"),
        MODEL_CHARS,
        "a Pi model pattern, such as provider/id or an id `pi --list-models` lists",
        lambda model: model,
    ),
}


@dataclasses.dataclass(frozen=True)
class Choice:
    model: str
    effort: str


@dataclasses.dataclass(frozen=True)
class Override:
    model: Optional[str]
    effort: Optional[str]


@dataclasses.dataclass(frozen=True)
class Section:
    default: Choice
    stages: dict

    def resolve(self, stage: str) -> Choice:
        o = self.stages.get(stage)
        if o is None:
            return self.default
        return Choice(o.model or self.default.model, o.effort or self.default.effort)

    def to_json(self) -> dict:
        out = {"default": {"model": self.default.model, "effort": self.default.effort}}
        stages = {}
        for name in STAGES:
            o = self.stages.get(name)
            if o is not None:
                stages[name] = {f: getattr(o, f) for f in FIELDS if getattr(o, f) is not None}
        if stages:
            out["stages"] = stages
        return out


def show_value(value) -> str:
    """JSON-quoted, so a newline or control character in a refused value is shown escaped."""
    return json.dumps(value)


def harness_for(harness_id: str) -> Harness:
    if harness_id in HARNESSES:
        return HARNESSES[harness_id]
    known = ", ".join(HARNESSES)
    raise Invalid(f"unknown harness {show_value(harness_id)}; known harnesses: {known}")


def parse_model(h: Harness, value) -> str:
    if not isinstance(value, str) or not MODEL_CHARS.fullmatch(value):
        raise Invalid(
            f"model {show_value(value)} must be 1 to 80 characters of letters, digits and ._:/-[]=, "
            "with no spaces, newlines or #"
        )
    if not h.model_form.fullmatch(value):
        raise Invalid(f"model {show_value(value)} is not a {h.id} model; use {h.model_form_text}")
    return value


def parse_effort(h: Harness, value) -> str:
    if value not in h.efforts:
        raise Invalid(f"effort {show_value(value)} is not one of {', '.join(h.efforts)} for {h.id}")
    return value


def parse_stage(name) -> str:
    if name in NOT_STAGES:
        raise Invalid(f"override {show_value(name)} refused: {NOT_STAGES[name]}")
    if name not in STAGES:
        raise Invalid(f"override {show_value(name)} is not a dispatched stage; use one of {', '.join(STAGES)}")
    return name


def parse_override(h: Harness, raw) -> Override:
    if not isinstance(raw, dict) or not raw or set(raw) - set(FIELDS):
        raise Invalid("a stage override sets model, effort or both, and nothing else")
    model = parse_model(h, raw["model"]) if "model" in raw else None
    effort = parse_effort(h, raw["effort"]) if "effort" in raw else None
    return Override(model, effort)


def parse_section(h: Harness, raw) -> Section:
    if not isinstance(raw, dict) or set(raw) - {"default", "stages"} or "default" not in raw:
        raise Invalid(f"the {h.id} section must have a default and may have stages, nothing else")
    default = raw["default"]
    if not isinstance(default, dict) or set(default) != set(FIELDS):
        raise Invalid(f"the {h.id} default must set both model and effort, and nothing else")
    stages_raw = raw.get("stages", {})
    if not isinstance(stages_raw, dict):
        raise Invalid(f"the {h.id} stages must be an object")
    stages = {parse_stage(k): parse_override(h, v) for k, v in stages_raw.items()}
    return Section(Choice(parse_model(h, default["model"]), parse_effort(h, default["effort"])), stages)


def parse_file(text: str) -> dict:
    """The harnesses map of a well-formed file. Sections are parsed only when used, so others pass through untouched."""
    try:
        data = json.loads(text)
    except ValueError as e:
        raise Invalid(f"not valid JSON ({e})")
    except RecursionError:
        raise Invalid("not valid JSON (nested too deep)")
    if not isinstance(data, dict) or set(data) != {"version", "harnesses"}:
        raise Invalid('the file must be an object with exactly "version" and "harnesses"')
    # type(), not isinstance: True and 1.0 both compare equal to 1.
    if type(data["version"]) is not int or data["version"] != VERSION:
        raise Invalid(f"version {show_value(data['version'])} is not {VERSION}")
    if not isinstance(data["harnesses"], dict) or not all(isinstance(v, dict) for v in data["harnesses"].values()):
        raise Invalid('"harnesses" must map each harness id to an object')
    return data["harnesses"]


def render_file(harnesses: dict) -> str:
    return json.dumps({"version": VERSION, "harnesses": harnesses}, indent=2) + "\n"


def base_dir() -> str:
    xdg = os.environ.get("XDG_CONFIG_HOME", "")
    # The XDG spec says a relative value is ignored.
    if xdg and os.path.isabs(xdg):
        # A trailing slash would make os.path.dirname return the folder itself instead of its parent.
        return xdg.rstrip("/") or "/"
    return os.path.join(os.path.expanduser("~"), ".config")


def setting_path() -> str:
    return os.path.join(base_dir(), FILE_REL)


def read_setting() -> sm.FileState:
    """The setting file's state, read through the same symlink-refusing path that apply uses."""
    try:
        base_fd = os.open(base_dir(), os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        return sm.FileState(FILE_REL, None, None, None)
    except OSError as e:
        return sm.FileState(FILE_REL, None, None, f"cannot open {base_dir()}: {e.strerror}")
    with sm.opened(base_fd):
        return sm.read_target(base_fd, FILE_REL)


def load_section(harness_id: str) -> Section:
    """The harness's parsed section. Raises Invalid with a reason that names the skill to run."""
    h = harness_for(harness_id)
    run = f"; run the {SKILL} skill"
    state = read_setting()
    if state.problem:
        raise Invalid(f"cannot read the model setting at {setting_path()}: {state.problem}{run}")
    if state.content is None:
        raise Invalid(f"no model setting at {setting_path()}{run}")
    try:
        harnesses = parse_file(state.content)
        if h.id not in harnesses:
            raise Invalid(f"no {h.id} section")
        return parse_section(h, harnesses[h.id])
    except Invalid as e:
        raise Invalid(f"the model setting at {setting_path()} is invalid: {e}{run}")


def rule_default() -> Optional[tuple]:
    """(agent model, effort) of the claude-code default for setup-machine's pstack rule, or None when unset or invalid."""
    try:
        section = load_section("claude-code")
    except Invalid:
        return None
    return HARNESSES["claude-code"].agent_model(section.default.model), section.default.effort


@dataclasses.dataclass(frozen=True)
class Desired:
    harness: Optional[Harness]
    section: Optional[Section]
    problems: list


def desired_from_args(args) -> Desired:
    problems = []
    try:
        h = harness_for(args.harness)
    except Invalid as e:
        return Desired(None, None, [str(e)])

    def attempt(fn, *a):
        try:
            return fn(*a)
        except Invalid as e:
            problems.append(str(e))
            return None

    model = attempt(parse_model, h, args.model)
    effort = attempt(parse_effort, h, args.effort)
    fields: dict = {}
    for item in args.override or []:
        key, sep, value = item.partition("=")
        stage_name, dot, field = key.partition(".")
        if not sep or not dot or field not in FIELDS:
            problems.append(f"override {show_value(item)} must be STAGE.model=VALUE or STAGE.effort=VALUE")
            continue
        stage = attempt(parse_stage, stage_name)
        if stage is None:
            continue
        if field in fields.setdefault(stage, {}):
            problems.append(f"override {stage}.{field} is given twice")
            continue
        fields[stage][field] = attempt(parse_model if field == "model" else parse_effort, h, value)
    if problems:
        return Desired(h, None, problems)
    stages = {s: Override(f.get("model"), f.get("effort")) for s, f in fields.items()}
    return Desired(h, Section(Choice(model, effort), stages), [])


def dir_mode(base_fd: int) -> tuple:
    """(mode or None when absent, problem or None) of the ai-workflow folder, never following a symlink."""
    try:
        st = os.stat(DIR_NAME, dir_fd=base_fd, follow_symlinks=False)
    except FileNotFoundError:
        return None, None
    except OSError as e:
        return None, f"cannot inspect {DIR_NAME}/: {e.strerror}"
    if stat.S_ISLNK(st.st_mode):
        return None, f"{DIR_NAME}/ is a symlink; writing the setting through it is unsafe"
    if not stat.S_ISDIR(st.st_mode):
        return None, f"{DIR_NAME} exists but is not a directory"
    return stat.S_IMODE(st.st_mode), None


def build_plan(args) -> list:
    base = base_dir()
    desired = desired_from_args(args)
    if desired.problems:
        return [Change(FILE_REL, "file", "refuse", p) for p in desired.problems]
    try:
        base_fd = os.open(base, os.O_RDONLY | os.O_DIRECTORY)
    except FileNotFoundError:
        base_fd = None
    except OSError as e:
        return [Change(base, "dir", "refuse", f"cannot open {base}: {e.strerror}")]
    changes = []
    if base_fd is None:
        if not os.path.isdir(os.path.dirname(base)):
            return [Change(base, "dir", "refuse", f"its parent {os.path.dirname(base)} does not exist")]
        changes.append(Change(base, "dir", "create", f"folder is absent; created at {DIR_MODE:04o}"))
        mode, state = None, sm.FileState(FILE_REL, None, None, None)
    else:
        with sm.opened(base_fd):
            mode, problem = dir_mode(base_fd)
            if problem:
                return [Change(f"{DIR_NAME}/", "dir", "refuse", problem)]
            state = sm.read_target(base_fd, FILE_REL)
    if mode is None:
        changes.append(Change(f"{DIR_NAME}/", "dir", "create", f"folder is absent; created at {DIR_MODE:04o}"))
    elif mode != DIR_MODE:
        changes.append(Change(f"{DIR_NAME}/", "dir", "chmod", f"mode is {mode:04o}; setting it to {DIR_MODE:04o}",
                              f"{mode:04o}", f"{DIR_MODE:04o}", mode=mode))
    changes.append(file_change(state, desired))
    return changes


def file_change(state: sm.FileState, desired: Desired) -> Change:
    fix = "fix it or move it aside, then run plan again"
    if state.problem:
        return Change(FILE_REL, "file", "refuse", f"{state.problem}; {fix}")
    harnesses = {}
    if state.content is not None:
        try:
            harnesses = dict(parse_file(state.content))
        except Invalid as e:
            return Change(FILE_REL, "file", "refuse", f"existing file is not a valid model setting: {e}; {fix}")
    harnesses[desired.harness.id] = desired.section.to_json()
    try:
        after = render_file(harnesses)
    except RecursionError:
        # Another harness's section passes through unparsed; a decoder that accepts deeper nesting than
        # json.dumps can write (Python 3.12) lands here instead of in parse_file.
        return Change(FILE_REL, "file", "refuse",
                      f"existing file is not a valid model setting: not valid JSON (nested too deep); {fix}")
    if state.content is None:
        return Change(FILE_REL, "file", "create", f"file is absent; written at {FILE_MODE:04o}", None, after)
    if state.content == after and state.mode == FILE_MODE:
        return Change(FILE_REL, "file", "unchanged", "already up to date")
    reasons = [] if state.content == after else ["content differs"]
    if state.mode != FILE_MODE:
        reasons.append(f"mode is {state.mode:04o}; rewritten at {FILE_MODE:04o}")
    return Change(FILE_REL, "file", "replace", "; ".join(reasons), state.content, after, mode=state.mode)


def no_effect_lines(h: Optional[Harness], section: Optional[Section]) -> list:
    """`[note]` lines for the values a stage subagent on this harness ignores; empty where it honours them all."""
    if h is None or section is None or h.no_effect is None:
        return []
    return [f"[note] no effect on {h.id}: {line}" for line in h.no_effect(section)]


def render_plan(changes: list, notes: tuple = ()) -> str:
    out = [f"setting dir: {os.path.join(base_dir(), DIR_NAME)}"]
    for c in changes:
        out.append(f"[{c.status}] {c.target}: {c.reason}")
        if c.kind == "file" and c.status in ("create", "replace") and c.before != c.after:
            out.append(sm.unified(c.target, c.before, c.after).rstrip("\n"))
    if not any(c.status in ACTIONABLE | BLOCKING for c in changes):
        out.append("nothing to change")
    out.extend(notes)
    out.append(f"plan digest: {sm.digest(changes, ACTIONABLE)}")
    return "\n".join(out) + "\n"


def cmd_plan(args) -> int:
    changes = build_plan(args)
    desired = desired_from_args(args)
    sys.stdout.write(render_plan(changes, tuple(no_effect_lines(desired.harness, desired.section))))
    return 2 if any(c.status in BLOCKING for c in changes) else 0


def cmd_apply(args) -> int:
    changes = build_plan(args)
    if sm.digest(changes, ACTIONABLE) != args.plan:
        print("state changed since the plan you approved; run plan again", file=sys.stderr)
        return 3
    refused = [c for c in changes if c.status in BLOCKING]
    if refused:
        for c in refused:
            print(f"refused: {c.target}: {c.reason}")
        print("nothing was applied; fix each refusal and run plan again")
        return 2
    todo = {c.target: c for c in changes if c.status in ACTIONABLE}
    if not todo:
        print("nothing to change")
        return 0
    base = base_dir()
    setting_dir = os.path.join(base, DIR_NAME)
    undo = []
    run = None
    with contextlib.ExitStack() as stack:
        try:
            if base in todo:
                os.mkdir(base, DIR_MODE)
                undo.append(("rmdir", base, lambda: os.rmdir(base)))
            base_fd = stack.enter_context(sm.opened(os.open(base, os.O_RDONLY | os.O_DIRECTORY)))
            if base in todo:
                os.fchmod(base_fd, DIR_MODE)
            if f"{DIR_NAME}/" in todo and todo[f"{DIR_NAME}/"].status == "create":
                os.mkdir(DIR_NAME, DIR_MODE, dir_fd=base_fd)
                undo.append(("rmdir", f"{DIR_NAME}/", lambda: os.rmdir(DIR_NAME, dir_fd=base_fd)))
            dir_fd = stack.enter_context(sm.opened(sm.open_dir(base_fd, DIR_NAME)))
            old = stat.S_IMODE(os.fstat(dir_fd).st_mode)
            if old != DIR_MODE:
                os.fchmod(dir_fd, DIR_MODE)
                undo.append(("chmod", f"{DIR_NAME}/", lambda: os.fchmod(dir_fd, old)))
                print(f"set {setting_dir} to {DIR_MODE:04o}")
            if FILE_REL in todo:
                run = sm.Apply(setting_dir, dir_fd, stack, write_mode=FILE_MODE)
                run.file(dataclasses.replace(todo[FILE_REL], target=FILE_NAME))
        except BaseException as e:
            old_handlers = {s: signal.signal(s, signal.SIG_IGN) for s in (signal.SIGINT, signal.SIGTERM)}
            try:
                for note in run.rollback() if run else []:
                    print(note)
                for action, target, fn in reversed(undo):
                    try:
                        fn()
                        print(f"rolled back: {action} {target}")
                    except OSError as err:
                        print(f"could not roll back {action} {target}: {sm.describe(err)}")
            finally:
                for s, handler in old_handlers.items():
                    signal.signal(s, handler)
            stamp = run.backups.stamp if run else None
            kept = f"; backups kept in {os.path.join(setting_dir, sm.BACKUP_DIR, stamp)}" if stamp else ""
            if isinstance(e, (OSError, SetupError)):
                raise SetupError(f"apply failed: {sm.describe(e)}; rolled back the changes listed above{kept}")
            sys.stdout.flush()
            print(f"model-setting: interrupted; rolled back the changes listed above{kept}", file=sys.stderr)
            raise
    return 0


def cmd_show(args) -> int:
    state = read_setting()
    if state.problem:
        print(f"model-setting: cannot read {setting_path()}: {state.problem}", file=sys.stderr)
        return 1
    if state.content is None:
        print(f"no model setting at {setting_path()}")
        return 0
    print(f"setting: {setting_path()}")
    sys.stdout.write(state.content if state.content.endswith("\n") else state.content + "\n")
    return 0


def cmd_resolve(args) -> int:
    try:
        h = harness_for(args.harness)
        if args.stage != "default":
            parse_stage(args.stage)
    except Invalid as e:
        print(f"model-setting: {e}", file=sys.stderr)
        return 2
    try:
        section = load_section(h.id)
    except Invalid as e:
        print(f"model-setting: {e}", file=sys.stderr)
        return 1
    choice = section.default if args.stage == "default" else section.resolve(args.stage)
    print(f"model={choice.model}")
    print(f"effort={choice.effort}")
    print(f"agent_model={h.agent_model(choice.model)}")
    return 0


def cmd_notes(args) -> int:
    """The no-effect lines for the saved setting, which the orchestrator shows once per feature before dispatch."""
    try:
        h = harness_for(args.harness)
    except Invalid as e:
        print(f"model-setting: {e}", file=sys.stderr)
        return 2
    try:
        section = load_section(h.id)
    except Invalid as e:
        print(f"model-setting: {e}", file=sys.stderr)
        return 1
    lines = no_effect_lines(h, section)
    print("\n".join(lines) if lines else f"every value in the {h.id} setting applies")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(prog="model_setting.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("show")
    r = sub.add_parser("resolve")
    r.add_argument("harness")
    r.add_argument("stage", help=f"one of {', '.join(STAGES)}, or default")
    sub.add_parser("notes").add_argument("harness")
    for name in ("plan", "apply"):
        p = sub.add_parser(name)
        p.add_argument("harness")
        p.add_argument("--model", required=True)
        p.add_argument("--effort", required=True)
        p.add_argument("--override", action="append", metavar="STAGE.FIELD=VALUE",
                       help="model or effort for one stage; repeat for more")
        if name == "apply":
            p.add_argument("--plan", required=True, metavar="DIGEST", help="digest printed by `plan`")
    args = parser.parse_args(argv)
    commands = {"show": cmd_show, "resolve": cmd_resolve, "notes": cmd_notes, "plan": cmd_plan, "apply": cmd_apply}
    signal.signal(signal.SIGTERM, sm.raise_terminated)
    try:
        return commands[args.cmd](args)
    except SetupError as e:
        sys.stdout.flush()
        print(f"model-setting: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        sys.stdout.flush()
        print(f"model-setting: {sm.describe(e)}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    except sm.Terminated:
        return 143


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
