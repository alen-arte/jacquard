# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: this session's documents to the layer's main on
# GitHub, the meeting point of every session and computer, joining first what others left there. Needs meet.sh and
# what it needs.

# main_now: the layer's main as it is on GitHub, in up. Returns 1 when it cannot be reached.
main_now() { git fetch -q "$remote" "+refs/heads/main:$up_ref" 2>/dev/null && up="$(git rev-parse "$up_ref")"; }

# send: this session's commits to the layer's main (up, just read), forward only. When main moved, it is joined here
# first; when another session moves it at the same moment, again, up to 3 times. What does not pass the check goes
# nowhere; what main cannot take goes to a claude/ branch (aside). Sets sent (1: main holds everything here). Exits 3
# when the join waits for the user.
send() {
  sent=0; _try=1
  while :; do
    _pos="$(layer_position HEAD "$up")"
    case "$_pos" in same|behind) sent=1; return 0 ;; esac
    _full=1
    if [ "$_pos" != ahead ]; then
      complete_history || _full=0
      up="$(git rev-parse "$up_ref")"; _pos="$(layer_position HEAD "$up")"
      case "$_pos" in same|behind) sent=1; return 0 ;; esac
      [ "$_pos" != unrelated ] || die "the layer here shares no history with its remote's main: nothing pushed$kept"
    fi
    own_plain "$up" ||
      die "the layer here holds changes besides $name's plain documents (above): from the cloud only those go up. Put those files right (a key or a settings file: out of the folder), then run this again. Nothing pushed$kept"
    if [ "$_pos" = apart ]; then
      [ "$_full" = 1 ] || { aside "the layer's main moved, and its whole history could not be read to join it"; return 0; }
      _st=0; join "$up" "$the_main" || _st=$?
      case "$_st" in
        0) keep_join ;;
        1) aside "$why"; return 0 ;;
        *) both_sides "$the_main"; [ "$closing" = 0 ] || return 0; exit 3 ;;
      esac
    fi
    _what="$(git log --format='%h %s' "$up..HEAD" | plain | sed 's/^/  /')"
    if git push -q "$remote" HEAD:refs/heads/main 2>/dev/null; then
      printf "Backed up to the layer's main:\n%s\n" "$_what"; sent=1; return 0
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
  [ -n "$(git rev-list -n 1 "$up..HEAD")" ] || { echo "✓ nothing to back up for $name"; return 0; }
  send
  [ "$sent" = 0 ] || echo "✓ personal layer backed up"
}
