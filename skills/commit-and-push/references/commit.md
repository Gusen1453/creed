# Commit and push (git side)

Sections §0–§3 of **commit-and-push**: confirm the workspace, split into batches, commit each batch, push the feature branch. The MR/PR side is [mr-pr.md](mr-pr.md); host CLI traps are [host-cli.md](host-cli.md).

## §0 Confirm workspace, branch, upstream

Run in the **current workspace git root** (worktree or main checkout — both OK):

```bash
git rev-parse --show-toplevel
git branch --show-current
git branch -vv
git rev-parse --abbrev-ref @{upstream} 2>/dev/null || true
git worktree list
git status
git remote -v
```

**Protected if any of these hold → STOP** (no commit, no push):

- Current branch is protected (`main` / `master` / `pro` / `test`, or repo-documented equivalents)
- `@{upstream}` resolves to `origin/<protected>`
- Planned push target is `origin/<protected>`

If upstream wrongly tracks a protected branch: `git branch --unset-upstream` (or retarget to `origin/<feature>`) before continuing. **Never** push to the protected remote branch to "fix" it.

| Scenario | Action |
|----------|--------|
| Feature branch (`feat/*`, `fix/*`, `chore/*`, `docs/*`, …); upstream not protected | Proceed; push `origin HEAD` |
| Same, whether or not under `.worktrees/` | Proceed |
| On protected branch | **Stop**; create/switch to a feature branch first |
| Upstream is protected | **Stop** or fix upstream first |

Record for the final report: toplevel path, worktree?, branch, upstream, push target.

## §0.5 Learn this repo's convention before writing any copy

**The repo's own convention wins. Everything this skill says about message format, language, and scope is a default that applies only when the repo has no convention of its own.** A repo under a company-mandated workflow (a house `git-commit` skill, a CI check, a style guide) has one — follow it, and do not "correct" its commits toward this skill's defaults.

The scripts below ship with this skill. Resolve the directory once — it is wherever this file's `scripts/` sits (a global install puts it at `~/.agents/skills/commit-and-push`):

```bash
CAP="${CREED_CAP:-$HOME/.agents/skills/commit-and-push}"   # or your checkout's skills/commit-and-push
bash "$CAP/scripts/check-convention.sh" convention
```

It reads the repo's own history and reports what it found, with the source of every rule:

```
  scope            no   (detected (no-scope))
  language         cjk  (detected (cjk))
  subject limit    72 chars  (default ...)
  types            feature fix bugfix hotfix refactor chore docs ...
                          (config)
```

Rules come from three places, in this order:

1. **`.creed/git-convention.conf` in the repo** — authoritative when present. This is how a repo with a mandated workflow pins it (the checker's header lists the keys).
2. **Detected from history** — scope usage, language, and the type vocabulary. Reported as `detected (<what it saw>)`.
3. **This skill's defaults** — only where neither exists. Reported as `default`, never as a fact about the repo.

**Never infer the convention from the hostname.** A self-hosted GitLab named after its company says nothing about how its commits are written, and neither does a lone `.github/` directory in a GitLab project. Read the history or the config, or ask.

Then run the gate:

```bash
bash "$CAP/scripts/install-hook.sh"        # installs a commit-msg hook for this repo
```

The hook blocks a non-compliant subject at commit time and names the rule and its source, so the message is fixed while the change is still in hand rather than after a push. It refuses to overwrite a hook it did not write — merge its one line in by hand instead. `--check` reports state, `--remove` uninstalls.

## §1 Inspect and plan batches

```bash
git status
git diff
git diff --cached
git log --oneline -10
```

Split by **logical units** (each batch: one intent, independently reviewable):

- Separate feature / fix / refactor / test / docs / chore — using **this repo's own type words** (§0.5), not necessarily the ones listed here
- Keep product code apart from pure tests/fixtures/recordings when the story differs
- Split unrelated subsystems
- Never smuggle drive-by cleanups into a feature commit

Briefly list the batch plan (files + proposed `type`). **Execute by default**; ask only when batch ownership is ambiguous.

**A repo may forbid batching** — e.g. a house workflow that mandates one `git add -A` commit. If its own convention says that, follow it and say so; a forced split is not worth breaking a mandated workflow over.

## §1.5 Voice

The commit is the closest piece of copy to what the user actually asked for — it should read almost like their own request. Who each piece of copy is for, where the wording comes from, and the "say it plainly" rules all live in one place: **[voice.md](voice.md)**. Read it before writing any copy (commit, MR, tag, release).

## §2 Commit each batch

Re-check: branch and upstream are not protected. Else **STOP**.

### Staging: `add -A` first, then unstage the later batches

Some workflows mandate `git add -A` so untracked files are never missed. That requirement is real, and it is not in conflict with batching — **stage everything, then unstage what does not belong to this batch**:

```bash
git add -A                                    # nothing untracked can be missed
git restore --staged <the later batches' files>
git diff --cached --stat                      # this batch, and only it
```

Unstaging only touches the index — the files stay in the working tree for their own batch. The one thing to watch: `git diff --cached` must be read **before** committing, because that is now the only place the batch boundary is visible.

### Message

The format comes from **this repo's convention** (§0.5), not from this file:

- **Conventional shape** — `type: subject`, or `type(scope): subject` when the repo uses scopes. Check with `bash "$CAP/scripts/check-convention.sh" convention`; the hook blocks a subject that violates it.
- **Language** — whatever the repo writes. Do not translate a repo's Chinese commits to English or the reverse to match this skill.
- **Subject** — one line, outcome verb first, and short: the checker's limit is 72 by default. Say *why*, not which files.
- **Body** (optional) — 1–2 sentences of context a reviewer needs.
- Run the subject past the checker before committing rather than relying on the hook to catch it after the fact:

```bash
bash "$CAP/scripts/check-convention.sh" message "type: subject"
```

```bash
git commit -m "$(cat <<'EOF'
type: short statement of intent

Optional body for context reviewers need.
EOF
)"
```

PowerShell:

```powershell
git commit -m @"
type: short statement of intent

Optional body for context reviewers need.
"@
```

Read the hook's rejection as a fix instruction, not an obstacle: it names the rule and where the rule came from.

Then `git status`. If a hook fails: **fix and make a NEW commit**. Do not amend unless all amend-safety conditions hold (user asked, or hook auto-modified files after a commit *you* created in this conversation; HEAD not pushed).

Also:

- Skip secrets (`.env`, credentials, tokens); warn and leave them unstaged
- Never `reset --hard` / destructive git unless the user explicitly asks

## §3 Push the feature branch

```bash
git branch --show-current
git status
git log --oneline @{u}..HEAD 2>/dev/null || git log --oneline "origin/$(git branch --show-current)..HEAD" 2>/dev/null || true
```

- Protected branch or protected upstream → **STOP**
- Else: `git push -u origin HEAD`
- If remote moved: `git pull --rebase origin <branch>`, resolve, push again
- If force seems required: **ask the user first**. Never force-push to protected branches (`main`/`master`/`pro`/`test`/…).

### Push auth fails in a non-interactive shell (real trap)

Symptom: `fatal: Cannot prompt because user interactivity has been disabled.` / `unable to get password from user`. The remote is HTTPS and git wants a credential the sandbox can't prompt for.

Fix once per machine:

```bash
gh auth setup-git      # wires gh's credential helper into git; HTTPS pushes then use the gh token
```

Then retry. (`gh` being logged in is not enough on its own — it must be the configured credential helper, and the remote must be HTTPS for this to apply. If you cannot fix it, ask the user to run `git push` themselves.)
