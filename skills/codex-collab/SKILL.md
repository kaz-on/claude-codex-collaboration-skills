---
name: codex-collab
description: Work with the Codex CLI as a collaborator by delegating design discussion, implementation, code review, investigation, or browser checks, running it in the background and collecting the result. Use when the user asks, in any language, to have Codex do, review, or implement something, to consult Codex, or to get a second opinion, and when continuing an earlier Codex session. Do not use when the user names a /codex:* plugin command.
---

# Working with Codex

Send work to Codex through the runner in `scripts/`, next to this SKILL.md: `codex-run.sh` on Linux, `codex-run.ps1` on Windows. Both take the same options and print the same output. The runner sets permissions, saves the result, and captures the session ID.

## Send a task

Run it with `run_in_background: true`. A notification arrives when it finishes, so do not poll. When notified, read the output file.

On Linux, use the Bash tool:

```bash
~/.claude/skills/codex-collab/scripts/codex-run.sh -C <repo> --write <<'PROMPT'
<prompt>
PROMPT
```

On Windows, use the PowerShell tool. Keep the closing `'@` at the start of its line:

```powershell
@'
<prompt>
'@ | & "$HOME\.claude\skills\codex-collab\scripts\codex-run.ps1" -C '<repo>' --write
```

If the execution policy blocks the script, tell the user. With their approval, put `Set-ExecutionPolicy -Scope Process Bypass -Force` on the first line of the same call; it affects only that process.

The examples below use the Linux form. On Windows, pass the same options to `codex-run.ps1`. If the PowerShell tool is unavailable there, run `codex-run.sh` with the Bash tool (Git Bash).

The output contains the exit code, session ID, records directory, and Codex's final answer. To see what happened during the run, read `events.jsonl` and `stderr.log` in the records directory.

## Choose permissions

Start with the least the task needs.

| Task | Options |
|---|---|
| Design discussion, investigation, review with a specific focus | none (read-only) |
| Standard review of a diff | `--review uncommitted` / `base:main` / `commit:SHA` |
| Implementation | `--write` |
| Adding dependencies, tests that use localhost | `--write --net` |
| Browser checks | the above + `--playwright` |
| Work whose permission needs cannot be predicted | `--auto` |

- If a run stops for lack of permission, add only the missing one and `--resume`.
- `--auto` has a separate AI review each action outside the sandbox and run it if approved. Writes outside the working directory and commits can get through. When using it, write "do not commit" and "do not change anything outside the working directory" in the prompt, then check `git log` and `git status` afterwards.
- `--playwright` starts a headless, isolated browser defined by the script, so the options in `~/.codex/config.toml` do not matter. Without it, Playwright MCP is turned off for that run. Pass it again on resume.
- Playwright MCP runs outside the sandbox. Even in a read-only run it can reach external sites and write files. Screenshots and snapshots go to `playwright/` in the records directory by default.
- `--isolated` keeps no login state between runs. If a check needs a signed-in page, say in the prompt how to sign in with a test account.
- Do not use `danger-full-access` or `--dangerously-bypass-approvals-and-sandbox` unless the user explicitly asks for it.

## Windows sandbox

- The runner follows the Windows sandbox set in `~/.codex/config.toml`. If none is set, it asks Codex to use MXC, with `elevated` as the fallback. The fallback may need a one-time administrator setup.
- Git Bash and other MSYS tools (`bash.exe`, `ls.exe`) do not start under MXC; they exit with `0xC0000142` (-1073741502). `git.exe` works. If the task depends on them, such as running `.sh` tests, run those commands yourself, or tell the user that `elevated` supports them. It takes effect only with `prefer_mxc` off.
- Do not change the user's `config.toml` without being asked.

## Model and reasoning effort

Pass `--model` or `--effort` only when the user specifies one. Otherwise leave both out; do not pick values based on the task. The two are independent, so pass only what was specified.

```bash
~/.claude/skills/codex-collab/scripts/codex-run.sh -C <repo> --model <model> --effort <effort> <<'PROMPT'
<prompt>
PROMPT
```

- With neither option, a new session uses `model` and `model_reasoning_effort` from `~/.codex/config.toml`.
- A resumed session keeps the model and effort it was using, not those in `config.toml`. Pass the options on resume only when the user asks to change them.
- If the user gives a partial or informal name, look up the exact model name and its supported efforts by searching `~/.codex/models_cache.json` for `"(slug|effort|visibility)":`. Each model lists its `slug`, then its efforts, then its `visibility`. Use only models whose `visibility` is `list`. The file is large, so do not read all of it.

  If more than one model fits, ask the user.
- If Codex rejects the value, report the error to the user. Do not switch to another model or effort on your own.

## Write the prompt

Codex cannot see this conversation. Include:

- The goal, the background, and paths to the relevant files
- Decisions already made, and what must not be changed
- Completion criteria, and the test commands to run
- What to report back: changes made, test results, open issues
- For implementation, "do not commit"

Leave out secrets. The prompt is sent to OpenAI.

## Continue a session

```bash
~/.claude/skills/codex-collab/scripts/codex-run.sh -C <repo> --write --resume <session-id> <<'PROMPT'
<follow-up>
PROMPT
```

Pass the permissions every time; the script turns off any that are not given. Always resume by ID so that the wrong session is not picked up.

## After the result arrives

1. For implementation, read the actual changes with `git diff` and `git status`, and run the tests yourself. Codex's report alone does not make the work done.
2. For review findings, read the code and judge whether each one is correct before acting on it.
3. If something needs fixing, give specific feedback in the same session with `--resume`.
4. Tell the user separately what Codex did, what you verified yourself, and where you and Codex disagree.
5. Make commits yourself, and only when the user asks. Do not give Codex write access to `.git`: it could rewrite hooks, which would then run outside the sandbox.

## Working in parallel

- Read-only tasks can run at the same time.
- Do not run two writing tasks in the same directory at once. To run them in parallel, give each its own directory with `git worktree`.
- While Codex is writing, do not edit the same files yourself.

## Tested environment

codex-cli 0.179.0 on Linux (2026-12-23) and 0.180.0 on Windows 11 (2026-12-26). If an option stops working, check `codex exec --help` for changes. `-c` is marked deprecated, but it is used here because `exec resume` has no `-s`.
