#!/bin/sh
# Agent-layer check (ask): a command whose published text carries an email
# address, a home-directory path, or a term from the user's own list. The commands
# are `git commit|tag|merge|stash` and `gh pr|issue create|edit|comment|review`.
#
# A commit message is permanent and is usually pushed; so is a tag message, and a
# PR or issue text is public. Personal details in it (an author email,
# /Users/<name>/...) or an employer's name in a personal repo cannot be removed
# later without rewriting history. A guidance rule could not hold this; a gate
# can. Ask rather than deny: the match may be intended, and only the user can say
# so.
#
# Opt-in: silent unless the config sets COMMIT_MSG_CHECK=on. The term list is
# optional: ~/.config/git-agent-guard/commit-message-terms, one ERE per line,
# blank lines and #-comments ignored, matched case-insensitively.
#
# The command is cut into segments at ; && || | & and newlines, outside quotes
# and heredoc bodies. Only a segment that is itself one of the commands above is
# read, so a `cp /Users/x/f /tmp` chained after a commit is not message text. In
# such a segment only the text after the verb word is read, so a `git -C <path>`
# prefix is not mistaken for message text. The text of an `echo` or `printf`
# piped into the command is read too. A message read from a file (-F <file>,
# --file=<file>, --body-file <file>) is read when the file exists now, and the
# file's own path is not counted as text; -F - takes its text from a heredoc in
# the command. A file that an earlier command will create cannot be seen.

set -u
. "$(dirname "$0")/../lib.sh"

[ "$(gag_commit_msg_check)" = on ] || exit 0

cmd="${1:-}"
[ -n "$cmd" ] || exit 0

# verb_text SEGMENT -> prints the text after each text-carrying verb that the
# segment invokes, nothing when it invokes none. A verb word is cut at its first
# occurrence, which can only widen the text, never shorten it.
verb_text() {
    _seg=$1
    _stripped=$(gag_strip_quoted "$_seg")
    for _w in commit tag merge stash; do
        gag_git_verb "$_stripped" "$_w" && printf ' %s' "${_seg#* "$_w"}"
    done
    for _pair in "pr create" "pr edit" "pr comment" "pr review" "issue create" "issue edit" "issue comment"; do
        # shellcheck disable=SC2086
        set -- $_pair
        gag_gh_words "$_stripped" "$1" "$2" && printf ' %s' "${_seg#* "$2"}"
    done
    return 0
}

# Cheap exit for the many commands that carry no such verb at all.
[ -n "$(verb_text "$cmd")" ] || exit 0

# split_command -> reads the command from $GAG_CMD; prints each segment as one
# flag character (P when a single | came before it, else N), the segment text, a
# record separator (octal 036), the target of its unquoted < input redirect (cut
# out of the text; empty when there is none) and a unit separator (octal 037).
# Quotes, backslash escapes and heredoc bodies are kept inside their segment. A
# heredoc body goes to the segment that opened it, even when other segments follow
# the operator on the same line.
splitter='
function emit() { ns++; segs[ns] = seg; sf[ns] = flag; rdf[ns] = rd; seg = ""; rd = "" }
BEGIN {
    s = ENVIRON["GAG_CMD"]; n = length(s)
    seg = ""; flag = "N"; q = ""; ns = 0; npend = 0; rd = ""
    i = 1
    while (i <= n) {
        c = substr(s, i, 1)
        if (q == "\047") { seg = seg c; if (c == "\047") q = ""; i++; continue }
        if (q == "\"") {
            if (c == "\\") { seg = seg c substr(s, i + 1, 1); i += 2; continue }
            seg = seg c; if (c == "\"") q = ""; i++; continue
        }
        if (c == "\\") { seg = seg c substr(s, i + 1, 1); i += 2; continue }
        if (c == "\047" || c == "\"") { q = c; seg = seg c; i++; continue }
        if (c == "<" && substr(s, i, 2) == "<<" && substr(s, i, 3) != "<<<") {
            j = i + 2; dash = 0
            if (substr(s, j, 1) == "-") { dash = 1; j++ }
            while (substr(s, j, 1) == " " || substr(s, j, 1) == "\t") j++
            w = ""; qc = substr(s, j, 1)
            if (qc == "\047" || qc == "\"") {
                j++
                while (j <= n && substr(s, j, 1) != qc) { w = w substr(s, j, 1); j++ }
                j++
            } else {
                while (j <= n && substr(s, j, 1) !~ /[ \t\n;&|<>()]/) { w = w substr(s, j, 1); j++ }
            }
            seg = seg substr(s, i, j - i)
            npend++; pw[npend] = w; pd[npend] = dash; po[npend] = ns + 1
            i = j; continue
        }
        nx = substr(s, i + 1, 1)
        if (c == "<" && nx != "<" && nx != "(" && nx != "&" && nx != ">" && substr(s, i - 1, 1) != "<") {
            j = i + 1
            while (substr(s, j, 1) == " " || substr(s, j, 1) == "\t") j++
            w = ""; qc = substr(s, j, 1)
            if (qc == "\047" || qc == "\"") {
                j++
                while (j <= n && substr(s, j, 1) != qc) { w = w substr(s, j, 1); j++ }
                j++
            } else {
                while (j <= n && substr(s, j, 1) !~ /[ \t\n;&|<>()]/) {
                    if (substr(s, j, 1) == "\\") j++
                    w = w substr(s, j, 1); j++
                }
            }
            rd = w; seg = seg " "; i = j; continue
        }
        if (c == "\n") {
            if (npend > 0) {
                i++
                for (k = 1; k <= npend; k++) {
                    b = ""
                    while (i <= n) {
                        e = index(substr(s, i), "\n")
                        if (e == 0) { line = substr(s, i); i = n + 1 } else { line = substr(s, i, e - 1); i += e }
                        b = b "\n" line
                        t = line; if (pd[k]) sub(/^\t+/, "", t)
                        if (t == pw[k]) break
                    }
                    if (po[k] <= ns) segs[po[k]] = segs[po[k]] b; else seg = seg b
                }
                npend = 0
            } else {
                i++
            }
            emit(); flag = "N"; continue
        }
        if (c == ";") { emit(); flag = "N"; i++; continue }
        if (c == "&") {
            if (substr(s, i + 1, 1) == ">" || substr(s, i - 1, 1) == ">") { seg = seg c; i++; continue }
            if (substr(s, i + 1, 1) == "&") i++
            emit(); flag = "N"; i++; continue
        }
        if (c == "|") {
            emit(); flag = "P"; i++
            if (substr(s, i, 1) == "&") i++
            continue
        }
        seg = seg c; i++
    }
    emit()
    for (k = 1; k <= ns; k++) printf "%s%s\036%s\037", sf[k], segs[k], rdf[k]
}'

# message_text TEXT -> prints the text with a message file's own path taken out
# and the file's content added, when the file exists.
message_text() {
    _rest=$1
    fopt='(-F|--file|--body-file)'
    # The path: "double quoted", 'single quoted' (either may hold spaces), or bare
    # (a backslash may escape a space). Groups 3 to 5 hold the path.
    sq=$(printf '\047')
    pathre="(\"([^\"]*)\"|${sq}([^${sq}]*)${sq}|((\\\\ |[^[:space:];&|\"${sq}])+))"
    _mf=$(printf '%s' "$_rest" | sed -nE "s/.*[[:space:]]${fopt}[= ]?${pathre}.*/\\3\\4\\5/p" | head -1 | sed 's/\\ / /g')
    # The option and its path are not message text: a path under a home directory
    # would otherwise be mistaken for a leak.
    _rest=$(printf '%s' "$_rest" | sed -E "s/[[:space:]]${fopt}[= ]?${pathre}//g")
    case "$_mf" in
        ""|-) ;;
        *) _rest="$_rest $(file_text "$_mf")" ;;
    esac
    printf '%s' "$_rest"
}

# file_text PATH -> prints the content of a message file, resolved the way the
# shell would, capped since it is only scanned. Nothing when it is not a file.
file_text() {
    _path=$1
    case "$_path" in
        "~/"*) _path="$HOME/${_path#\~/}" ;;
        /*|[A-Za-z]:*) ;;
        *) _path="$(gag_workdir "$cmd")/$_path" ;;
    esac
    [ -f "$_path" ] && head -c 65536 "$_path" 2>/dev/null
    return 0
}

# words -> reads $GAG_TXT; prints its shell words one per line, with quotes taken
# off and a backslash-escaped character kept, so a quoted path with a space is one
# word. A glob is not expanded.
words='
BEGIN {
    s = ENVIRON["GAG_TXT"]; n = length(s); w = ""; have = 0; q = ""
    for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (q != "") { if (c == q) q = ""; else w = w c; continue }
        if (c == "\047" || c == "\"") { q = c; have = 1; continue }
        if (c == "\\") { i++; w = w substr(s, i, 1); have = 1; continue }
        if (c == " " || c == "\t") { if (have) print w; w = ""; have = 0; continue }
        w = w c; have = 1
    }
    if (have) print w
}'

# cat_text ARGS -> prints the content of each file named in the arguments of a
# `cat` command. An option such as -n is no file, so it prints nothing.
cat_text() {
    GAG_TXT=$1 awk "$words" | while IFS= read -r _w; do
        printf ' %s' "$(file_text "$_w")"
    done
}

us=$(printf '\037')
rs=$(printf '\036')
segments=$(GAG_CMD="$cmd" awk "$splitter")
texts=""
prev=""
rem="$segments"
while [ -n "$rem" ]; do
    item=${rem%%"$us"*}
    rem=${rem#*"$us"}
    flag=${item%"${item#?}"}
    body=${item#?}
    redir=${body#*"$rs"}
    body=${body%%"$rs"*}
    vt=$(verb_text "$body")
    if [ -n "$vt" ]; then
        # What is piped into the command is its message: the text of an echo or
        # printf, or the files a cat reads.
        if [ "$flag" = P ]; then
            if printf '%s' "$prev" | grep -qE '^[[:space:]]*(echo|printf)[[:space:]]'; then
                texts="$texts $prev"
            elif printf '%s' "$prev" | grep -qE '^[[:space:]]*cat[[:space:]]'; then
                texts="$texts $(cat_text "${prev#*cat}")"
            fi
        fi
        texts="$texts $(message_text "$vt")"
        # A file fed in with < is the message.
        [ -n "$redir" ] && texts="$texts $(file_text "$redir")"
    fi
    prev=$body
done
[ -n "$texts" ] || exit 0

# Not personal: the attribution trailer's noreply address and git@host remotes.
texts=$(printf '%s' "$texts" | sed -E 's/<?noreply@[A-Za-z0-9.-]+>?//g; s/git@[A-Za-z0-9.-]+//g')

found=""
printf '%s' "$texts" | grep -qE '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}' \
    && found="an email address"
# Home paths: macOS and Linux, Windows (C:\Users\x, C:/Users/x, also with doubled
# backslashes), and a tilde path. /c/Users/x (Git Bash) and /mnt/c/Users/x (WSL)
# contain /Users/x, so the first pattern covers them.
{ printf '%s' "$texts" | grep -qE '/(Users|home)/[A-Za-z0-9._-]+' \
    || printf '%s' "$texts" | grep -qEi '[A-Za-z]:[\\/]+users[\\/]+[A-Za-z0-9._-]+' \
    || printf '%s' "$texts" | grep -qE '(^|[^A-Za-z0-9_])~/[A-Za-z0-9._-]'; } \
    && found="${found:+$found, }a home-directory path"

terms="${XDG_CONFIG_HOME:-$HOME/.config}/git-agent-guard/commit-message-terms"
if [ -f "$terms" ]; then
    # An empty alternation would match everything, so skip it when no term is set.
    pat=$(grep -vE '^[[:space:]]*(#|$)' "$terms" | paste -sd'|' -)
    if [ -n "$pat" ] && printf '%s' "$texts" | grep -qEi -e "$pat"; then
        found="${found:+$found, }a term from your commit-message-terms list"
    fi
fi

[ -n "$found" ] || exit 0

echo "This command contains $found in text that is usually published (a commit, tag, merge or stash message, or a PR or issue text). Such text is permanent, and personal details cannot be removed later without rewriting history. Allowed next: reword it without them and run the command again. If it is intended, tell the user what matched and wait for their yes before running it."
exit 3
