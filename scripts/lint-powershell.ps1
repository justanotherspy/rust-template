<#
.SYNOPSIS
Run PSScriptAnalyzer over scripts/*.ps1 with PSScriptAnalyzerSettings.psd1.

.DESCRIPTION
`just lint-powershell` runs this, under Windows PowerShell 5.1 on Windows
and PowerShell 7 (pwsh) elsewhere. Exits 1 when there are findings, 0 when
there are none. Without the PSScriptAnalyzer module it skips (exit 0), or
fails when $env:CI is set, so CI never passes by skipping.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$settings = Join-Path $root 'PSScriptAnalyzerSettings.psd1'
$install = 'On Windows, scripts\setup.ps1 -All installs the pinned, checked package; elsewhere, Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser.'

if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
    if ($env:CI) {
        Write-Error "lint-powershell: the PSScriptAnalyzer module is not installed. $install" -ErrorAction Continue
        exit 1
    }
    Write-Host "lint-powershell: skipped, PSScriptAnalyzer is not installed. $install"
    exit 0
}
Import-Module PSScriptAnalyzer

$files = @(Get-ChildItem -LiteralPath (Join-Path $root 'scripts') -Filter '*.ps1' -File | Sort-Object Name)
$findings = @()
foreach ($file in $files) {
    $findings += @(Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings -Severity Error, Warning)
}
# The settings file is PowerShell too.
$findings += @(Invoke-ScriptAnalyzer -Path $settings -Severity Error, Warning)

if ($findings.Count -gt 0) {
    foreach ($finding in $findings) {
        $where = $finding.ScriptPath
        if ($where.StartsWith($root)) { $where = $where.Substring($root.Length + 1) }
        Write-Host ('{0}:{1}:{2}: {3} {4}: {5}' -f $where, $finding.Line, $finding.Column, $finding.Severity, $finding.RuleName, $finding.Message)
    }
    Write-Host "lint-powershell: $($findings.Count) finding(s)"
    exit 1
}
Write-Host "lint-powershell: $($files.Count) script(s) clean"
exit 0
