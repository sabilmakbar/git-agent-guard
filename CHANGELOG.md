# Changelog

Notable changes, newest first. Versions identify tagged states of this repository;
the guard runs from its checkout and does not depend on the sibling kits' versions.

## Unreleased

- Adds an opt-in commit-message check (`COMMIT_MSG_CHECK=on`): a `git commit`, `tag`,
  `merge` or `stash` command, or a `gh pr` or `gh issue` create, edit, comment or
  review command, with an email address, a home-directory path (macOS, Linux,
  Windows or `~/`), or a term from the user's own `commit-message-terms` list
  pauses and asks. The command is cut into parts at `;`, `&&`, `||`, `|`, `&` and
  line breaks, outside quotes and heredoc bodies, and only the part that is itself
  one of these commands is read, so a chained `cp /Users/x/f /tmp` does not trigger
  it. What is piped into the command is read too (an `echo` or `printf` text, or
  the files a `cat` names). A message file (`-F`, `--file`, `--body-file`, or a `<`
  redirect) is read, and its own path is not counted.
- Fixes the working-directory lookup for a `cd <dir>` or `git -C <dir>` prefix whose
  directory is quoted or has a backslash before a space. It fell back to the current
  directory, so the checks that read repository state (push identity, branch delete,
  attribution, new files) looked at the wrong repository.

## 0.1.0

First release of git-agent-guard. It provides a Claude Code PreToolUse adapter and
portable shell checks for Git workflow decisions, with managed and advisory modes.
The generic `AGENTS.md` snippet supplies guidance for other agents but does not
enforce the checks.

- Separates staging from committing, asks about newly tracked files, and prevents
  agent-initiated pull request merges.
- Checks branch deletion for unmerged or unpushed work and WIP stashes, including
  branches whose changes reached the base through rebase or squash ([#1](https://github.com/sabilmakbar/git-agent-guard/pull/1)).
- Detects hidden Git invocations and asks before privilege escalation; optional
  checks cover remote-specific identity and repository attribution policy ([#2](https://github.com/sabilmakbar/git-agent-guard/pull/2)).
- Installs the Claude Code hook without replacing unrelated settings, runs its test
  suites before installation, and provides a documented uninstall path.
