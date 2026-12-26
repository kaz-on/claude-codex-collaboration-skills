# Native Windows runner for Windows PowerShell 5.1 and later.
# Keep this file ASCII for Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding $false

$usage = @'
usage: <prompt> | claude-run.ps1 [options]
  -C DIR        working directory (default: current)
  --write       enable file edits; commands that need approval, such as
                tests, are denied (default: read-only)
  --auto        use Claude auto permission mode, which can also run commands
                such as tests (implies --write)
  --playwright  enable headless, isolated Playwright MCP (requires npx)
  --resume UUID continue a saved Claude session
  --model MODEL Claude model name or alias
  --effort E    Claude effort level
  --out DIR     empty records directory (default: new temporary directory)

Native Windows shell commands run without Claude's OS sandbox.
Use claude-run.py on Linux or WSL2 for a --net domain allowlist.
'@

# Start-Process takes a Windows command line, not a native argument array.
function ConvertTo-NativeArg([string]$Value) {
  '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Resolve-FullPath([string]$Path) {
  $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Write-JsonFile([string]$Path, $Value) {
  [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 8) + "`n", $utf8)
}

$previousEncoding = [Console]::OutputEncoding
try {
  [Console]::OutputEncoding = $utf8
  $options = @{ C = (Get-Location -PSProvider FileSystem).ProviderPath }
  $playwright = $false
  $write = $false
  $auto = $false
  for ($i = 0; $i -lt $args.Count; $i++) {
    $name = [string]$args[$i]
    switch -CaseSensitive -Regex ($name) {
      '^(-C|--(resume|model|effort|out))$' {
        $i++
        if ($i -ge $args.Count -or -not [string]$args[$i] -or [string]$args[$i] -match '^--') {
          throw "$name requires a value"
        }
        $options[$name.TrimStart('-')] = [string]$args[$i]
        break
      }
      '^--playwright$' { $playwright = $true; break }
      '^--write$' { $write = $true; break }
      '^--auto$' { $auto = $true; break }
      '^--net(=|$)' {
        throw '--net is only supported by claude-run.py on Linux or WSL2.'
      }
      '^(-h|--help)$' { $usage; exit 0 }
      default { throw "unknown argument: $name (see --help)" }
    }
  }
  if ($options.resume -and $options.resume -notmatch '\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z') {
    throw '--resume requires the full session UUID'
  }
  $dir = Resolve-FullPath $options.C
  if (-not [IO.Directory]::Exists($dir)) { throw "cannot enter directory: $dir" }
  $prompt = @($input) -join "`n"
  if (-not $prompt.Trim()) { throw 'empty prompt (pass it on stdin)' }
  $claude = Get-Command claude.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $claude) { throw 'claude.exe not found on PATH' }
  if ($playwright -and -not (Get-Command npx.cmd -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'npx.cmd not found on PATH (required for --playwright)'
  }

  $out = if ($options.out) { Resolve-FullPath $options.out }
  else { Join-Path ([IO.Path]::GetTempPath()) ('claude-run.' + [IO.Path]::GetRandomFileName()) }
  # Start-Process treats brackets in redirect paths as wildcards.
  if ($out -match '[\[\]]') { throw "records path cannot contain [ or ]: $out" }
  [void][IO.Directory]::CreateDirectory($out)
  if (Get-ChildItem -LiteralPath $out -Force | Select-Object -First 1) {
    throw 'records directory must be empty'
  }
  $promptFile = Join-Path $out 'prompt.md'
  # Claim the directory before writing any other records, even with concurrent --out invocations.
  $promptStream = [IO.File]::Open($promptFile, [IO.FileMode]::CreateNew)
  try {
    $bytes = $utf8.GetBytes($prompt)
    $promptStream.Write($bytes, 0, $bytes.Length)
  } finally { $promptStream.Dispose() }
  "records: $out"

  $eventsFile = Join-Path $out 'events.jsonl'
  $stderrFile = Join-Path $out 'stderr.log'
  $settingsFile = Join-Path $out 'settings.json'
  $denied = if ($playwright) { 'mcp__playwright__browser_run_code_unsafe' } else { 'mcp__*' }
  Write-JsonFile $settingsFile @{ permissions = @{ deny = @($denied) } }
  $write = $write -or $auto
  $mode = if ($auto) { 'auto' } elseif ($write) { 'acceptEdits' } else { 'dontAsk' }
  $tools = 'Read,Glob,Grep'
  if ($write) { $tools += ',Edit,Write,Bash,PowerShell' }
  $command = @('--print', '--output-format', 'stream-json', '--verbose', '--restricted',
    '--strict-mcp-config', '--permission-mode', $mode, '--permission-prompts', 'none',
    '--settings', $settingsFile)

  if ($playwright) {
    $browserOut = Join-Path $out 'playwright'
    [void][IO.Directory]::CreateDirectory($browserOut)
    $mcpFile = Join-Path $out 'mcp.json'
    # npx.cmd needs cmd.exe. Keep filesystem paths out of the shell command.
    Write-JsonFile $mcpFile @{ mcpServers = @{ playwright = @{
      command = "$([Environment]::SystemDirectory)\cmd.exe"
      args = @('/d', '/c', 'npx', '--yes', '@playwright/mcp@latest', '--headless',
        '--isolated', '--file-paths', 'absolute')
      env = @{ PLAYWRIGHT_MCP_OUTPUT_DIR = $browserOut }
    } } }
    $tools += ',ToolSearch'
    $command += @('--mcp-config', $mcpFile, '--add-dir', $browserOut,
      '--allowedTools', 'mcp__playwright__*')
  }
  $command += @('--tools', $tools)
  foreach ($flag in 'resume', 'model', 'effort') {
    if ($options[$flag]) { $command += @("--$flag", $options[$flag]) }
  }
  "permission mode: $mode; write=$([int]$write); playwright=$([int]$playwright)"

  # Redirect raw bytes to keep Unicode independent of the shell code page.
  $start = @{
    FilePath = $claude.Source; NoNewWindow = $true; PassThru = $true
    ArgumentList = ($command | ForEach-Object { ConvertTo-NativeArg $_ }) -join ' '
    RedirectStandardInput = $promptFile
    RedirectStandardOutput = $eventsFile
    RedirectStandardError = $stderrFile
    WorkingDirectory = $dir
  }
  if ($PSVersionTable.PSVersion.Major -le 5) {
    $start.WorkingDirectory = [WildcardPattern]::Escape($dir)
  }
  $process = Start-Process @start
  try {
    $null = $process.Handle # Retain the exit code in Windows PowerShell 5.1.
    $process.WaitForExit()
    $exitCode = $process.ExitCode
  } finally { $process.Dispose() }

  $init = $result = $null
  foreach ($line in [IO.File]::ReadLines($eventsFile, $utf8)) {
    if (-not $line.Trim()) { continue }
    try { $event = ConvertFrom-Json -InputObject $line -ErrorAction Stop }
    catch { continue }
    if ($event.type -ceq 'system' -and $event.subtype -ceq 'init') { $init = $event }
    if ($event.type -ceq 'result') { $result = $event }
  }
  $answer = $result.result
  if ($answer -is [string]) { [IO.File]::WriteAllText((Join-Path $out 'result.md'), $answer + "`n", $utf8) }
  if ($result) { Write-JsonFile (Join-Path $out 'result.json') $result }
  $success = $result.subtype -ceq 'success' -and -not $result.is_error
  if ($playwright -and -not ($init.mcp_servers | Where-Object { $_.name -ceq 'playwright' -and $_.status -ceq 'connected' })) {
    [Console]::Error.WriteLine('Playwright MCP was not connected; see events.jsonl and stderr.log.')
    $success = $false
  }
  if ($exitCode -eq 0 -and -not $success) { $exitCode = 1 }

  $session = if ($result.session_id) { $result.session_id } elseif ($init.session_id) { $init.session_id } else { 'unknown' }
  "exit: $exitCode"
  "session: $session"
  if ($init) {
    $model = if ($init.model) { $init.model } else { 'unknown' }
    $sandbox = if ($null -eq $init.sandbox_enabled) { 'unknown' } else { $init.sandbox_enabled }
    "model: $model"
    "Claude Bash sandbox enabled: $sandbox"
  }
  if ($result) { "permission denials: $(@($result.permission_denials | Where-Object { $null -ne $_ }).Count)" }
  if ($answer -is [string]) { '--- result ---'; $answer }
  else { '--- no final answer ---' }
  if ($exitCode) { "See $stderrFile and $eventsFile for diagnostics." }
  exit $exitCode
} catch {
  [Console]::Error.WriteLine("claude-run: $($_.Exception.Message)")
  exit 2
} finally {
  [Console]::OutputEncoding = $previousEncoding
}
