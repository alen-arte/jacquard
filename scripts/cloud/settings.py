# Jacquard cloud sync: a cloud session's permissions. One source, the computer's settings.local.json; one floor, the
# kit's permission template at the kit's version. The project's cloud-session.json carries only the project's own rules,
# so a file rewritten in the cloud can add rules but never take the kit's away, and never sets a hook.
# Usage:
#   settings.py json <settings.local.json> <template> <owner/repo> <local folder> <kit version> <project>
#       prints the project's cloud-session.json (cloud.sh setup, on the computer)
#   settings.py normal <cloud-session.json> <project>
#       prints the file, checked and rewritten as plain JSON (cloud.sh setup-script embeds that, never the raw file)
#   settings.py write <cloud-session.json> <settings.json> <project> <template> <project folder>
#       writes a cloud session's user settings (the environment's script, in the cloud, with the attached repo it
#       found). Refuses a file or a folder it cannot trust: exit 1, nothing written.
#   settings.py folder <project folder> <local folder>
#       exit 0 if the folder rule takes them, 1 if not (the tests compare it with common.sh › cloud_folder_ok)
import json, re, sys

PROJECT = re.compile(r"[a-z0-9][a-z0-9._-]*\Z")
LOCAL = re.compile(r"[A-Za-z0-9._-]+\Z")
TOOL_DIRS = {".git", ".github", ".claude", ".husky", ".vscode", ".devcontainer", ".config", ".cache"}  # common-core.sh › local_ok
REPO = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\Z")
KIT = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+\Z")
# the attached repo's folder, put in the session start's command as it is: a full path of plain parts, none
# starting with a dot
FOLDER = re.compile(r"(/[A-Za-z0-9_-][A-Za-z0-9._-]*)+\Z")
LAYER_FOLDER = "jacquard-personal"   # the personal layer's folder among the attached repos
RULE = re.compile(r"[A-Za-z]+(\([^\n\r]*\))?\Z")                         # Tool or Tool(…), one line
# not a command of the project's own: a path of this computer (home, absolute), a URL, a domain, an address, a token
NOT_A_COMMAND = re.compile(r"~/|//|/home/|/Users/|://|domain:|@|[A-Za-z0-9_-]{32,}")
# a command rule naming an absolute path (a / not right after a letter, digit, ".", "_" or "-": /opt, --file=/srv,
# KEY=/var, '/x', */x) or a Windows drive: a path of this computer. Edit and Read rules are left to NOT_A_COMMAND:
# there a single leading / is the project's own folder
ABSOLUTE_IN_COMMAND = re.compile(r"Bash\(.*(?:(?<![A-Za-z0-9._-])/|[A-Za-z]:\\)")
PROTECTED = "protected-push.sh"   # a protected push goes from the computer, where the push guard runs
# what a cloud session never edits: the kit, its own settings and instructions, the file that set them
# and, since a rule written /path names the session's folder there, not the repo: git's own folder, the guard's
# hook, the Away marker, wherever they are (the marker also by the layer's path, which an allow rule opens)
FIXED_DENY = ["Edit(~/.claude/settings.json)", "Edit(~/.claude/CLAUDE.md)", "Edit(~/.claude/skills/**)",
              "Edit(~/.claude/agents/**)", "Edit(**/cloud-session.json)", f"Bash(*{PROTECTED}*)",
              "Edit(**/.git/**)", "Edit(**/.husky/pre-push)", "Edit(**/.husky/_/**)", "Edit(**/away/.away-active)",
              "Edit(~/repos/jacquard-personal/projects/*/away/.away-active)"]
# for the same reason, the repo's own settings (they can carry hooks) ask wherever the repo is
FIXED_ASK = ["Edit(**/.claude/**)"]


def refuse(why):
    print(f"settings.py: {why}: nothing written", file=sys.stderr)
    sys.exit(1)


def local_ok(name):
    """common.sh › cloud_local_ok: plain characters, never a tool's folder, no leading dot but .jacquard's."""
    return bool(LOCAL.match(name)) and name not in (".", "..") and name.lower() not in TOOL_DIRS \
        and (name == ".jacquard" or not name.startswith("."))


def floor(template, local, project):
    """The template's permissions, env and hooks, filled in for this project; placeholder entries left out."""
    text = open(template).read().replace("{{LOCAL_FOLDER}}", local).replace("{{PROJECT_SLUG}}", project) \
        .replace("{{PERSONAL_PROJECT_FOLDER}}", f"~/repos/jacquard-personal/projects/{project}")
    t = json.loads(text)
    perms = t.get("permissions", {})
    for k in ("allow", "ask", "deny", "additionalDirectories"):
        perms[k] = [r for r in perms.get(k, []) if "{{" not in r]
    return t


def own_rules(rules, kit_rules):
    """The project's own command rules: not the kit's, nothing about this computer's paths, no URL, domain or token."""
    return [r for r in dict.fromkeys(rules) if isinstance(r, str) and RULE.match(r) and r not in kit_rules
            and not NOT_A_COMMAND.search(r) and not ABSOLUTE_IN_COMMAND.match(r)]


def to_json(src, template, repo, local, kit, project):
    if not REPO.match(repo) or not local_ok(local) or not KIT.match(kit) or not PROJECT.match(project):
        refuse("unusual repo, local folder, kit version or project name")
    try:
        perms = json.load(open(src)).get("permissions", {})
    except FileNotFoundError:
        perms = {}
    kit_perms = floor(template, local, project)["permissions"]   # filled as this project's, so its kit rules match
    kept = [r for r in perms.get("deny", []) if isinstance(r, str) and r not in kit_perms["deny"]
            and r not in own_rules([r], kit_perms["deny"])]
    if kept:   # a deny rule that stays here leaves the cloud without it: said every time
        print("deny rules that stay on this computer (they name its paths, an address or a token), so cloud sessions "
              "do not have them: " + ", ".join(kept), file=sys.stderr)
    print(json.dumps({"repo": repo, "local": local, "kit": kit,
                      "permissions": {k: own_rules(perms.get(k, []), kit_perms[k]) for k in ("deny", "ask")}},
                     indent=2, ensure_ascii=False))


def load(src, project):
    """A cloud-session.json that passes every check, or refuse."""
    try:
        d = json.load(open(src))
    except (OSError, ValueError):
        refuse("cloud-session.json cannot be read")
    if not isinstance(d, dict) or not PROJECT.match(project):
        refuse("unusual cloud-session.json or project name")
    repo, local, kit, perms = d.get("repo"), d.get("local"), d.get("kit"), d.get("permissions")
    if not (isinstance(repo, str) and REPO.match(repo)) or not (isinstance(local, str) and local_ok(local)) \
            or not (isinstance(kit, str) and KIT.match(kit)) or not isinstance(perms, dict):
        refuse("unusual repo, local folder, kit version or permissions")
    for k in ("deny", "ask"):
        rules = perms.get(k, [])
        if not isinstance(rules, list) or not all(isinstance(r, str) and RULE.match(r) for r in rules):
            refuse(f"the {k} rules are not a list of rules")
    return d


def folder_ok(folder, local):
    """common.sh › cloud_folder_ok: a full path of plain parts, none starting with a dot, never the layer's folder;
    and a local folder not named like it or the layer (the session's folder may hold all three)."""
    if not FOLDER.match(folder):
        return False
    name = folder.rsplit("/", 1)[1]
    return name != LAYER_FOLDER and local not in (name, LAYER_FOLDER)


def write(src, dst, project, template, folder):
    d = load(src, project)
    local, perms = d["local"], d["permissions"]
    if not folder_ok(folder, local):
        refuse("unusual project folder, or a local folder named like an attached repo")
    t = floor(template, local, project)
    p = t["permissions"]
    ask = p["ask"] + perms.get("ask", [])
    p["deny"] = list(dict.fromkeys(p["deny"] + FIXED_DENY + [r for r in ask if PROTECTED in r] + perms.get("deny", [])))
    p["ask"] = list(dict.fromkeys([r for r in ask if PROTECTED not in r] + FIXED_ASK))
    t.setdefault("env", {})["JACQUARD_LOCAL_DIR"] = local   # common-core.sh › local_folder: no CLAUDE.local.md there
    t["hooks"]["SessionStart"] = [{"hooks": [{"type": "command", "timeout": 20,
        "command": f"sh \"$HOME/.claude/jacquard/scripts/cloud/bootstrap.sh\" '{local}' '{project}' '{folder}'"}]}]
    with open(dst, "w") as f:
        json.dump(t, f, indent=2, ensure_ascii=False)


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 7 and a[0] == "json":
        to_json(*a[1:])
    elif len(a) == 6 and a[0] == "write":
        write(*a[1:])
    elif len(a) == 3 and a[0] == "folder":   # tests: the folder rule alone, exit 0 or 1, as cloud_folder_ok answers
        sys.exit(0 if folder_ok(a[1], a[2]) else 1)
    elif len(a) == 3 and a[0] == "normal":   # the file as checked JSON, rewritten: what setup-script embeds
        print(json.dumps(load(a[1], a[2]), indent=2, ensure_ascii=False))
    else:
        print(__doc__ or "usage: settings.py json … | write …", file=sys.stderr)
        sys.exit(2)
