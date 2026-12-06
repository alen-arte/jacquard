# Jacquard cloud sync, sourced by cloud.sh: the checks on what a cloud branch would write into a repo here, run before
# bring.sh lets git write anything. code_runs names what would run or instruct on this computer (the user may say
# yes to it); no_overwrite refuses what would replace or delete something git does not follow here (never accepted).
# Needs common.sh (die, plain, capped, lower).

# hooks_dir: the folder git runs this repo's hooks from, when core.hooksPath puts it inside the repo: from the top,
# lower case, without ./ or a trailing /. Nothing when it is not set or points outside.
hooks_dir() {
  _hp="$(git config core.hooksPath 2>/dev/null || true)"
  case "$_hp" in "~/"*) _hp="$HOME/${_hp#"~/"}" ;; esac
  case "$_hp" in "$(pwd -P)"/*) _hp="${_hp#"$(pwd -P)"/}" ;; "$(pwd)"/*) _hp="${_hp#"$(pwd)"/}" ;; /*|~*) _hp="" ;; esac
  while :; do case "$_hp" in ./*) _hp="${_hp#./}" ;; */) _hp="${_hp%/}" ;; *) break ;; esac; done
  lower "$_hp"
}

# code_runs <base> <tip>: the changes from base to tip that run code or give Claude instructions here, on their own:
# at the next session start, commit, check, package-manager command, cd into the folder (direnv, mise, nix), or
# opening of the folder in an editor. Also any script, anything made executable (at any level: that is what still
# catches a hook moved into some other folder), any link or nested repository, and any name git has to quote (it could
# hide one of the others). hooks/ folders count only at the top, plus the one git runs hooks from. One line, plain;
# nothing when none. Matched in lower case, for case-insensitive disks.
code_runs() {
  git -c core.quotePath=false diff --raw --no-renames "$1" "$2" | awk -F '\t' -v hp="$(hooks_dir)" '
    { split($1, m, " "); f = $2; l = tolower(f) }
    substr(f, 1, 1) == "\"" || m[1] ~ /^:(120000|160000|100755)$/ || m[2] ~ /^(120000|160000|100755)$/ { print f; next }
    l ~ /^\.?(git-?)?hooks\// || (hp != "" && (l == hp || index(l, hp "/") == 1)) || l ~ /^\.github\/(workflows|actions)(\/|$)/ { print f; next }
    l ~ /(^|\/)(\.(claude|husky|vscode|devcontainer|githooks|idea|cursor|zed|yarn|mise|cargo|mvn)|gradle\/wrapper|requirements)\// { print f; next }
    # package managers and builds an install or an editor runs
    l ~ /(^|\/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|bunfig\.toml|\.pnp\.(cjs|loader\.mjs)|\.npmrc|\.yarnrc[^\/]*|\.pnpmfile\.cjs|makefile|gemfile|setup\.py|setup\.cfg|pyproject\.toml|requirements[^\/]*\.txt|pipfile(\.lock)?|poetry\.lock|uv\.lock|cargo\.toml|build\.rs|(build|settings)\.gradle[^\/]*|pom\.xml|cmakelists\.txt|[^\/]*\.cmake)$/ { print f; next }
    # commits, checks, cd into the folder, the editor, Claude
    l ~ /(^|\/)(\.gitattributes|\.gitmodules|\.lfsconfig|\.pre-commit-config\.yaml|\.?lefthook(-local)?\.ya?ml|\.lintstagedrc[^\/]*|\.huskyrc[^\/]*|\.simple-git-hooks[^\/]*|conftest\.py|noxfile\.py|tox\.ini|pytest\.ini|\.envrc|\.?mise\.toml|(flake|shell|devenv)\.nix|\.devcontainer\.json|[^\/]*\.code-workspace|[^\/]*\.config\.(js|ts|mjs|cjs|mts|cts)|\.[^\/]*rc\.(js|ts|mjs|cjs|mts|cts)|claude[^\/]*\.md|\.mcp\.json)$/ { print f; next }
    l ~ /\.(sh|bash|zsh|ps1)$/ { print f }
  ' | plain | sort -u | tr '\n' ' '
}

# spec <path>: the path as a pathspec taken as is, any case when this repo ignores case
spec() { if [ "$(git config --bool core.ignorecase 2>/dev/null)" = true ]; then printf ':(literal,icase)%s' "$1"; else printf ':(literal)%s' "$1"; fi; }
# tracked <path>: git follows that path here (a file, a link, or a folder holding followed files)
tracked() { git ls-files --error-unmatch -- "$(spec "$1")" >/dev/null 2>&1; }
# unfollowed <path>: something at that path, or under it, that git does not follow: new or ignored
unfollowed() { [ -n "$(git ls-files -o --directory -- "$(spec "$1")" 2>/dev/null)" ]; }

# overwrites <tip>: run where the tip is about to come in. The files the tip has and HEAD does not that git would
# write over something it does not follow here (an ignored or new file, or a folder holding one), or through a link
# or a file where the tip needs a folder (the local folder's link), or that this computer keeps out of git (ignored
# here: once followed, local content would be committed). A name git quotes for a " or a \ is read back; one it quotes
# for a control character cannot be checked: it counts. One per line, as git writes it.
overwrites() {
  git -c core.quotePath=false diff --name-only --no-renames --diff-filter=A HEAD "$1" | while IFS= read -r _f; do
    _rest="$_f"
    case "$_f" in \"*)
      _rest="${_f#\"}"; _rest="${_rest%\"}"
      if printf '%s' "$_rest" | grep -q '\\[^"\\]'; then printf '%s\n' "$_f"; continue; fi
      _rest="$(printf '%s' "$_rest" | sed 's/\\\(["\\]\)/\1/g')" ;;
    esac
    git check-ignore --no-index -q -- "$_rest" 2>/dev/null && { printf '%s\n' "$_f"; continue; }
    _p=""
    while :; do
      _part="${_rest%%/*}"; _p="${_p:+$_p/}$_part"
      if [ "$_part" = "$_rest" ]; then
        if [ -e "$_p" ] || [ -L "$_p" ]; then unfollowed "$_p" && printf '%s\n' "$_f"; fi
        break
      fi
      _rest="${_rest#*/}"
      if [ -L "$_p" ] || { [ -e "$_p" ] && [ ! -d "$_p" ]; }; then tracked "$_p" || printf '%s\n' "$_f"; break; fi
      [ -d "$_p" ] || break   # nothing here from this folder down
    done
  done | sort -u
}

# no_overwrite <tip> <what comes>: stops, naming them, when the tip would write over a file git does not follow here
no_overwrite() {
  _o="$(overwrites "$1")"
  [ -n "$_o" ] || return 0
  printf '✗ %s would write over files here that git does not follow (ignored, or new and never committed), start following a file this computer keeps out of git, or bring a name that cannot be checked:\n%s\n' \
    "$2" "$(printf '%s\n' "$_o" | plain | capped)" >&2
  die "nothing done. Show them to the user. If one is this project's local folder or holds keys or settings, the cloud should not bring it. To take the cloud's version instead, move yours out of the way first"
}
