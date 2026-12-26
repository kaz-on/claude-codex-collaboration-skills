#!/usr/bin/env bash
# Send one task to the Codex CLI, then print the result and session ID.
# Every permission is set explicitly on each run, because resume restores only some
# of the previous run's permissions.
# codex-run.ps1 is the Windows counterpart. Keep the options and the output format the same.
set -uo pipefail

usage() {
  cat <<'U'
usage: codex-run.sh [options] < prompt
  -C DIR            working directory (default: current)
  --write           allow writes in the working directory (default: read-only)
  --net             allow network and localhost (requires --write or --auto)
  --playwright      enable headless, isolated Playwright MCP (runs outside
                    the sandbox; off without this option)
  --auto            let an AI reviewer approve actions outside the sandbox
                    (equivalent to --approve-for-me)
  --resume ID       continue an existing session
  --review TARGET   built-in review: uncommitted | base:BRANCH | commit:SHA (no prompt)
  --model M         model (default: not passed; see below)
  --effort E        model_reasoning_effort (default: not passed; see below)
  --out DIR         empty records directory (default: new temporary directory)

Without --model/--effort, a new session uses config.toml and a resumed session
keeps the values it was using.
U
}
die() { echo "codex-run: $*" >&2; exit 2; }

dir=$PWD write=0 net=0 pw=0 auto=0 resume= review= model= effort= out=
while (($#)); do
  case $1 in
    -C|--resume|--review|--model|--effort|--out) [[ -n ${2-} ]] || die "$1 requires a value" ;;
  esac
  case $1 in
    -C) dir=$2; shift 2 ;;
    --write) write=1; shift ;;
    --net) net=1; shift ;;
    --playwright) pw=1; shift ;;
    --auto) auto=1; shift ;;
    --resume) resume=$2; shift 2 ;;
    --review) review=$2; shift 2 ;;
    --model) model=$2; shift 2 ;;
    --effort) effort=$2; shift 2 ;;
    --out) out=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
done
((net && !write && !auto)) && die "--net requires --write or --auto"
[[ -n $review && ( -n $resume || $write = 1 || $auto = 1 ) ]] && die "--review cannot be combined with --resume, --write or --auto"

if [[ -n $out ]]; then
  mkdir -p "$out" && out=$(cd "$out" && pwd) && entries=$(ls -A "$out") || exit 2
  [[ -z $entries ]] || die "records directory must be empty: $out"
else out=$(mktemp -d "${TMPDIR:-/tmp}/codex-run.XXXXXX") || exit 2; fi
cd "$dir" || die "cannot enter directory: $dir"
# Under Git Bash, paths embedded in -c values are not converted automatically.
windows=0; command -v cygpath >/dev/null && { windows=1; out=$(cygpath -m "$out"); }

sandbox=read-only; ((write || auto)) && sandbox=workspace-write
opts=(--json -o "$out/result.md" --skip-git-repo-check
  -c "sandbox_mode=\"$sandbox\"" -c 'sandbox_workspace_write.writable_roots=[]')
((net)) && opts+=(-c sandbox_workspace_write.network_access=true) \
        || opts+=(-c sandbox_workspace_write.network_access=false)
((auto)) && opts+=(-c 'approval_policy="on-request"' -c 'approvals_reviewer="auto_review"') \
         || opts+=(-c 'approval_policy="never"')
# With no Windows sandbox configured, Codex silently turns workspace-write into read-only.
# Prefer MXC with elevated as the fallback, but leave the user's own choice alone.
if ((windows)); then
  config=${CODEX_HOME:-$HOME/.codex}/config.toml
  if ! awk '/^[ \t]*\[/ { s = ($0 ~ /^[ \t]*\[[ \t]*windows[ \t]*\]/) }
            (s && /^[ \t]*sandbox[ \t]*=/) || /^[ \t]*windows[ \t]*(\.[ \t]*sandbox[ \t]*=|=[ \t]*\{.*sandbox[ \t]*=)/ { found = 1 }
            END { exit !found }' "$config" 2>/dev/null; then
    opts+=(-c 'windows.sandbox="elevated"')
    grep -qE '^[^#]*prefer_mxc[[:space:]]*=' "$config" 2>/dev/null || opts+=(-c features.prefer_mxc=true)
  fi
fi
# Define Playwright here instead of relying on config.toml. -c merges with an existing
# definition, so "enabled" is always set, and the full definition is always passed
# because enabled=false alone is an error when config.toml has no such server.
pw_enabled=false
((pw)) && { pw_enabled=true; mkdir -p "$out/playwright" || exit 2; }
pw_out=${out//\\/\\\\}; pw_out=${pw_out//\"/\\\"}/playwright
opts+=(
  -c "mcp_servers.playwright.enabled=$pw_enabled"
  -c 'mcp_servers.playwright.command="npx"'
  -c "mcp_servers.playwright.args=[\"-y\",\"@playwright/mcp@latest\",\"--headless\",\"--isolated\",\"--output-dir\",\"$pw_out\",\"--file-paths\",\"absolute\"]"
  -c 'mcp_servers.playwright.default_tools_approval_mode="approve"'
  -c 'mcp_servers.playwright.disabled_tools=["browser_run_code_unsafe"]'
)
[[ -n $model ]] && opts+=(-m "$model")
[[ -n $effort ]] && opts+=(-c "model_reasoning_effort=\"$effort\"")

if [[ -n $review ]]; then
  case $review in
    uncommitted) target=(--uncommitted) ;;
    base:?*) target=(--base "${review#base:}") ;;
    commit:?*) target=(--commit "${review#commit:}") ;;
    *) die "--review takes uncommitted | base:BRANCH | commit:SHA" ;;
  esac
  codex exec review "${opts[@]}" "${target[@]}" </dev/null >"$out/events.jsonl" 2>"$out/stderr.log"
else
  cat >"$out/prompt.md"
  grep -q '[^[:space:]]' "$out/prompt.md" || die "empty prompt (pass it on stdin)"
  sub=(exec); [[ -n $resume ]] && sub=(exec resume)
  args=(); [[ -n $resume ]] && args=("$resume")
  codex "${sub[@]}" "${opts[@]}" "${args[@]}" - <"$out/prompt.md" >"$out/events.jsonl" 2>"$out/stderr.log"
fi
rc=$?

id=$(sed -n 's/.*"type":"thread.started".*"thread_id":"\([^"]*\)".*/\1/p' "$out/events.jsonl" | head -1)
echo "exit: $rc"
echo "session: ${id:-unknown}"
echo "sandbox: $sandbox net=$net playwright=$pw auto=$auto"
echo "requested: model=${model:-unset} effort=${effort:-unset}"
echo "records: $out"
if [[ -s $out/result.md ]]; then echo "--- result ---"; cat "$out/result.md"; echo
else
  echo "--- no final answer ---"
  grep -E '"type":"(error|turn.failed)"' "$out/events.jsonl" | tail -3
  tail -15 "$out/stderr.log"
  ((rc == 0)) && rc=1
fi
exit "$rc"
