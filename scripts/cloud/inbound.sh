# Jacquard cloud sync, sourced by cloud.sh: the checks on what a cloud branch would write into a repo here, run before
# bring.sh lets git write anything. code_runs and unignores name what the user may say yes to; no_overwrite refuses
# what would replace, delete or start following something git does not follow here (never accepted).
# Needs common.sh (plain, capped, lower) and cloud.sh's tmpd.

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
    l ~ /(^|\/)(\.(claude|husky|vscode|devcontainer|githooks|idea|cursor|zed|yarn|mise|cargo|mvn)|gradle\/wrapper)\// { print f; next }
    # package managers and builds an install or an editor runs
    l ~ /(^|\/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|bunfig\.toml|\.pnp\.(cjs|loader\.mjs)|\.npmrc|\.yarnrc[^\/]*|\.pnpmfile\.cjs|makefile|gemfile|composer\.json|setup\.py|setup\.cfg|pyproject\.toml|requirements[^\/]*\.txt|requirements\/[^\/]*\.(txt|in)|pipfile(\.lock)?|poetry\.lock|uv\.lock|uv\.toml|cargo\.toml|build\.rs|(build|settings)\.gradle[^\/]*|pom\.xml|cmakelists\.txt|[^\/]*\.cmake)$/ { print f; next }
    # commits, checks, cd into the folder, the editor, Claude
    l ~ /(^|\/)(\.gitattributes|\.gitmodules|\.lfsconfig|\.pre-commit-config\.yaml|\.?lefthook(-local)?\.(ya?ml|jsonc?|toml)|\.lintstagedrc[^\/]*|\.huskyrc[^\/]*|\.simple-git-hooks[^\/]*|conftest\.py|noxfile\.py|tox\.ini|pytest\.ini|\.envrc|\.?mise(\.local)?\.toml|(flake|shell|devenv|default)\.nix|\.devcontainer\.json|[^\/]*\.code-workspace|[^\/]*\.config\.(js|ts|mjs|cjs|mts|cts)|\.[^\/]*rc\.(js|ts|mjs|cjs|mts|cts)|claude[^\/]*\.md|\.mcp\.json)$/ { print f; next }
    l ~ /\.(sh|bash|zsh|ps1)$/ { print f }
  ' | plain | sort -u | tr '\n' ' '
}

# spec <path>: the path as a pathspec taken as is, any case when this repo ignores case (_ic, read by the caller)
spec() { if [ "${_ic:-}" = true ]; then printf ':(literal,icase)%s' "$1"; else printf ':(literal)%s' "$1"; fi; }
# tracked <path>: git follows that path here (a file, a link, or a folder holding followed files)
tracked() { git ls-files --error-unmatch -- "$(spec "$1")" >/dev/null 2>&1; }
# unfollowed <path>: something at that path, or under it, that git does not follow: new or ignored
unfollowed() { [ -n "$(git ls-files -o --directory -- "$(spec "$1")" 2>/dev/null)" ]; }

# unignores <base> <tip>: each .gitignore that base to tip changes so something ignored here may stop being ignored
# (a line taken out, a ! line added), with the files that .gitignore ignores here now: those would show as new, and
# the next git add would commit them. One line, plain; nothing when none.
unignores() {
  _ic="$(git config --bool core.ignorecase 2>/dev/null || true)"
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" | grep -E '(^|/)\.gitignore$' | while IFS= read -r _g; do
    git diff --no-ext-diff --no-textconv -U0 "$1" "$2" -- "$(spec "$_g")" | grep -qE '^-[^-#[:space:]]|^\+!' || continue
    _i="$(git ls-files -o -i --exclude-standard --directory -- "$(spec "$(dirname "$_g")")" | git check-ignore --no-index -v --stdin 2>/dev/null |
      awk -F '\t' -v g="$_g:" 'index($1, g) == 1 { print $2 }' | plain | capped 5 | sed 's/^  //' | tr '\n' ' ')"
    [ -z "$_i" ] || printf '%s (it ignores now: %s)\n' "$_g" "${_i% }"
  done | plain | tr '\n' ' '
}

# in_the_way <path>: why git would write that path over something it does not follow here, or nothing: a file there,
# or under a folder there, that git does not follow; or a link or a file where the path needs a folder
in_the_way() {
  _rest="$1"; _p=""
  while :; do
    _part="${_rest%%/*}"; _p="${_p:+$_p/}$_part"
    if [ "$_part" = "$_rest" ]; then
      if [ -e "$_p" ] || [ -L "$_p" ]; then unfollowed "$_p" && echo "a file here git does not follow"; fi
      return 0
    fi
    _rest="${_rest#*/}"
    if [ -L "$_p" ] || { [ -e "$_p" ] && [ ! -d "$_p" ]; }; then tracked "$_p" || echo "through a link or a file here"; return 0; fi
    [ -d "$_p" ] || return 0   # nothing here from this folder down
  done
}

# overwrites <tip> [<base>]: run where the tip is about to come in. The files the tip has and HEAD does not that git
# would write over something it does not follow here (in_the_way), or that this computer keeps out of git (ignored
# here: once followed, local content would be committed). With base (a merge), only the paths the tip changed from
# base: a merge leaves the others as they are here. A name git quotes for a " or a \ is read back; one it quotes for a
# control character cannot be checked: it counts. One "<cause>: <path>" per line.
overwrites() {
  _ic="$(git config --bool core.ignorecase 2>/dev/null || true)"
  git -c core.quotePath=false diff --name-only --no-renames --diff-filter=A HEAD "$1" | sort > "$tmpd/added"
  if [ -n "${2:-}" ]; then git -c core.quotePath=false diff --name-only --no-renames "$2" "$1" | sort | comm -12 "$tmpd/added" - > "$tmpd/cand"
  else cp "$tmpd/added" "$tmpd/cand"; fi
  : > "$tmpd/rest"
  {
    while IFS= read -r _f; do
      case "$_f" in \"*)
        _f="${_f#\"}"; _f="${_f%\"}"
        if printf '%s' "$_f" | grep -q '\\[^"\\]'; then printf 'a name that cannot be checked: %s\n' "$_f"; continue; fi
        _f="$(printf '%s' "$_f" | sed 's/\\\(["\\]\)/\1/g')" ;;
      esac
      _why="$(in_the_way "$_f")"
      if [ -n "$_why" ]; then printf '%s: %s\n' "$_why" "$_f"; else printf '%s\n' "$_f" >> "$tmpd/rest"; fi
    done < "$tmpd/cand"
    # one check-ignore for the rest; ./ keeps a name that starts with a colon from reading as a pathspec
    sed 's|^|./|' "$tmpd/rest" | tr '\n' '\000' | git check-ignore --no-index --stdin -z 2>/dev/null | tr '\000' '\n' |
      sed 's|^\./||; s|^|ignored on this computer: |'
  } | sort -u
}

# no_overwrite <tip> <what comes> [<base>]: 0 when the tip writes over nothing git does not follow here (overwrites);
# else names each file with its cause and the step that serves it, and returns 1: the caller says what was done
no_overwrite() {
  _o="$(overwrites "$1" "${3:-}")"
  [ -n "$_o" ] || return 0
  {
    printf '✗ %s would write over, or start following, files git does not follow here:\n' "$2"
    printf '%s\n' "$_o" | plain | capped
    echo "Show them to the user. What serves each:"
    case "$_o" in *"a file here git does not follow: "*)
      echo "  · a file here git does not follow (new, or ignored like a keys file): it stays as it is. To take the cloud's version, the user moves theirs out of the way first (an ignored one then stops as ignored on this computer, below); if it holds keys or settings, the cloud should not bring it" ;; esac
    case "$_o" in *"ignored on this computer: "*)
      echo "  · ignored on this computer: git would start following a path this computer keeps out of git, and what is here would be committed. Only if the user wants it followed: stop ignoring it here on purpose (its line in a .gitignore, .git/info/exclude or the file git config core.excludesFile names), then bring again" ;; esac
    case "$_o" in *"through a link or a file here: "*)
      echo "  · through a link or a file here: the cloud puts a folder where this computer has a link or a file (this project's local folder is a link): the cloud branch should not bring it" ;; esac
    case "$_o" in *"a name that cannot be checked: "*)
      echo "  · a name that cannot be checked: the cloud branch should rename it" ;; esac
    echo "This stop cannot be accepted: accept-runs does not take it."
  } >&2
  return 1
}
