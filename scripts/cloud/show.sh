# Jacquard cloud sync, sourced by personal-sync.sh and prefs-push.sh in a cloud session: changes, shown to the user
# before their yes. Needs common-core.sh (plain).

# show_diff <what git diff compares>: the lines that change, file by file; of a new file, its first lines; a change
# with no lines to show (an image, an empty file, a new name for the same text) by its name. With whole=1 (the
# preferences), every line
show_diff() {
  git -c core.quotePath=false diff --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -M -U0 "$@" | plain | awk -v whole="${whole:-0}" '
    function more() { if (n > m && !whole) print "    … and " n - m " more lines: read the file" }
    function name(what) { print "  " f (what == "" ? "" : " (" what ")"); named = 1 }
    function close_file() {
      more()
      if (open && !named) name(from != "" ? "was " from (binary ? ", changed, not text" : ", the same text") : gone ? "deleted" : fresh ? (binary ? "new, not text" : "new, empty") : binary ? "changed, not text" : "")
    }
    /^diff --git / {
      close_file(); open = head = 1; named = binary = fresh = gone = n = 0; from = ""; m = 60
      f = substr($0, 12)   # a/x b/x, or "a/x" "b/x" when git quotes it: both names the same, or a rename line follows
      f = substr(f, 1, 1) == "\"" ? substr(f, 4, (length(f) - 9) / 2) : substr(f, 3, (length(f) - 5) / 2); next
    }
    head && /^new file / { m = 10; fresh = 1; next }
    head && /^deleted file / { gone = 1; next }
    head && /^rename from / { from = substr($0, 13); next }
    head && /^rename to / { f = substr($0, 11); next }
    head && /^Binary files / { binary = 1; next }
    head && /^\+\+\+ / { name(gone ? "deleted" : fresh ? "new" : from != "" ? "was " from : ""); next }
    /^@@ / { head = 0 }
    head { next }
    { n++; if (whole || n <= m) print "    " $0 }
    END { close_file() }'
}
