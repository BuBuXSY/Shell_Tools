# Portable fixture: shadow device queries and powercfg; never invoke real Windows power commands.
$ErrorActionPreference = 'Stop'
$global:ShellBentoPowerFixture = @{
    previous = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
    active = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    writes = 0
}
function Get-CimInstance {
    param([string]$ClassName, [string]$Filter)
    switch ($ClassName) {
        Win32_ComputerSystem { [pscustomobject]@{ NumberOfLogicalProcessors=4; TotalPhysicalMemory=8GB; PCSystemType=2 } }
        Win32_Battery { [pscustomobject]@{ BatteryStatus=1 } }
        Win32_LogicalDisk { [pscustomobject]@{ Size=256GB; FreeSpace=30GB } }
        Win32_OperatingSystem { [pscustomobject]@{ TotalVisibleMemorySize=8388608; FreePhysicalMemory=900000 } }
        Win32_StartupCommand { [pscustomobject]@{ Name='fixture' } }
        default { throw "Unexpected CIM class: $ClassName" }
    }
}
function powercfg.exe {
    param([string]$Action, [string]$Id)
    $global:LASTEXITCODE = 0
    switch ($Action) {
        '/getactivescheme' { "Current scheme: $($global:ShellBentoPowerFixture.active)" }
        '/list' { $global:ShellBentoPowerFixture.previous; $global:ShellBentoPowerFixture.balanced }
        '/setactive' {
            if ($Id -notin @($global:ShellBentoPowerFixture.previous, $global:ShellBentoPowerFixture.balanced)) { throw "Unexpected fixture power plan: $Id" }
            $global:ShellBentoPowerFixture.active = $Id
            $global:ShellBentoPowerFixture.writes++
        }
        default { throw "Unexpected fixture powercfg argument: $Action" }
    }
}

$env:OS = 'Windows_NT'
$env:SystemDrive = 'C:'
$env:LOCALAPPDATA = Join-Path ([IO.Path]::GetTempPath()) ("bento-opt-test-" + [guid]::NewGuid().ToString('N'))
$entry = Join-Path (Split-Path -Parent $PSScriptRoot) 'optimize_windows.ps1'
$snapshot = & $entry -Snapshot | ConvertFrom-Json
if ($snapshot.platform -ne 'windows' -or $snapshot.startup_entries -ne 1 -or
    $snapshot.memory_kb.available -ne 900000 -or $snapshot.system_disk_kb.available -ne (30GB / 1KB)) {
    throw 'Read-only Windows snapshot schema or units were incorrect.'
}
if ($global:ShellBentoPowerFixture.writes -ne 0 -or (Test-Path -LiteralPath $env:LOCALAPPDATA)) { throw 'Snapshot wrote changes.' }
& $entry -Balanced
if ($global:ShellBentoPowerFixture.writes -ne 0 -or (Test-Path -LiteralPath $env:LOCALAPPDATA)) { throw 'Preview wrote changes.' }
& $entry -Balanced -Apply -WhatIf
if ($global:ShellBentoPowerFixture.writes -ne 0) { throw 'WhatIf changed the active plan.' }
& $entry -Balanced -Apply -Confirm:$false
if ($global:ShellBentoPowerFixture.active -ne $global:ShellBentoPowerFixture.balanced -or $global:ShellBentoPowerFixture.writes -ne 1) { throw 'Balanced plan was not applied.' }
$backup = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'ShellBento/Optimize') -Filter 'power-*.json' | Select-Object -First 1
if (!$backup) { throw 'Previous plan was not saved.' }
& $entry -Restore $backup.FullName -Apply -Confirm:$false
if ($global:ShellBentoPowerFixture.active -ne $global:ShellBentoPowerFixture.previous -or $global:ShellBentoPowerFixture.writes -ne 2) { throw 'Prior plan was not restored.' }
try {
    & $entry -Restore $backup.FullName -Apply -Confirm:$false
    throw 'Expected restore guard.'
} catch {
    if ($_ -notmatch 'power plan changed since this backup') { throw }
}
if ($global:ShellBentoPowerFixture.writes -ne 2) { throw 'Restore overwrote newer state.' }
Write-Host 'Windows optimizer fixture: preview, WhatIf, apply, and guarded rollback passed.'
