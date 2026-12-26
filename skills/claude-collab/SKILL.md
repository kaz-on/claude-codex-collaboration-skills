---
name: claude-collab
description: Collaborate with Claude Code through the local Claude CLI by delegating design, implementation, review, investigation, or browser testing and collecting its results. Use when the user asks to consult Claude, have Claude do part of a task, or continue an earlier Claude collaboration.
---

# Working with Claude Code

Use the runner in `scripts/` beside this file. Use `claude-run.py` on Linux or WSL2 and `claude-run.ps1` on native Windows. Both run one non-interactive Claude turn and save its session UUID, events, and final answer.

## Delegate a task

Run the script through the shell execution tool with a short initial yield (for example, `yield_time_ms: 1000`). Retain the returned command session ID and collect its output with the corresponding wait or write_stdin tool. While Claude works, advance independent work. Wait for completion before relying on the result.

On Linux or WSL2:

```bash
~/.codex/skills/claude-collab/scripts/claude-run.py -C /path/to/repo --write <<'PROMPT'
Implement the following change: ...
Run the relevant tests, do not commit, and report changed files, test results, and open issues.
PROMPT
```

On native Windows, invoke the runner directly from PowerShell:

```powershell
# If this session's execution policy blocks the local script:
# Set-ExecutionPolicy -Scope Process Bypass -Force
@'
Review the proposed change in docs/plan.md. Report findings with file and line references.
'@ | & "$HOME\.codex\skills\claude-collab\scripts\claude-run.ps1" -C 'C:\path\to\repo'
```

On Windows, `--write` allows file edits, but commands that need approval, such as `npm test`, are denied. Prefer `--write` and run the tests yourself. Use `--auto` when Claude must run them. A denied command still gives exit status 0, so check the `permission denials` count in the output. For follow-ups, use the same PowerShell form with `--resume <session-uuid>`. Pass `--model`, `--effort`, or `--playwright` as needed under the same rules as on Linux.

Claude needs access to its authenticated API and writes its conversation state under `~/.claude`. In the managed Codex workspace sandbox, launching Claude with these permissions normally requires `exec_command` with `sandbox_permissions: "require_escalated"`. Request this for the specific wrapper invocation and explain its purpose and selected permission profile. Respect the host's approval decision. The Claude settings configured by the wrapper govern Claude's actions after launch.

## Choose permissions

| Task | Options |
|---|---|
| Design, investigation, review | none (read-only file tools) |
| Implementation and test commands | Linux or WSL2: `--write`. Native Windows: `--write` for edits only, `--auto` if Claude must also run commands |
| Restrict shell network access to specific destinations | Linux or WSL2 with `--write --net example.com` (repeat for each required destination) |
| Browser testing | `--playwright`, plus `--write` if editing or running tests |
| Classifier-reviewed operations | `--auto` (implies write) |

- Default mode exposes Read, Glob and Grep. For a review, supply the diff, comparison range and relevant context in the prompt or a readable input file. Codex can gather git metadata itself.
- Write mode uses `acceptEdits`. Non-interactive runs deny operations that still require confirmation. `--auto` selects Claude's classifier-based permission mode. Its availability depends on the account and policy.
- On Linux and WSL2, write and auto modes require the Bash sandbox. It protects Git metadata, blocks unsandboxed retries, and limits shell network destinations to the `--net` list (hostnames, optionally ports). Claude's API connection is separate.
- On native Windows, approved Bash and PowerShell commands run without Claude's OS sandbox. They can reach files and network destinations available to the process, including paths outside the working directory. For shell isolation or a `--net` allowlist, run the Linux runner in WSL2 with Claude Code and Python 3 installed there.
- `--playwright` starts a separate headless, isolated local browser via npx, which can fetch the npm package at startup. MCP calls run outside Claude's Bash sandbox and can access websites and write browser artifacts. Use it when the browser work is authorized. Its automatic artifacts are stored under the run's `playwright/` directory.
- On Linux, Bash's sandboxed localhost may differ from the host browser's localhost. If needed, start the test server yourself under an appropriate authorized execution environment, then pass its URL to Claude.
- If a permission is insufficient, review the specific failure before resuming with only the additional access needed. Claude's modes cannot override the outer Codex sandbox or managed policy.

## Model and reasoning effort

Pass `--model` and `--effort` only as requested by the user. The options are independent. Leave unspecified values to Claude Code; do not select a model or effort based on the task.

```bash
~/.codex/skills/claude-collab/scripts/claude-run.py -C /path/to/repo --model <model> --effort <effort> <<'PROMPT'
<prompt>
PROMPT
```

- A new session without either option uses Claude Code's active defaults. The wrapper uses `--restricted`, so user, project, and local settings files (including `~/.claude/settings.json`) are ignored. Managed settings, environment overrides, and the model's own defaults still apply.
- A resumed conversation normally keeps its saved model. Pass `--model` on resume if the user requests a change. Claude Code can recalculate effort at launch; repeat the last user-specified `--effort` on resume to preserve that choice, unless the user asks to change it. If no effort was specified, leave it out.
- If the user provides a partial or informal name, consult `claude --help` and the [model configuration reference](https://code.claude.com/docs/en/model-config) for aliases, exact model IDs, and supported effort levels. Ask the user if multiple choices fit.
- If Claude rejects a requested value or reports a fallback or unsupported effort, report that to the user. Do not choose a replacement on your own.

## Write the prompt

Claude cannot see this conversation. Provide the goal, project path, relevant files, decisions already made, completion criteria, commands to test, and the expected report. In implementation tasks ask Claude to avoid commits and unrelated changes. For independent work, give explicit file ownership and ask Claude to handle the work itself without delegation back to Codex. Keep secrets out of the prompt and shared inputs, which are sent to the Claude API.

## Continue a session

```bash
~/.codex/skills/claude-collab/scripts/claude-run.py -C /path/to/repo --write --resume <session-uuid> <<'PROMPT'
<follow-up>
PROMPT
```

Specify the working directory and permission options on every turn. Resume by full UUID to avoid selecting another conversation.

## Collect and verify

The script prints the process exit status, session UUID, record directory, permission denials, and final answer. Records include the original prompt, settings, `events.jsonl`, `stderr.log`, and `result.md` / `result.json` when available. Use the raw events to diagnose failed or partial work; a successful exit alone does not guarantee that the requested task was completed.

For implementation, inspect the actual diff and run relevant tests. For review, verify findings against the code before applying them. Ask for corrections using the saved session UUID. Report what Claude completed, what Codex verified, and any unresolved disagreement.

Read-only tasks can overlap. For parallel writers, use separate Git worktrees or clearly disjoint file ownership. Avoid editing a file while Claude is changing it.

Tested with Claude Code 2.1.355 and 2.1.357 on Linux, and 2.1.358 with Windows PowerShell 5.1 on Windows 11. If the CLI changes, consult `claude --help` and the [Claude Code CLI reference](https://code.claude.com/docs/en/cli-reference).
