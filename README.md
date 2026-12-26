# Claude–Codex Collaboration Skills

Agent skills that let [Claude Code](https://code.claude.com/docs) and [Codex](https://github.com/openai/codex) delegate work to each other, such as design discussion, implementation, code review, investigation, and browser checks.

There is one skill for each direction:

| Direction | Skill | Install script | Installed to |
|---|---|---|---|
| Claude → Codex | `codex-collab` | `claude-to-codex.sh` (Windows: `claude-to-codex.ps1`) | `~/.claude/skills/` |
| Codex → Claude | `claude-collab` | `codex-to-claude.sh` | `~/.codex/skills/` |

**You normally need only one of them.** Choose the one for the agent you work in: if you mainly use Claude Code and want it to call Codex, install Claude → Codex, and vice versa.

Both skills run the other agent's CLI non-interactively and return its final answer. Runs are read-only by default, with write and network access enabled per task. Sessions can be resumed for follow-ups.

## Requirements

- A supported platform:
  - Claude → Codex: Linux or Windows 11
  - Codex → Claude: Linux
- The CLI of the agent being called, installed and signed in:
  - Claude → Codex: Codex CLI
  - Codex → Claude: Claude Code CLI (the skill also needs Python 3)
- For browser checks: Node.js (`npx`) and a browser that Playwright MCP can use

You do not need the CLI of the calling agent. Use whichever interface you normally work in, such as an IDE extension.

Both skills rely on the called agent's sandbox, so problems with the sandbox setup on your system can affect them.

## Installation

Clone this repository to a permanent location, then run the script for the direction you want from the repository root:

```bash
# Claude → Codex
./claude-to-codex.sh install

# Codex → Claude
./codex-to-claude.sh install
```

On Windows (Claude → Codex only), run this in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\claude-to-codex.ps1 install
```

The script creates a symlink (on Windows, a junction, which needs no administrator rights) to the skill in this repository, so changes from `git pull` take effect without reinstalling. It does not overwrite an existing file, directory, or link that points elsewhere.

If you want to move or delete the repository, uninstall first. Otherwise the link will be left broken.

## Uninstallation

```bash
# Claude → Codex
./claude-to-codex.sh uninstall

# Codex → Claude
./codex-to-claude.sh uninstall
```

On Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\claude-to-codex.ps1 uninstall
```

This removes only the link created by the install script. The repository itself is left in place.

## Usage

Ask your agent in plain language. You can hand over a single task or have the two agents work together through a longer one.

In Claude Code:

- "Write a spec for the CSV export feature. Have Codex review each draft, and revise it until no major issues remain."
- "Investigate this flaky test and have Codex investigate it independently. Compare your conclusions before fixing anything."

In Codex:

- "Split this feature with Claude: you take the API, Claude takes the UI. Review each other's changes before finishing."
- "Have Claude implement the plan in `docs/plan.md`. Review the diff, run the tests, and send any problems back to Claude until they are fixed."

These examples work in either direction; just swap the agent names.

Prompts, and any files the other agent reads, are sent to that agent's provider (OpenAI or Anthropic).

## Windows sandbox

On Windows, `codex-collab` follows the sandbox set in `~/.codex/config.toml`. If none is set, it asks Codex to use [MXC](https://learn.chatgpt.com/docs/windows/windows-sandbox.md), with the `elevated` sandbox as the fallback.

- MXC needs Windows 11 24H2 (build 26100.9278 or later) or 25H2 (build 26200.9278 or later).
- The `elevated` sandbox may need a one-time setup with administrator rights.
- Git Bash and other MSYS tools do not start under MXC. If Codex needs them, for example to run `.sh` tests, use `elevated`:

  ```toml
  [features]
  prefer_mxc = false

  [windows]
  sandbox = "elevated"
  ```

## Playwright MCP

Both skills support browser checks through [Playwright MCP](https://github.com/microsoft/playwright-mcp). Ask for a browser check, and the agent enables it for that run with a headless, isolated browser. You do not need to add Playwright MCP to your own Claude Code or Codex configuration.

- Playwright MCP runs outside the agent's sandbox, so it can access external websites and write files even in a read-only run.
- Both skills launch Playwright MCP with `npx`, which can fetch the npm package at startup.

## License

[MIT-0](LICENSE)
