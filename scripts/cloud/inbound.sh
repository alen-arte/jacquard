# Jacquard cloud sync, sourced by cloud.sh, and by personal-sync.sh in the cloud (in_the_way only): the checks on what a cloud branch would write into a repo here, run before
# bring.sh lets git write anything, all on what will land (landing). code_runs (and ignored.sh's unignores) name what
# the user may say yes to; no_overwrite refuses what would replace, delete or start following something git does not
# follow here (never accepted). Needs common-core.sh (plain, capped, lower), ignored.sh (sim_now, ignored_in, unquoted,
# spec), layer-git.sh's safe_git and the caller's tmpd.

# landing <tip>: the tree this repo's files will hold once tip comes in by a merge: tip's own when HEAD is part of it;
# else the merge's, worked out by git without touching anything here, with the settings the merge then uses (a crossed
# history included). A git older than 2.38 cannot work it out: tip's own tree, which holds everything a merge could
# bring here and more, so the file checks stop more, never less; $tmpd/landing-guessed says so to the .gitignore check
# (ignored.sh), which needs the merge's own. On the main branch bring makes a new branch at tip: the caller takes
# tip's own tree there.
landing() {
  rm -f "$tmpd/landing-guessed"; : > "$tmpd/conflicted"
  if git merge-base --is-ancestor HEAD "$1"; then git rev-parse "$1^{tree}"; return 0; fi
  # line 1: the tree, conflicts or not; then the files left in conflict ($tmpd/conflicted), up to a blank line. -z: no
  # name quoted (one with a line break holds a \001 there and matches nothing: ignored.sh refuses it before)
  git $safe_git merge-tree --write-tree --name-only -z HEAD "$1" 2>/dev/null | tr '\n\000' '\001\n' > "$tmpd/mt" || true
  _t="$(sed -n 1p "$tmpd/mt")"; sed -n '2,/^$/p' "$tmpd/mt" | sed '/^$/d' | sort -u > "$tmpd/conflicted"
  if [ "$(git cat-file -t "$_t" 2>/dev/null)" != tree ]; then _t="$(git rev-parse "$1^{tree}")"; : > "$tmpd/landing-guessed"; fi
  printf '%s\n' "$_t"
}

# hooks_dir: the folder git runs this repo's hooks from, when core.hooksPath puts it inside the repo: from the top,
# lower case, without ./ or a trailing /. Nothing when it is not set or points outside.
hooks_dir() {
  _hp="$(git config core.hooksPath 2>/dev/null || true)"
  case "$_hp" in "~/"*) _hp="$HOME/${_hp#"~/"}" ;; esac
  case "$_hp" in "$(pwd -P)"/*) _hp="${_hp#"$(pwd -P)"/}" ;; "$(pwd)"/*) _hp="${_hp#"$(pwd)"/}" ;; /*|~*) _hp="" ;; esac
  while :; do case "$_hp" in ./*) _hp="${_hp#./}" ;; */) _hp="${_hp%/}" ;; *) break ;; esac; done
  lower "$_hp"
}

# code_runs <from> <to>: the changes from one tree or commit to the other that run code or give Claude instructions
# here, on their own: at the next session start, commit, check, package-manager command, cd into the folder (direnv,
# mise, nix), or opening of the folder in an editor. Also any script, anything made executable (at any level: that is what still
# catches a hook moved into some other folder), any link or nested repository, and any name git has to quote (it could
# hide one of the others). hooks/ folders count only at the top, plus the one git runs hooks from. One line, plain;
# nothing when none. Matched in lower case, for case-insensitive disks.
code_runs() {
  git -c core.quotePath=false diff --raw --no-renames "$1" "$2" | awk -F '\t' -v hp="$(hooks_dir)" '
    { split($1, m, " "); f = $2; l = tolower(f) }
    substr(f, 1, 1) == "\"" || m[1] ~ /^:(120000|160000|100755)$/ || m[2] ~ /^(120000|160000|100755)$/ { print f; next }
    l ~ /^\.?(git-?)?hooks\// || (hp != "" && (l == hp || index(l, hp "/") == 1)) || l ~ /^\.github\/(workflows|actions)(\/|$)/ { print f; next }
    l ~ /(^|\/)(\.(claude|husky|vscode|devcontainer|githooks|idea|cursor|zed|yarn|mise|cargo|mvn)|gradle\/wrapper|\.config\/mise)\// { print f; next }
    l ~ /(^|\/)mise\/config[^\/]*\.toml$/ { print f; next }
    # package managers and builds an install or an editor runs
    l ~ /(^|\/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|bunfig\.toml|\.pnp\.(cjs|loader\.mjs)|\.npmrc|\.yarnrc[^\/]*|\.pnpmfile\.cjs|makefile|gemfile|composer\.json|setup\.py|setup\.cfg|pyproject\.toml|requirements[^\/]*\.txt|requirements\/[^\/]*\.(txt|in)|pipfile(\.lock)?|poetry\.lock|uv\.lock|uv\.toml|cargo\.toml|build\.rs|(build|settings)\.gradle[^\/]*|pom\.xml|cmakelists\.txt|[^\/]*\.cmake)$/ { print f; next }
    # commits, checks, cd into the folder, the editor, Claude
    l ~ /(^|\/)(\.gitattributes|\.gitmodules|\.lfsconfig|\.pre-commit-config\.yaml|\.?lefthook(-local)?\.(ya?ml|jsonc?|toml)|\.lintstagedrc[^\/]*|\.huskyrc[^\/]*|\.simple-git-hooks[^\/]*|conftest\.py|noxfile\.py|tox\.ini|pytest\.ini|\.envrc|\.?mise(\.local)?\.toml|(flake|shell|devenv|default)\.nix|\.devcontainer\.json|[^\/]*\.code-workspace|[^\/]*\.config\.(js|ts|mjs|cjs|mts|cts)|\.[^\/]*rc\.(js|ts|mjs|cjs|mts|cts)|claude[^\/]*\.md|\.mcp\.json)$/ { print f; next }
    l ~ /\.(sh|bash|zsh|ps1)$/ { print f }
  ' | plain | sort -u | tr '\n' ' '
}

# tracked <path>: git follows that path here (a file, a link, or a folder holding followed files)
tracked() { git ls-files --error-unmatch -- "$(spec "$1")" >/dev/null 2>&1; }
# unfollowed <path>: something at that path, or under it, that git does not follow: new or ignored
unfollowed() { [ -n "$(git ls-files -o --directory -- "$(spec "$1")" 2>/dev/null)" ]; }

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

# overwrites <landing tree>: run where it is about to come in. The files it has and HEAD does not, which git will
# write, over something it does not follow here (in_the_way), or that this computer keeps out of git (ignored here:
# once followed, local content would be committed). A name git quotes for a " or a \ is read back; one it quotes for a
# control character, or one git cannot check (beyond a link), cannot be checked: it counts. One "<cause>: <path>" per line.
overwrites() {
  git -c core.quotePath=false diff --name-only --no-renames --diff-filter=A HEAD "$1" > "$tmpd/cand"
  : > "$tmpd/rest"
  {
    while IFS= read -r _f; do
      _u="$(unquoted "$_f")" || { printf 'a name that cannot be checked: %s\n' "$_f"; continue; }
      _why="$(in_the_way "$_u")"
      if [ -n "$_why" ]; then printf '%s: %s\n' "$_why" "$_u"; else printf '%s\n' "$_u" >> "$tmpd/rest"; fi
    done < "$tmpd/cand"
    ignored_in "$tmpd/sim-now" < "$tmpd/rest" | awk -F '\t' '{ print ($1 == "ignored" ? "ignored on this computer: " : "a name that cannot be checked: ") $2 }'
  } | sort -u
}

# no_overwrite <landing tree> <what comes>: 0 when it writes over nothing git does not follow here (overwrites);
# else names each file with its cause and the step that serves it, and returns 1: the caller says what was done.
# Builds sim_now first, in the caller's shell (it sets _ic), for this check and the ones after it.
no_overwrite() {
  sim_now
  _o="$(overwrites "$1")"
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
