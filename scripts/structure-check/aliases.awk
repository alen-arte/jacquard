# structure-check.sh part: the wildcard aliases of one tsconfig.json or jsconfig.json "paths", as
# "prefix<TAB>target" (first target only), relative to its baseUrl
match($0, /"baseUrl"[ \t]*:[ \t]*"[^"]*"/) { s = substr($0, RSTART, RLENGTH); sub(/^"baseUrl"[ \t]*:[ \t]*"/, "", s); sub(/"$/, "", s); b = s }
pend != "" && match($0, /"[^"]*\*"/) { key[++n] = pend; tgt[n] = substr($0, RSTART + 1, RLENGTH - 3); pend = ""; next }
match($0, /"[^"]*\*"[ \t]*:[ \t]*\[[ \t]*"[^"]*\*"/) { s = substr($0, RSTART, RLENGTH); k = s; sub(/^"/, "", k); sub(/\*".*/, "", k)
  t = s; sub(/.*\[[ \t]*"/, "", t); sub(/\*"$/, "", t); key[++n] = k; tgt[n] = t; next }
match($0, /"[^"]*\*"[ \t]*:[ \t]*\[[ \t]*$/) { k = substr($0, RSTART + 1); sub(/\*".*/, "", k); pend = k }
END { for (i = 1; i <= n; i++) { p = (b == "" || b == "." ? "" : b "/") tgt[i]; while (sub(/^\.\//, "", p)) ; print key[i] "\t" p } }
