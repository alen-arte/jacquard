# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: this session's documents to the layer's main on
# GitHub, the meeting point of every session and computer, joining first what others left there. Needs meet.sh,
# had.sh, wait.sh and what they need.

# main_now: the layer's main as it is on GitHub, in up. Returns 1 when it cannot be reached.
main_now() { git fetch -q "$remote" "+refs/heads/main:$up_ref" 2>/dev/null && up="$(git rev-parse "$up_ref")"; }

# come_forward: this session's branch, behind the layer's main (up), forward to it. Returns 1, saying why, when it cannot.
come_forward() {
  _w="$(in_place "$up")"
  [ -z "$_w" ] || { echo "⚠ $the_main brings files that are already here and git does not follow ($_w): move or rename them, then run this again. Nothing changed here"; return 1; }
  if [ "$closing" = 1 ] && prefs_clash "$up"; then echo "⚠ the same lines of $prefs_file changed here and on $the_main, and nobody is here to choose. Nothing changed here; the next session joins them (personal-sync.sh --start)"; return 1; fi
  prefs_aside "$up"; _ff=0; layer_git merge -q --ff-only "$up" >/dev/null 2>&1 || _ff=1; prefs_back; prefs_done
  [ "$_ff" = 1 ] || return 0
  _w="$(layer_cross HEAD "$up" | capped_line)"
  echo "⚠ $the_main could not come in${_w:+: changes here that are not backed up are in files it changes too ($_w)}. Nothing changed here"; return 1
}

# send: this session's commits to the layer's main (up, just read), forward only. When main moved, it is joined here
# first; when another session moves it at the same moment, again, up to 3 times. What does not pass the check goes
# nowhere; what main cannot take goes to a claude/ branch (aside). Sets sent (1: main holds everything here). Exits 3
# when the join waits for the user.
send() {
  sent=0; _try=1; stuck=0
  while :; do
    _pos="$(layer_position HEAD "$up")"
    case "$_pos" in same|behind) sent=1; return 0 ;; esac
    _full=1; complete_history || _full=0
    _pos="$(layer_position HEAD "$up")"
    case "$_pos" in same|behind) sent=1; return 0 ;; esac
    [ "$_pos$_full" != unrelated1 ] || die "the layer here shares no history with its remote's main: nothing pushed$kept"
    prefs_apart
    own_plain "$up" HEAD ||
      die "a commit in the layer here holds more than $name's plain documents (above), and deleting it now would leave it in the history: from the cloud nothing of this session's layer branch goes up. Tell the user: a new session, with these documents' text carried over by hand. Nothing pushed$kept"
    _two="$(merge_marks "$up" HEAD | plain | capped 30)"
    [ -z "$_two" ] || die "a join was finished by hand and these files still hold two versions, between <<<<<<< and >>>>>>>:
$_two
Write in each what should stay (marks that are only an example: indent them), show the user, then run this again. Nothing pushed$kept"
    [ "$_full" = 1 ] || { aside "the layer's whole history could not be read, to check and join this session's work"; return 0; }
    if [ "$_pos" = apart ]; then
      _had="$(copied "$(git merge-base "$up" HEAD)" "$up" HEAD)"
      _st=0; join "$up" "$the_main" || _st=$?
      case "$_st" in
        0) if [ "$_had" = none ] || git diff --cached --quiet MERGE_HEAD; then keep_join
           else hold "Part of this session's work was already on $the_main, and what was deleted there since would come back"; return 0; fi ;;
        1) aside "$why"; return 0 ;;
        *) both_sides "$the_main"; return 0 ;;
      esac
    fi
    _what="$(git log --format='%h %s' "$up..HEAD" | plain | sed 's/^/  /')"
    if git push -q "$remote" HEAD:refs/heads/main 2>/dev/null; then
      printf "Backed up to the layer's main:\n%s\n" "$_what"; sent=1; up="$(git rev-parse HEAD)"; return 0
    fi
    _was="$up"
    main_now || { aside "could not reach the layer's main"; return 0; }
    [ "$up" != "$_was" ] || { aside "could not send to the layer's main (its remote refused it)"; return 0; }
    [ "$_try" -lt 3 ] || { aside "other sessions kept moving the layer's main"; return 0; }
    _try=$((_try + 1))
  done
}

# save: personal-sync.sh in a cloud session
save() {
  main_now || die "could not reach $remote: nothing pushed$kept"
  if [ -z "$(git rev-list -n 1 "$up..HEAD")" ]; then
    echo "✓ nothing to back up for $name"
    # forward all the same: what is shown of the preferences must be only what this session changed
    _h="$(git rev-parse HEAD)"; [ "$_h" = "$up" ] || { come_forward && say_changed "$_h" HEAD; } || true
    return 0
  fi
  send
  [ "$sent" = 0 ] || echo "✓ personal layer backed up"
}
