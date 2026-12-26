#!/usr/bin/env python3
"""Run one Claude Code turn and retain its events, output, and session ID."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


def parse_args():
    parser = argparse.ArgumentParser(prog="claude-run.py", description=__doc__, allow_abbrev=False)
    parser.add_argument("-C", dest="cwd", type=Path, default=Path.cwd(), help="working directory")
    parser.add_argument("--write", action="store_true", help="allow workspace edits and sandboxed Bash")
    parser.add_argument("--net", action="append", default=[], metavar="DOMAIN",
                        help="allow a Bash network destination; repeatable")
    parser.add_argument("--playwright", action="store_true", help="enable cached, isolated Playwright MCP")
    parser.add_argument("--auto", action="store_true", help="Claude auto permission mode; implies --write")
    parser.add_argument("--resume", metavar="UUID", help="continue a saved session")
    parser.add_argument("--model", help="Claude model name or alias")
    parser.add_argument("--effort", help="Claude effort level")
    parser.add_argument("--out", type=Path, help="empty records directory; defaults to a temporary directory")
    args = parser.parse_args()
    args.write = args.write or args.auto
    if args.net and not args.write:
        parser.error("--net requires --write or --auto")
    if any(not domain or re.search(r"[/\s]", domain) for domain in args.net):
        parser.error("--net takes a hostname (optionally with a port), not a URL")
    if args.resume and not re.fullmatch(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", args.resume):
        parser.error("--resume requires the full session UUID")
    return args


def save_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def git_path(option, fallback):
    try:
        result = subprocess.run(["git", "rev-parse", "--path-format=absolute", option],
                                capture_output=True, text=True)
        if result.returncode == 0:
            return result.stdout.strip()
    except FileNotFoundError:
        pass
    return str(fallback)


def build_command(args, out):
    # Protect the worktree's .git pointer and the actual Git metadata directories.
    git_pointer = Path.cwd() / ".git"
    git_dir = git_path("--absolute-git-dir", git_pointer)
    protected = sorted({str(git_pointer), git_dir, git_path("--git-common-dir", git_dir)})
    settings = {
        "permissions": {"deny": [
            f"Edit(/{directory}{suffix})"
            for directory in protected for suffix in ("", "/**")
        ]},
        "sandbox": {
            "enabled": True,
            "failIfUnavailable": True,
            "autoAllowBashIfSandboxed": args.write,
            "allowUnsandboxedCommands": False,
            "filesystem": {"denyWrite": protected},
            "network": {"allowedDomains": args.net, "strictAllowlist": True},
        },
    }
    save_json(out / "settings.json", settings)
    mode = "auto" if args.auto else "acceptEdits" if args.write else "dontAsk"
    tools = ["Read", "Glob", "Grep"]
    if args.write:
        tools.extend(["Edit", "Write", "Bash"])
    command = [
        "claude", "--print", "--output-format", "stream-json", "--verbose",
        "--restricted", "--strict-mcp-config", "--permission-mode", mode,
        "--permission-prompts", "none", "--settings", str(out / "settings.json"),
    ]
    if args.playwright:
        browser_out = out / "playwright"
        browser_out.mkdir()
        save_json(out / "mcp.json", {"mcpServers": {"playwright": {
            "command": "npx",
            "args": ["--offline", "--yes", "@playwright/mcp@latest", "--headless",
                     "--isolated", "--output-dir", str(browser_out), "--file-paths", "absolute"],
        }}})
        tools.append("ToolSearch")
        command.extend([
            "--mcp-config", str(out / "mcp.json"), "--add-dir", str(browser_out),
            "--allowedTools", "mcp__playwright__*",
            "--disallowedTools", "mcp__playwright__browser_run_code_unsafe",
        ])
    command.extend(["--tools", ",".join(tools)])
    for flag in ("resume", "model", "effort"):
        value = getattr(args, flag)
        if value:
            command.extend([f"--{flag}", value])
    print(f"permission mode: {mode}; write={int(args.write)}; playwright={int(args.playwright)}", flush=True)
    return command


def report_result(out, exit_code, playwright):
    init, result = {}, {}
    with (out / "events.jsonl").open(encoding="utf-8", errors="replace") as events:
        for line in events:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if not isinstance(event, dict):
                continue
            if event.get("type") == "system" and event.get("subtype") == "init":
                init = event
            elif event.get("type") == "result":
                result = event
    answer = result.get("result")
    if isinstance(answer, str):
        (out / "result.md").write_text(answer + "\n", encoding="utf-8")
    if result:
        save_json(out / "result.json", result)
    success = result.get("subtype") == "success" and not result.get("is_error")
    if playwright and not any(
        server.get("name") == "playwright" and server.get("status") == "connected"
        for server in init.get("mcp_servers", [])
    ):
        print("Playwright MCP was not connected; see events.jsonl and stderr.log.", file=sys.stderr)
        success = False
    exit_code = exit_code or (0 if success else 1)
    session = result.get("session_id") or init.get("session_id") or "unknown"
    print(f"exit: {exit_code}")
    print(f"session: {session}")
    if init:
        print(f"model: {init.get('model', 'unknown')}")
        print(f"Claude Bash sandbox enabled: {init.get('sandbox_enabled', 'unknown')}")
    if result:
        print(f"permission denials: {len(result.get('permission_denials') or [])}")
    if isinstance(answer, str):
        print("--- result ---")
        print(answer)
    else:
        print("--- no final answer ---")
    if exit_code:
        print(f"See {out / 'stderr.log'} and {out / 'events.jsonl'} for diagnostics.")
    return exit_code


def main():
    args = parse_args()
    os.umask(0o077)
    for command in ("claude", "npx") if args.playwright else ("claude",):
        if not shutil.which(command):
            raise ValueError(f"{command} not found")
    if args.out:
        out = args.out.resolve()
        out.mkdir(parents=True, exist_ok=True)
        if any(out.iterdir()):
            raise ValueError("records directory must be empty")
    else:
        out = Path(tempfile.mkdtemp(prefix="claude-run."))
    os.chdir(args.cwd)
    prompt = sys.stdin.buffer.read()
    if not prompt.strip():
        raise ValueError("empty prompt (pass it on stdin)")
    (out / "prompt.md").write_bytes(prompt)
    print(f"records: {out}", flush=True)
    command = build_command(args, out)
    with (out / "prompt.md").open("rb") as stdin, \
         (out / "events.jsonl").open("wb") as stdout, \
         (out / "stderr.log").open("wb") as stderr:
        exit_code = subprocess.run(command, stdin=stdin, stdout=stdout, stderr=stderr).returncode
    if exit_code < 0:
        exit_code = 128 - exit_code
    return report_result(out, exit_code, args.playwright)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        print(f"claude-run: {error}", file=sys.stderr)
        sys.exit(2)
