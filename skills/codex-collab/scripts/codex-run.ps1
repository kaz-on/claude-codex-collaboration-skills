# Windows counterpart of codex-run.sh. Keep the options and the output format the same.
# Runs on Windows PowerShell 5.1 and later. Keep this file ASCII: 5.1 misreads UTF-8 without a BOM.
$ErrorActionPreference = 'Stop'

$usage = @'
usage: <prompt> | codex-run.ps1 [options]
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
'@

function Write-RunError([string]$Message) { [Console]::Error.WriteLine("codex-run: $Message") }

# Quote one argument for the Windows command line.
function ConvertTo-NativeArg([string]$Value) {
  '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# TOML literal strings need no double quotes, which .cmd launchers can mangle.
function ConvertTo-TomlString([string]$Value) {
  if ($Value.Contains("'")) { '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"' }
  else { "'$Value'" }
}

function Resolve-FullPath([string]$Path) {
  try { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path) }
  catch { Write-RunError "invalid path: $Path"; exit 2 }
}

$opt = @{ C = (Get-Location -PSProvider FileSystem).ProviderPath; resume = ''; review = ''; model = ''; effort = ''; out = '' }
$write = 0; $net = 0; $pw = 0; $auto = 0
for ($i = 0; $i -lt $args.Count; $i++) {
  $name = [string]$args[$i]
  switch -CaseSensitive -Regex ($name) {
    '^(-C|--(resume|review|model|effort|out))$' {
      $i++
      if ($i -ge $args.Count -or -not [string]$args[$i]) { Write-RunError "$name requires a value"; exit 2 }
      $opt[$name.TrimStart('-')] = [string]$args[$i]
      break
    }
    '^--write$' { $write = 1; break }
    '^--net$' { $net = 1; break }
    '^--playwright$' { $pw = 1; break }
    '^--auto$' { $auto = 1; break }
    '^(-h|--help)$' { $usage; exit 0 }
    default { [Console]::Error.WriteLine($usage); Write-RunError "unknown argument: $name"; exit 2 }
  }
}
$review = $opt.review
if ($net -and -not $write -and -not $auto) { Write-RunError '--net requires --write or --auto'; exit 2 }
if ($review -and ($opt.resume -or $write -or $auto)) {
  Write-RunError '--review cannot be combined with --resume, --write or --auto'; exit 2
}
$target = @()
if ($review) {
  if ($review -ceq 'uncommitted') { $target = @('--uncommitted') }
  elseif ($review -cmatch '^base:(.+)$') { $target = @('--base', $Matches[1]) }
  elseif ($review -cmatch '^commit:(.+)$') { $target = @('--commit', $Matches[1]) }
  else { Write-RunError '--review takes uncommitted | base:BRANCH | commit:SHA'; exit 2 }
}

$dir = Resolve-FullPath $opt.C
if (-not (Test-Path -LiteralPath $dir -PathType Container)) { Write-RunError "cannot enter directory: $dir"; exit 2 }
$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $codex) { Write-RunError 'codex was not found on PATH'; exit 127 }

if ($opt.out) { $out = Resolve-FullPath $opt.out }
else { $out = Join-Path ([IO.Path]::GetTempPath()) ('codex-run.' + [IO.Path]::GetRandomFileName()) }
# Start-Process treats [ ] in redirect paths as wildcards.
if ($out -match '[\[\]]') { Write-RunError "--out cannot contain [ or ]: $out"; exit 2 }
[void][IO.Directory]::CreateDirectory($out)
if (Get-ChildItem -LiteralPath $out -Force | Select-Object -First 1) {
  Write-RunError "records directory must be empty: $out"; exit 2
}
$resultFile = Join-Path $out 'result.md'
$eventsFile = Join-Path $out 'events.jsonl'
$stderrFile = Join-Path $out 'stderr.log'
$promptFile = Join-Path $out 'prompt.md'

$utf8 = New-Object Text.UTF8Encoding $false
$prompt = ''
if (-not $review) {
  $prompt = @($input) -join "`n"
  if (-not $prompt.Trim()) { Write-RunError 'empty prompt (pipe it to the script)'; exit 2 }
}
# A review takes no prompt, but still needs an empty stdin.
[IO.File]::WriteAllText($promptFile, $prompt, $utf8)

$sandbox = if ($write -or $auto) { 'workspace-write' } else { 'read-only' }
$opts = @('--json', '-o', $resultFile, '--skip-git-repo-check',
  '-c', "sandbox_mode='$sandbox'", '-c', 'sandbox_workspace_write.writable_roots=[]',
  '-c', ('sandbox_workspace_write.network_access=' + $(if ($net) { 'true' } else { 'false' })))
if ($auto) { $opts += '-c', "approval_policy='on-request'", '-c', "approvals_reviewer='auto_review'" }
else { $opts += '-c', "approval_policy='never'" }

# With no Windows sandbox configured, Codex silently turns workspace-write into read-only.
# Prefer MXC and fall back to elevated, but leave the user's own choice alone:
# prefer_mxc=true would override a configured sandbox.
$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
$configFile = Join-Path $codexHome 'config.toml'
$config = if (Test-Path -LiteralPath $configFile) { [IO.File]::ReadAllText($configFile) } else { '' }
$section = ''; $hasSandbox = $false; $hasPreferMxc = $false
foreach ($line in $config -split '\r?\n') {
  if ($line -match '^\s*\[\s*([^\[\]]+?)\s*\]') { $section = $Matches[1]; continue }
  if ($line -match '^\s*(windows\s*\.\s*sandbox\s*=|windows\s*=\s*\{.*\bsandbox\s*=)' -or
      ($section -eq 'windows' -and $line -match '^\s*sandbox\s*=')) { $hasSandbox = $true }
  if ($line -match '^[^#]*\bprefer_mxc\s*=') { $hasPreferMxc = $true }
}
if (-not $hasSandbox) {
  $opts += '-c', "windows.sandbox='elevated'"
  if (-not $hasPreferMxc) { $opts += '-c', 'features.prefer_mxc=true' }
}

# Define Playwright here instead of relying on config.toml; see codex-run.sh.
$pwOut = Join-Path $out 'playwright'
if ($pw) { [void][IO.Directory]::CreateDirectory($pwOut) }
$pwArgs = @('-y', '@playwright/mcp@latest', '--headless', '--isolated', '--output-dir', $pwOut, '--file-paths', 'absolute')
$opts += '-c', ('mcp_servers.playwright.enabled=' + $(if ($pw) { 'true' } else { 'false' })),
  '-c', "mcp_servers.playwright.command='npx'",
  '-c', ('mcp_servers.playwright.args=[' + (($pwArgs | ForEach-Object { ConvertTo-TomlString $_ }) -join ',') + ']'),
  '-c', "mcp_servers.playwright.default_tools_approval_mode='approve'",
  '-c', "mcp_servers.playwright.disabled_tools=['browser_run_code_unsafe']"
if ($opt.model) { $opts += '-m', $opt.model }
if ($opt.effort) { $opts += '-c', ('model_reasoning_effort=' + (ConvertTo-TomlString $opt.effort)) }

if ($review) { $cmd = @('exec', 'review') + $opts + $target }
elseif ($opt.resume) { $cmd = @('exec', 'resume') + $opts + @($opt.resume, '-') }
else { $cmd = @('exec') + $opts + @('-') }

# Files are redirected as raw bytes, so the console code page does not affect them.
$start = @{
  FilePath = $codex.Source; NoNewWindow = $true; PassThru = $true
  ArgumentList = ($cmd | ForEach-Object { ConvertTo-NativeArg $_ }) -join ' '
  RedirectStandardInput = $promptFile
  RedirectStandardOutput = $eventsFile
  RedirectStandardError = $stderrFile
}
# 5.1 expands wildcards in the working directory, even when it is only the current location.
if ($PSVersionTable.PSVersion.Major -le 5) { $start.WorkingDirectory = [WildcardPattern]::Escape($dir) }
Push-Location -LiteralPath $dir
try {
  $process = Start-Process @start
  $null = $process.Handle # without this, ExitCode is empty in 5.1
  $process.WaitForExit()
  $rc = $process.ExitCode
} finally { Pop-Location }

$events = [IO.File]::ReadAllLines($eventsFile, $utf8)
$id = 'unknown'
foreach ($line in $events) {
  if ($line -match '"type":"thread\.started".*"thread_id":"([^"]*)"') { $id = $Matches[1]; break }
}
$result = if (Test-Path -LiteralPath $resultFile) { [IO.File]::ReadAllText($resultFile, $utf8) } else { '' }
if (-not $result -and $rc -eq 0) { $rc = 1; $codexRc = 0 } else { $codexRc = $rc }

$encoding = [Console]::OutputEncoding
try {
  [Console]::OutputEncoding = $utf8
  "exit: $codexRc"
  "session: $id"
  "sandbox: $sandbox net=$net playwright=$pw auto=$auto"
  "requested: model=$(if ($opt.model) { $opt.model } else { 'unset' }) effort=$(if ($opt.effort) { $opt.effort } else { 'unset' })"
  "records: $out"
  if ($result) { '--- result ---'; $result }
  else {
    '--- no final answer ---'
    $events | Where-Object { $_ -match '"type":"(error|turn\.failed)"' } | Select-Object -Last 3
    [IO.File]::ReadAllLines($stderrFile, $utf8) | Select-Object -Last 15
  }
} finally { [Console]::OutputEncoding = $encoding }
exit $rc
