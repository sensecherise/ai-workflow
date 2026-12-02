#!/bin/bash
# Shows each safeguard of `--autoupdate-only` is tested: reverts it in a copy of setup_machine.py and expects
# tests/autoupdate/check.sh to fail. Prints the failing cases per mutation; exits non-zero if one survives.
# Usage: tests/autoupdate/mutations.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SRC=$HERE/../../plugins/ai-workflow/skills/setup-machine/setup_machine.py
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/autoupdate-mutations.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
survived=0

# Writes one mutated copy per safeguard as $ROOT/<n>-<name>.py; fails if a pattern is not found exactly once.
python3 -I - "$SRC" "$ROOT" <<'PY' || { echo "ERROR: a mutation no longer applies"; rm -rf "$ROOT"; exit 1; }
import os, sys
src, root = sys.argv[1:3]
MUTATIONS = [
    ("size-cap", "MAX_JSON_BYTES = 1 << 20", "MAX_JSON_BYTES = 1 << 40"),
    ("depth-cap", "MAX_JSON_DEPTH = 64", "MAX_JSON_DEPTH = 10**9"),
    ("object-check", '    if not isinstance(data, dict):\n        return state, None, "is not a JSON object"',
     '    if False:\n        return state, None, "is not a JSON object"'),
    ("invalid-json", '    except ValueError:\n        return state, None, "is not valid JSON"', "    except ValueError:\n        raise"),
    ("symlink-refusal", "os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)",
     "os.open(name, os.O_RDONLY | os.O_NONBLOCK, dir_fd=dir_fd)"),
    ("digest-check", "    if digest(changes) != args.plan:", "    if False:"),
    ("backup", '        if c.status == "replace":\n            print(f"backed up', '        if False:\n            print(f"backed up'),
    ("indent-kept", '    indent = re.search(r"\\n([ \\t]+)\\S", before)', '    indent = re.search(r"\\n([ \\t]+)\\S", "\\n  x")'),
    ("source-kept", 'markets[MARKETPLACE] = {**entry, "autoUpdate": True}',
     'markets[MARKETPLACE] = {"source": MARKETPLACE_SOURCE, "autoUpdate": True}'),
    ("registered-source", '    if isinstance(source, dict) and isinstance(source.get("source"), str):', "    if False:"),
    ("claude-config-dir", 'raw = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join', "raw = os.path.join"),
    ("new-file-0600", "None, after, mode=0o600, detail=detail)", "None, after, mode=0o644, detail=detail)"),
    ("env-never-printed", '            out.extend(c.detail if c.status in ("create", "replace") else ())',
     "            out.append(unified(c.target, c.before, c.after))"),
    ("source-fields-masked", "            if k in SHOWN_SOURCE_FIELDS and isinstance(v, str):", "            if True:"),
    ("entry-fields-masked", 'view[k] = source_view(v) if k == "source" else v if k == "autoUpdate" and isinstance(v, bool) else "***"',
     'view[k] = source_view(v) if k == "source" else v'),
    ("no-secret-copy", "        if refusal:", "        if False:"),
    ("secret-headers", '    if any(k in source for k in SECRET_SOURCE_FIELDS):\n        return "carries',
     '    if False:\n        return "carries'),
    ("crlf-kept", '    return text.replace("\\n", "\\r\\n") if "\\r\\n" in before else text', "    return text"),
    ("bom-refused", '    if state.content.startswith(BOM):\n        return state, None, "starts with a byte-order mark"',
     '    if False:\n        return state, None, "starts with a byte-order mark"'),
    ("read-only-refused", "    if state.mode is not None and not state.mode & stat.S_IWUSR:", "    if False:"),
    ("null-entry-refused", "    absent = MARKETPLACE not in markets", "    absent = markets.get(MARKETPLACE) is None"),
    ("shown-locator-stripped", '            return urllib.parse.urlunsplit((parts.scheme, parts.netloc, parts.path, "", ""))',
     "            return value"),
    ("shown-locator-used", 'view[k] = shown_locator(k, v) if k in ("repo", "url") else v', "view[k] = v"),
    ("locator-checked-for-copy", 'bad = [source[k] for k in ("repo", "url") if isinstance(source.get(k), str) and not plain_locator(k, source[k])]',
     "bad = []"),
    ("at-sign-not-plain", '        return "@" not in value', "        return True"),
    ("at-in-path-not-plain", '    if "@" in parts.path:\n        return False', "    if False:\n        return False"),
    ("scp-like-allowed", "    if SCP_LIKE.fullmatch(value):\n        return True", "    if False:\n        return True"),
    ("scp-any-user", 'SCP_LIKE = re.compile(r"[A-Za-z0-9._-]+@', 'SCP_LIKE = re.compile(r"git@'),
    ("network-url-required", "return bool(parts.scheme and parts.netloc) and plain_user", "return plain_user"),
    ("query-not-plain", '    if "?" in value or "#" in value:', '    if "#" in value:'),
    ("fragment-not-plain", '    if "?" in value or "#" in value:', '    if "?" in value:'),
    ("file-url-allowed", '    if parts.scheme == "file" and not parts.netloc:', "    if False:"),
    ("ssh-only-user", "parts.scheme in SSH_SCHEMES and bool(", "bool("),
    ("plain-user-only", "bool(PLAIN_USER.fullmatch(user))", "True"),
    ("credential-reason", "    if any(credential_form(v) for v in bad):", "    if False:"),
    ("ssh-scheme-aliases", 'SSH_SCHEMES = ("ssh", "git+ssh", "ssh+git")', 'SSH_SCHEMES = ("ssh",)'),
    ("file-empty-path", "        return bool(parts.path)", "        return True"),
    ("cred-ssh-user", "return parts.password is not None or parts.scheme not in SSH_SCHEMES",
     "return parts.password is not None or True"),
    ("cred-password", "return parts.password is not None or parts.scheme not in SSH_SCHEMES",
     "return parts.scheme not in SSH_SCHEMES"),
    ("cred-scp-password", "or SCP_PASSWORD.match(value):", "or False:"),
    ("cred-linear", "or SCP_PASSWORD.match(value):", 'or re.search(r"(?:^|/)[^/@]*:[^/@]*@", value):'),
    ("cred-repo-unparsable", "    except ValueError:\n        return False\n    if \"@\" not in parts.netloc:",
     "    except TypeError:\n        return False\n    if \"@\" not in parts.netloc:"),
    ("neutral-reason", "can't be shown safely, so it is not copied\" if bad", "carries credentials, which are never copied\" if bad"),
    ("bad-url-entry-refused", '    elif url_invalid(entry["source"]):', "    elif False:"),
    ("bad-url-registered-refused", "        if url_invalid(source):", "        if False:"),
    ("bad-url-caught", "        urllib.parse.urlsplit(url).port\n    except ValueError:\n        return True",
     "        urllib.parse.urlsplit(url).port\n    except TypeError:\n        return True"),
    ("already-on-check", '    elif entry.get("autoUpdate") is True:', "    elif False:"),
]
text = open(src).read()
for n, (name, old, new) in enumerate(MUTATIONS, 1):
    if text.count(old) != 1:
        sys.exit(f"{name}: pattern found {text.count(old)} times")
    open(os.path.join(root, f"{n:02d}-{name}.py"), "w").write(text.replace(old, new))
PY

for copy in "$ROOT"/*.py; do
  name=$(basename "$copy" .py); name=${name#*-}
  out=$(bash "$HERE/check.sh" "$copy" 2>&1)
  if [ $? = 0 ]; then
    echo "SURVIVED  $name"; survived=$((survived + 1))
  else
    echo "KILLED  $name: $(echo "$out" | sed -n 's/^FAIL  \([^ ]*\).*/\1/p' | tr '\n' ' ')"
  fi
done

rm -rf "$ROOT"
echo "$survived survived"
[ $survived = 0 ]
