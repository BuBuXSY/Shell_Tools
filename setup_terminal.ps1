# ShellBento optional Windows terminal setup. No execution policy changes.
# Keep the existing profile marker and theme file name for upgrade compatibility.
[CmdletBinding()]
param(
    [switch]$Fastfetch,
    [switch]$OhMyPosh,
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
function Ask([string]$Question) {
    (Read-Host "$Question [y/N]") -in @('y','Y')
}
function Install-Package([string]$Id, [string]$Executable) {
    if (Get-Command $Executable -CommandType Application -ErrorAction SilentlyContinue) {
        Write-Host "Already on PATH: $Executable"
        return
    }
    & winget.exe install --id $Id --exact --source winget --no-upgrade
    if ($LASTEXITCODE -ne 0) { throw "winget returned $LASTEXITCODE for $Id" }
}
function Assert-NotLink([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Not writing through a link: $Path"
    }
}
function Initialize-PoshProfile {
    $profilePath = $PROFILE.CurrentUserCurrentHost
    $dir = Split-Path -Parent $profilePath
    Assert-NotLink $dir
    Assert-NotLink $profilePath
    $marker = '# Shell_Tools Oh My Posh'
    $existing = ''
    $encoding = New-Object System.Text.UTF8Encoding($false)
    if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
        $reader = [IO.StreamReader]::new($profilePath, $encoding, $true)
        try { $existing = $reader.ReadToEnd(); $encoding = $reader.CurrentEncoding }
        finally { $reader.Dispose() }
        if ($existing.Contains($marker)) { Write-Host 'Profile is already configured.'; return }
        if ($existing -match '(?i)oh-my-posh|starship|function\s+prompt\b') {
            Write-Warning 'Existing prompt configuration was detected. Your profile was left unchanged.'
            return
        }
    } elseif (Test-Path -LiteralPath $profilePath) {
        throw "PowerShell profile path is not a file: $profilePath"
    }
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $themePath = Join-Path $dir 'shell-tools.omp.json'
    Assert-NotLink $themePath
    if (Test-Path -LiteralPath $themePath) {
        if (!(Test-Path -LiteralPath $themePath -PathType Leaf)) { throw "Theme path is not a file: $themePath" }
        Write-Host "Keeping existing theme: $themePath"
    } else {
        $theme = @'
{
  "$schema": "https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes/schema.json",
  "version": 3,
  "blocks": [{
    "type": "prompt",
    "alignment": "left",
    "segments": [
      { "type": "path", "style": "plain", "foreground": "#7DD3FC", "template": "{{ .Path }} " },
      { "type": "git", "style": "plain", "foreground": "#86EFAC", "template": "[{{ .HEAD }}] " },
      { "type": "text", "style": "plain", "foreground": "#FBBF24", "template": "> " }
    ]
  }]
}
'@
        [IO.File]::WriteAllText($themePath, $theme, [Text.UTF8Encoding]::new($false))
    }
    if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
        $backup = "$profilePath.shell-tools.$([Guid]::NewGuid().ToString('N')).bak"
        Copy-Item -LiteralPath $profilePath -Destination $backup
        Write-Host "Saved profile backup: $backup"
    }
    $snippet = @'

# Shell_Tools Oh My Posh
if (Get-Command oh-my-posh -CommandType Application -ErrorAction SilentlyContinue) {
    oh-my-posh init pwsh --config (Join-Path $PSScriptRoot 'shell-tools.omp.json') | Invoke-Expression
}

'@
    [IO.File]::AppendAllText($profilePath, [Environment]::NewLine + $snippet, $encoding)
    Write-Host 'The prompt loads when you open a new PowerShell window.'
}

$interactive = $PSBoundParameters.Count -eq 0
if ($interactive) {
    $Fastfetch = Ask 'Install Fastfetch?'
    $OhMyPosh = Ask 'Install Oh My Posh and enable a lightweight PowerShell theme?'
}
if (!$Fastfetch -and !$OhMyPosh) {
    if ($Apply) { throw '-Apply requires -Fastfetch or -OhMyPosh.' }
    Write-Host 'Nothing selected. No changes.'
    return
}
Write-Host ('{0} ShellBento | Windows terminal setup' -f [char]::ConvertFromUtf32(0x1F371))
if ($Fastfetch) { Write-Host ('  {0} Fastfetch via winget (no automatic startup output).' -f [char]::ConvertFromUtf32(0x1F4CA)) }
if ($OhMyPosh) {
    Write-Host ('  {0} Oh My Posh via winget; add a simple theme and back up the current PowerShell profile if needed.' -f [char]::ConvertFromUtf32(0x1F680))
    Write-Host '  Existing prompt customization will be left unchanged. No font or execution policy changes.'
}
if ($interactive) { $Apply = Ask 'Apply the selected changes?' }
if (!$Apply) { Write-Host 'Preview only. No changes.'; return }
if ($env:OS -ne 'Windows_NT') { throw 'Windows setup requires Windows PowerShell or PowerShell on Windows.' }
if (!(Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'winget.exe not found. Install or update Microsoft App Installer and try again.'
}
if ($Fastfetch) { Install-Package 'Fastfetch-cli.Fastfetch' 'fastfetch' }
if ($OhMyPosh) {
    Install-Package 'JanDeDobbeleer.OhMyPosh' 'oh-my-posh'
    Initialize-PoshProfile
}
