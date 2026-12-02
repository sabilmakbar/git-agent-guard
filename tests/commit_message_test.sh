#!/bin/sh
# commit-message check. Sandboxed HOME; only generic example terms.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/gag-cmsg.XXXXXX")
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home"
export XDG_CONFIG_HOME="$sandbox/home/.config"
export GIT_CONFIG_GLOBAL="$sandbox/home/.gitconfig"
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CEILING_DIRECTORIES="$sandbox"
mkdir -p "$HOME"

check="$root/core/checks/commit-message.sh"
t() { # <name> <want-rc> <cmd>
    "$check" "$3" >/dev/null 2>&1
    g=$?
    if [ "$g" -eq "$2" ]; then pass=$((pass+1)); else
        fail=$((fail+1)); echo "FAIL: $1 (want $2 got $g)"; fi
}

cfgd="$XDG_CONFIG_HOME/git-agent-guard"; mkdir -p "$cfgd"
cfgf="$cfgd/config"; terms="$cfgd/commit-message-terms"

# Opt-in: no config, or anything but the exact `on`, keeps the check silent.
t "no config: check off"        0 'git commit -m "mail a@b.example"'
echo COMMIT_MSG_CHECK=On > "$cfgf"
t "wrong case: check off"       0 'git commit -m "mail a@b.example"'
echo COMMIT_MSG_CHECK=on > "$cfgf"

# Built-in rules
t "plain message passes"        0 'git commit -m "fix parser"'
t "email in message asks"       3 'git commit -m "from a.b@corp.example"'
t "home path in message asks"   3 'git commit -m "moved /Users/someone/notes"'
t "linux home path asks"        3 'git commit -m "see /home/someone/x"'
t "author email asks"           3 'git commit --author="N <n@corp.example>" -m "x"'
t "noreply trailer passes"      0 'git commit -m "x" -m "Co-Authored-By: Claude <noreply@anthropic.com>"'
t "git@host chained push passes" 0 'git commit -m "x" && git push git@github.com:o/r.git main'
t "non-commit command passes"   0 'echo a@b.example'
t "-C path before commit ok"    0 'git -C /Users/someone/repo commit -m "fix"'
t "cd path before commit ok"    0 'cd /Users/someone/repo && git commit -m "fix"'
t "word commit inside message"  3 'git commit -m "commit a@b.example"'
t "empty command passes"        0 ''

# Term list
printf '# comment\n\nacme-corp\n\\bPRJ-[0-9]+\n' > "$terms"
t "term in message asks"        3 'git commit -m "notes for Acme-Corp"'
t "regex term asks"             3 'git commit -m "closes PRJ-42"'
t "unlisted word passes"        0 'git commit -m "notes for someone else"'
printf '# only a comment\n\n' > "$terms"
t "comment-only list passes"    0 'git commit -m "anything at all"'
: > "$terms"
t "empty list passes"           0 'git commit -m "anything at all"'
rm -f "$terms"
t "missing list passes"         0 'git commit -m "anything at all"'

# Message from a file
mdir="$sandbox/m"; mkdir -p "$mdir" "$mdir/sub dir"
printf 'fix parser\n\nreported by a@b.example\n' > "$mdir/bad.txt"
printf 'fix parser\n\nno personal details\n' > "$mdir/ok.txt"
printf 'see /Users/someone/x\n' > "$mdir/sub dir/path.txt"
t "-F file with email asks"       3 "git commit -F $mdir/bad.txt"
t "--file= with email asks"       3 "git commit --file=$mdir/bad.txt"
t "--file path with email asks"   3 "git commit --file $mdir/bad.txt"
t "-F quoted path asks"           3 "git commit -F \"$mdir/bad.txt\""
printf 'fix parser\n' > "$mdir/sub dir/ok.txt"
printf 'mail a@b.example\n' > "$mdir/sub dir/bad.txt"
t "-F quoted path with a space"   3 "git commit -F \"$mdir/sub dir/bad.txt\""
t "-F single-quoted, a space"     3 "git commit -F '$mdir/sub dir/bad.txt'"
t "--file= quoted, a space"       3 "git commit --file=\"$mdir/sub dir/bad.txt\""
t "--file quoted, a space"        3 "git commit --file \"$mdir/sub dir/bad.txt\""
t "-F escaped space"              3 "git commit -F $mdir/sub\\ dir/bad.txt"
t "--body-file quoted, a space"   3 "gh pr create --title t --body-file \"$mdir/sub dir/bad.txt\""
t "-F clean file, a space"        0 "git commit -F \"$mdir/sub dir/ok.txt\""
t "-F home path with a space, missing" 0 'git commit -F "/Users/some one/none.txt"'
t "-F windows path with a space"  0 'git commit -F "C:\Users\some one\none.txt"'
t "relative file, cd to quoted dir"  3 "cd \"$mdir/sub dir\" && git commit -F bad.txt"
t "relative file, -C quoted dir"     3 "git -C \"$mdir/sub dir\" commit -F bad.txt"
t "relative file, cd escaped dir"    3 "cd $mdir/sub\\ dir && git commit -F bad.txt"
t "< quoted, a space"             3 "git commit -F - < \"$mdir/sub dir/bad.txt\""
t "< escaped space"               3 "git commit -F - < $mdir/sub\\ dir/bad.txt"
t "< clean, a space"              0 "git commit -F - < \"$mdir/sub dir/ok.txt\""
t "cat quoted, a space"           3 "cat \"$mdir/sub dir/bad.txt\" | git commit -F -"
t "cat single-quoted, a space"    3 "cat '$mdir/sub dir/bad.txt' | git commit -F -"
t "cat escaped space"             3 "cat $mdir/sub\\ dir/bad.txt | git commit -F -"
t "cat clean + bad, spaces"       3 "cat \"$mdir/sub dir/ok.txt\" \"$mdir/sub dir/bad.txt\" | git commit -F -"
t "cat clean, a space"            0 "cat \"$mdir/sub dir/ok.txt\" | git commit -F -"
t "cat words split by a tab"      3 "cat $mdir/ok.txt	$mdir/bad.txt | git commit -F -"

# Non-ASCII text: awk counts bytes or characters by flavour and locale
t "multibyte message asks"        3 'git commit -m "perbaiki é日本 a@b.example"'
t "multibyte before a separator"  0 'git commit -m "é日本" && cp /Users/someone/a /tmp'
t "multibyte then separators"     3 'git commit -m "é && 日本 | a@b.example"'
t "-F clean file passes"          0 "git commit -F $mdir/ok.txt"
t "-F missing file passes"        0 "git commit -F $mdir/none.txt"
t "-F relative via cd asks"       3 "cd $mdir && git commit -F bad.txt"
t "-F relative via -C asks"       3 "git -C $mdir commit -F bad.txt"
t "-F - heredoc email asks"       3 "git commit -F - <<'EOF'
mail a@b.example
EOF"
t "-F - heredoc clean passes"     0 "git commit -F - <<'EOF'
fix parser
EOF"
printf 'notes for acme-corp\n' > "$mdir/term.txt"
printf 'acme-corp\n' > "$terms"
t "-F file with term asks"        3 "git commit -F $mdir/term.txt"
rm -f "$terms"

# Other verbs whose text is pushed: tag, merge, stash
t "tag -m email asks"             3 'git tag -a v1 -m "from a@b.example"'
t "tag clean passes"              0 'git tag -a v1 -m "release one"'
t "tag list passes"               0 'git tag -l'
t "merge -m email asks"           3 'git merge topic -m "from a@b.example"'
t "merge clean passes"            0 'git merge topic -m "merge topic"'
t "stash push -m email asks"      3 'git stash push -m "from a@b.example"'
t "stash clean passes"            0 'git stash push -m "wip parser"'
t "stash list passes"             0 'git stash list'
t "verb named in a quote passes"  0 'echo "git tag -m a@b.example"'
t "tag before commit: tag text read"  3 'git tag -m "a@b.example" v1 && git commit -m "fix"'
t "commit before tag: tag text read"  3 'git commit -m "fix" && git tag -m "a@b.example" v1'

# gh text that is published: PR and issue titles, bodies, comments
t "pr create body email asks"     3 'gh pr create --title t --body "from a@b.example"'
t "pr create clean passes"        0 'gh pr create --title "fix parser" --body "fixes the parser"'
t "pr edit body email asks"       3 'gh pr edit 4 --body "from a@b.example"'
t "pr comment email asks"         3 'gh pr comment 4 --body "from a@b.example"'
t "pr review email asks"          3 'gh pr review 4 --comment --body "from a@b.example"'
t "issue create email asks"       3 'gh issue create --title t --body "from a@b.example"'
t "issue comment email asks"      3 'gh issue comment 4 --body "from a@b.example"'
t "pr view with email passes"     0 'gh pr view 4 --json state a@b.example'
t "pr merge is not this check"    0 'gh pr merge 4'
t "gh verb in a quote passes"     0 'echo "gh pr create --body a@b.example"'
t "--body-file email asks"        3 "gh pr create --title t --body-file $mdir/bad.txt"
t "--body-file clean passes"      0 "gh pr create --title t --body-file $mdir/ok.txt"
t "gh -F file email asks"         3 "gh pr create --title t -F $mdir/bad.txt"
t "--body-file - heredoc asks"    3 "gh pr create --title t --body-file - <<'EOF'
mail a@b.example
EOF"
t "gh home path in body asks"     3 'gh pr create --title t --body "see /Users/someone/x"'

# A credentialed remote URL is not an email address
t "push url user@host passes"     0 'git commit -m "x" && git push https://someone@github.example/o/r.git'
t "push url user:token passes"    0 'git commit -m "x" && git push https://someone:tok@github.example/o/r.git'
t "ssh url user@host passes"      0 'git commit -m "x" && git push ssh://git@github.example/o/r.git'
t "email next to url still asks"  3 'git commit -m "a@b.example" && git push https://someone@github.example/o/r.git'

t "credentialed url in message asks" 3 'git commit -m "see https://someone:tok@github.example/o/r.git"'
t "ssh remote in message passes"  0 'git commit -m "see git@github.example:o/r.git"'

# Windows and WSL home paths (the text is checked, so this runs anywhere)
t "windows backslash path asks"   3 'git commit -m "see C:\Users\someone\x"'
t "windows slash path asks"       3 'git commit -m "see C:/Users/someone/x"'
t "windows lowercase asks"        3 'git commit -m "see c:\users\someone\x"'
t "windows escaped path asks"     3 'git commit -m "see C:\\Users\\someone\\x"'
t "git bash path asks"            3 'git commit -m "see /c/Users/someone/x"'
t "wsl path asks"                 3 'git commit -m "see /mnt/c/Users/someone/x"'
t "windows dir without name passes" 0 'git commit -m "list C:\Users"'

# Tilde paths
t "tilde path asks"               3 'git commit -m "see ~/Documents/x"'
t "tilde in a word passes"        0 'git commit -m "about 5~/10 range"'
printf 'fix parser\n' > "$HOME/m-ok.txt"
printf 'mail a@b.example\n' > "$HOME/m-bad.txt"
t "bare ~/ arg chained passes"    0 'git commit -m "x" && cp ~/a b'
t "bare ~/ arg of gh passes"      0 'gh pr create --title t --body-file ~/m-ok.txt && ls ~/x'
t "tilde in single quotes asks"   3 "git commit -m 'see ~/notes'"
t "tilde in heredoc asks"         3 "git commit -F - <<'EOF'
see ~/notes
EOF"
t "tilde in gh body asks"         3 'gh pr create --title t --body "see ~/notes"'
printf 'see ~/notes\n' > "$HOME/m-tilde.txt"
t "tilde in message file asks"    3 'git commit -F ~/m-tilde.txt'
t "-F ~/file clean passes"        0 'git commit -F ~/m-ok.txt'
t "-F ~/file email asks"          3 'git commit -F ~/m-bad.txt'
t "--body-file ~/file clean passes" 0 'gh pr create --title t --body-file ~/m-ok.txt'

# The path of a message file is not message text
t "-F home-path file, missing"    0 'git commit -F /Users/someone/none.txt'
t "--file= home-path, missing"    0 'git commit --file=/home/someone/none.txt'
t "-F windows path, missing"      0 'git commit -F C:/Users/someone/none.txt'
# A drive-letter path is absolute: it must not be joined onto the working directory
mkdir -p "$mdir/C:/d"; printf 'mail a@b.example\n' > "$mdir/C:/d/x.txt"
t "-F drive path not relative"    0 "cd $mdir && git commit -F C:/d/x.txt"

# Text of an earlier verb is kept when a later verb follows it
t "commit text kept before stash" 3 'git commit -m "from a@b.example" && git stash push'
t "commit text kept before gh"    3 'git commit -m "from a@b.example" && gh pr create --title t'

# Only the text command itself is scanned, not what is chained or piped after it
t "chained cp with home path"     0 'git commit -m "fix parser" && cp /Users/someone/notes.txt /tmp/'
t "chained with ;"                0 'git commit -m "fix" ; ls /home/someone'
t "chained with ||"               0 'git commit -m "fix" || cp /Users/someone/a /tmp'
t "piped after"                   0 'git commit -m "fix" | tee /Users/someone/log'
t "backgrounded"                  0 'git commit -m "fix" & cp /Users/someone/a /tmp'
t "next line"                     0 'git commit -m "fix"
cp /Users/someone/y /tmp'
t "chained with email in arg"     0 'git commit -m "fix" && git push https://x.example/a@b.example/r.git'
t "chained term outside"          0 'git commit -m "fix" && echo acme-corp'
t "gh then chained path"          0 'gh pr create --title t --body "ok" && cp /Users/someone/a /tmp'
t "path before the commit"        0 'cp /Users/someone/a /tmp && git commit -m "fix"'
t "email in the segment asks"     3 'cd /tmp && git commit -m "a@b.example" && ls'
t "fd redirect is no separator"   3 'git commit 2>&1 -m "mail a@b.example"'
t "separators inside quotes"      3 'git commit -m "a && b; c | a@b.example"'
t "separators in single quotes"   3 "git commit -m 'a && b; c | a@b.example'"
t "escaped quote then email"      3 'git commit -m "say \"hi\" && a@b.example"'
t "escaped semicolon"             3 'git commit -m a\;b@c.example'
t "unquoted tilde message"        3 'git commit -m see ~/notes'
t "heredoc body with separators"  3 "git commit -F - <<'EOF'
a && b | c; d
mail a@b.example
EOF"
t "heredoc then chained path"     0 "git commit -F - <<'EOF'
fix parser
EOF
cp /Users/someone/x /tmp"
t "heredoc owner, chained same line" 3 "git commit -F - <<'EOF' && echo done
mail a@b.example
EOF"
t "heredoc of other cmd is not msg" 0 "git commit -m fix && cat <<'EOF'
mail a@b.example
EOF"
t "heredoc dash form asks"        3 "git commit -F - <<-'EOF'
	mail a@b.example
	EOF"
t "heredoc dash then chained path" 0 "git commit -F - <<-'EOF'
	fix parser
	EOF
cp /Users/someone/x /tmp"
t "echo before || is no pipe"     0 'echo "mail a@b.example" || git commit -m fix'
t "echo piped into commit asks"   3 'echo "mail a@b.example" | git commit -F -'
t "printf piped asks"             3 'printf "%s" "mail a@b.example" | git commit -F -'
t "echo piped clean passes"       0 'echo "fix parser" | git commit -F -'
t "other piped source passes"     0 'cat /Users/someone/f | git commit -F -'
# A file fed in by cat or by < is the message
t "cat file piped asks"           3 "cat $mdir/bad.txt | git commit -F -"
t "cat clean file piped passes"   0 "cat $mdir/ok.txt | git commit -F -"
t "cat two files, one bad, asks"  3 "cat $mdir/ok.txt $mdir/bad.txt | git commit -F -"
t "cat with option asks"          3 "cat -n $mdir/bad.txt | git commit -F -"
t "cat quoted path asks"          3 "cat \"$mdir/bad.txt\" | git commit -F -"
t "cat ~/file piped asks"         3 'cat ~/m-bad.txt | git commit -F -'
t "cat relative via cd asks"      3 "cd $mdir && cat bad.txt | git commit -F -"
t "cat piped into gh asks"        3 "cat $mdir/bad.txt | gh pr create --title t --body-file -"
t "cat missing file passes"       0 "cat $mdir/none.txt | git commit -F -"
t "cat not piped to a verb"       0 "cat $mdir/bad.txt | grep fix"
t "cat then && commit passes"     0 "cat $mdir/bad.txt && git commit -m fix"
t "cat before || is no pipe"      0 "cat $mdir/bad.txt || git commit -m fix"
t "< file asks"                   3 "git commit -F - < $mdir/bad.txt"
t "< quoted file asks"            3 "git commit -F - < \"$mdir/bad.txt\""
t "< clean file passes"           0 "git commit -F - < $mdir/ok.txt"
t "< ~/file asks"                 3 'git commit -F - < ~/m-bad.txt'
t "< file into gh asks"           3 "gh pr create --title t --body-file - < $mdir/bad.txt"
t "< missing file passes"         0 "git commit -F - < $mdir/none.txt"
t "quoted < is no redirect"       0 "git commit -m \"see <$mdir/bad.txt>\""
t "quoted < then real redirect"   3 "git commit -m \"a < b\" -F - < $mdir/bad.txt"
t "here-string is no redirect"    0 'git commit -F - <<< "fix parser"'
t "< ~/clean file passes"         0 'git commit -F - < ~/m-ok.txt'
t "< home path, missing, passes"  0 'git commit -F - < /Users/someone/none.txt'
t "cat ~/clean file passes"       0 'cat ~/m-ok.txt | git commit -F -'
t "heredoc is not a < file"       0 "git commit -F - <<'EOF'
fix parser
EOF"
t "later verb own text asks"      3 'git commit -m "fix" && git tag -m "a@b.example" v1'
t "two verbs, both clean"         0 'git commit -m "fix" && git tag -m "release" v1 && cp /Users/someone/a /tmp'

# Text commands inside a grouping, $( ), backticks or sh -c are not read here:
# the hidden-invocation check denies them, so they never run. Locked in so a
# change to that check cannot open the gap silently.
hid="$root/core/checks/hidden-invocation.sh"
d() { # <name> <cmd>: the hidden-invocation check must deny
    "$hid" "$2" >/dev/null 2>&1
    g=$?
    if [ "$g" -eq 1 ]; then pass=$((pass+1)); else
        fail=$((fail+1)); echo "FAIL: $1 (want deny got $g)"; fi
}
d "subshell commit denied"        '( git commit -m "a@b.example" )'
d "dollar-paren commit denied"    'echo "$(git commit -m "a@b.example")"'
d "backtick commit denied"        'x=`git commit -m "a@b.example"`'
d "brace group commit denied"     '{ git commit -m "a@b.example"; }'
d "sh -c commit denied"           'sh -c "git commit -m x"'
d "subshell tag denied"           '( git tag -m "a@b.example" v1 )'
d "subshell gh pr denied"         '( gh pr create --title t --body "a@b.example" )'
d "dollar-paren gh pr denied"     'x=$(gh pr create --title t --body "a@b.example")'

echo "commit_message: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
