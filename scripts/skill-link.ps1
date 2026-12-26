# Windows counterpart of skill-link.sh. Uses a junction, which needs no administrator rights.
function Invoke-SkillLink([string]$AppDir, [string]$SkillName, [string]$ScriptName, [object[]]$Arguments) {
  $ErrorActionPreference = 'Stop'
  $usage = "Usage: $ScriptName {install|uninstall}"
  $action = if ($Arguments.Count -eq 1) { [string]$Arguments[0] } else { '' }
  if ($action -in '-h', '--help') { Write-Host $usage; return 0 }
  if ($action -notin 'install', 'uninstall') { [Console]::Error.WriteLine("Error: $usage"); return 2 }

  try {
    if (-not $env:USERPROFILE) { throw 'USERPROFILE is not set.' }
    $source = Join-Path (Split-Path -Parent $PSScriptRoot) "skills\$SkillName"
    $skillsDir = Join-Path $env:USERPROFILE "$AppDir\skills"
    $link = Join-Path $skillsDir $SkillName

    # Look the entry up in its parent, so that a broken link is found too.
    $item = $null
    if (Test-Path -LiteralPath $skillsDir) {
      $item = Get-ChildItem -LiteralPath $skillsDir -Force | Where-Object { $_.Name -eq $SkillName }
    }
    $linked = $item -and $item.LinkType -in 'Junction', 'SymbolicLink' -and
      ([string]@($item.Target)[0]).TrimEnd('\') -eq $source.TrimEnd('\')
    if ($item -and -not $linked) { throw "A different file, directory, or link already exists at $link." }

    if ($action -eq 'install') {
      if (-not (Test-Path -LiteralPath (Join-Path $source 'SKILL.md'))) { throw "Could not find $source\SKILL.md." }
      if ($linked) { Write-Host "Already installed: $link -> $source"; return 0 }
      [void][IO.Directory]::CreateDirectory($skillsDir)
      [void](New-Item -ItemType Junction -Path $link -Target $source)
      Write-Host "Installed: $link -> $source"
    } else {
      if (-not $linked) { Write-Host "Already uninstalled: $link"; return 0 }
      # Non-recursive delete removes the link only, never the files it points to.
      [IO.Directory]::Delete($link, $false)
      Write-Host "Uninstalled: $link"
    }
    return 0
  } catch {
    [Console]::Error.WriteLine("Error: $($_.Exception.Message)")
    return 1
  }
}
