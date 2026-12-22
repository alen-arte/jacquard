# Jacquard cloud sync, sourced by cloud.sh and personal-sync.sh: how git runs when it joins two sides. Needs $parts
# (this folder).
# safe_git: the project's hooks off (a hook the cloud added never runs on the way in); no directory-rename guess; no
# submodule cloned from a .gitmodules that came.
safe_git="-c core.hooksPath=/dev/null -c merge.directoryRenames=false -c submodule.recurse=false"
# layer_git <args…>: git with safe_git, for a merge or a rebase in the personal layer, where a project's roadmap is
# joined without its status index (roadmap-merge.sh), a line every session rewrites.
layer_git() {
  JACQUARD_PARTS="$parts" git $safe_git -c core.attributesFile="$parts/layer-attributes" \
    -c merge.jacquard-roadmap.driver='sh "$JACQUARD_PARTS/roadmap-merge.sh" %O %A %B' "$@"
}
