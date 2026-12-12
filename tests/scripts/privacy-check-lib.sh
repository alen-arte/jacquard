# Helpers shared by the privacy-check suites (POSIX sh), loaded after lib.sh.
# b64 <text>: the text in base64, on one line
b64() { printf '%s' "$1" | base64 | tr -d '\n'; }
