# Claude–Codex Collaboration Skills

Agent skills that let [Claude Code](https://code.claude.com/docs) and [Codex](https://github.com/openai/codex) delegate work to each other, such as design discussion, implementation, code review, investigation, and browser checks.

There is one skill for each direction:

| Direction | Skill | Install script | Installed to |
|---|---|---|---|
| Claude → Codex | `codex-collab` | `claude-to-codex.sh` | `~/.claude/skills/` |
| Codex → Claude | `claude-collab` | `codex-to-claude.sh` | `~/.codex/skills/` |

**You normally need only one of them.** Choose the one for the agent you work in: if you mainly use Claude Code and want it to call Codex, install Claude → Codex, and vice versa.

Both skills run the other agent's CLI non-interactively and return its final answer. Runs are read-only by default, with write and network access enabled per task. Sessions can be resumed for follow-ups.

## Requirements

- Linux (other platforms are not supported)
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

The script creates a symlink to the skill in this repository, so changes from `git pull` take effect without reinstalling. It does not overwrite an existing file, directory, or symlink that points elsewhere.

If you want to move or delete the repository, uninstall first. Otherwise the symlink will be left broken.

## Uninstallation

```bash
# Claude → Codex
./claude-to-codex.sh uninstall

# Codex → Claude
./codex-to-claude.sh uninstall
```

This removes only the symlink created by the install script. The repository itself is left in place.

## Usage

Ask your agent in plain language, for example:

- In Claude Code: "Ask Codex to review my uncommitted changes."
- In Codex: "Have Claude implement this, then check the result."

Prompts, and any files the other agent reads, are sent to that agent's provider (OpenAI or Anthropic).

## Playwright MCP

Both skills support browser checks through [Playwright MCP](https://github.com/microsoft/playwright-mcp). Ask for a browser check, and the agent enables it for that run with a headless, isolated browser. You do not need to add Playwright MCP to your own Claude Code or Codex configuration.

- Playwright MCP runs outside the agent's sandbox, so it can access external websites and write files even in a read-only run.
- Both skills launch Playwright MCP with `npx`, which can fetch the npm package at startup.

## License

[MIT-0](LICENSE)
