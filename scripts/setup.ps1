<#
.SYNOPSIS
Install or update the Rust toolchain and the tools the justfile recipes use,
on native Windows (x64 and arm64). macOS, Linux and WSL use scripts/setup.sh.

.DESCRIPTION
scripts\setup.ps1 installs what is missing and leaves alone what is already
at its pinned version, so a second run takes seconds:

  Git for Windows      (winget Git.Git) when git is missing; it brings the
                       Git Bash that Claude Code and the git hooks use
  VS Build Tools       (winget) when no MSVC C++ toolset is found: rustc
                       links with it. Needs an elevated shell
  rustup               the pinned, sha256-checked rustup-init
  toolchain            the nightly from rust-toolchain.toml, updated, with
                       its components
  just, cargo-nextest  pinned, sha256-checked release binaries
  git config           core.longpaths true (global)

With -All it adds what `just ci` and `just coverage` use: cargo-deny,
cargo-shear, cargo-llvm-cov (and the llvm-tools component), bacon and
zizmor built from crates.io source, actionlint (a pinned binary) and
PSScriptAnalyzer for Windows PowerShell (the pinned, sha256-checked
PowerShell Gallery package).

Run it from a checkout:
  powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
docs/dev-station.md has the details.

.PARAMETER All
Also install the CI tools listed above.

.PARAMETER Doctor
Report which tools are installed and which recipes need the missing ones
(the Windows side of `just doctor`). Installs nothing. Exits 1 when a tool
that `just check` or `just ci` needs is missing.

.PARAMETER Help
Print this help.

.PARAMETER Rest
The unix spellings --all and --help (as in `just setup --all`), taken as -All
and -Help. Any other argument is refused.
#>
[CmdletBinding()]
param(
    [switch]$All,
    [switch]$Doctor,
    [switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# `just setup --all` passes the unix spelling on: take it, and refuse any
# other argument rather than ignore it.
foreach ($arg in $Rest) {
    switch ($arg) {
        '--all' { $All = [switch]$true }
        '--help' { $Help = [switch]$true }
        default {
            Write-Host "setup: unknown argument $arg (see -Help)"
            exit 2
        }
    }
}

# Windows PowerShell's progress bar makes Invoke-WebRequest and
# Expand-Archive many times slower.
$ProgressPreference = 'SilentlyContinue'
# Invoke-Native checks exit codes itself; PowerShell 7.4 would otherwise
# throw on winget's non-zero success codes.
Set-Variable -Name PSNativeCommandUseErrorActionPreference -Value $false -Scope Script

# --- pins ---------------------------------------------------------------------
# Hash-pinned downloads: bump a version and its hashes together, by hand
# (Renovate leaves these alone). The same versions as scripts/setup.sh.
$RustupVersion = '1.29.3'
$JustVersion = '1.59.0'
$NextestVersion = '0.9.152'
$ActionlintVersion = '1.7.12'
# The PowerShell Gallery package, for -All (ci.yml's PSScriptAnalyzer step
# pins the same version and hash: bump them together).
$PSScriptAnalyzerVersion = '1.25.0'
$Sha256 = @{
    'rustup:x64'          = '38027d51d69a5d05493627a0634dbea52d6cd793c8f072d2373d3f4163eec7db'
    'rustup:arm64'        = '407e0d72f81d26a01f9d032b8317908cbb2917ba22765474b682b41390792ad9'
    'just:x64'            = '9c5463e2d0974e31bee71346aa5cbf19167de1585a4abc1bae7b3b04604ea9c0'
    'just:arm64'          = 'a72808bc8f8028c25aaae87cf26405d2bd85d2769a779380b344c69607216971'
    'cargo-nextest:x64'   = 'cc6bf4b6a7ac18e462cd6c9bae67e26921b888249c2988c6acabf3df387ed9d6'
    'cargo-nextest:arm64' = '89a3a53f81da769d9e67bee6c537bee2be668d2dec4084f3cb0dcfb615b063e8'
    'actionlint:x64'      = '6e7241b51e6817ea6a047693d8e6fed13b31819c9a0dd6c5a726e1592d22f6e9'
    'actionlint:arm64'    = 'cadcf7ea4efe3a68728893813643cebe1185e5b1d4be5b96245f65c9a4d5ea41'
    # One package for every architecture: the sha256 of the .nupkg as
    # downloaded when the pin was set.
    'psscriptanalyzer'    = '14e634c828eb98efb9f40b2918ba90f139ed5eccdf663a2a747736d996995d60'
}

# -All builds these from crates.io source with `cargo install --locked`,
# which checks every crate against the registry's checksum. Renovate bumps
# them.
# renovate: datasource=crate depName=cargo-deny
$CargoDenyVersion = '0.22.3'
# renovate: datasource=crate depName=cargo-shear
$CargoShearVersion = '1.14.1'
# renovate: datasource=crate depName=cargo-llvm-cov
$CargoLlvmCovVersion = '0.9.4'
# renovate: datasource=crate depName=bacon
$BaconVersion = '3.27.0'
# renovate: datasource=crate depName=zizmor
$ZizmorVersion = '1.33.1'

# winget exit codes that mean done: installed, already installed
# (0x8A150061), no applicable update (0x8A15002B), installed with a restart
# to finish (0x8A150109), and the VS installer's own 3010 / 1641 (restart).
# 0x8A15010A (restart needed before installing) is a failure.
$WingetOk = @(0, -1978335135, -1978335189, -1978334967, 3010, 1641)
$WingetRestart = @(-1978334967, 3010, 1641)

# --- helpers ------------------------------------------------------------------
function Write-Step([string]$Text) { Write-Host "== $Text" }
function Write-Note([string]$Label, [string]$Text) { Write-Host ('  {0,-9} {1}' -f $Label, $Text) }

# Runs a native command, sends its output to the console (or nowhere with
# -Quiet), and throws unless the exit code is a success code; returns the
# code. $ErrorActionPreference is relaxed for the call because Windows
# PowerShell turns a native command's stderr into terminating errors once
# its own streams are redirected, as they are in CI.
function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [int[]]$SuccessCode = @(0),
        [switch]$Quiet
    )
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($Quiet) {
            $output = @(& $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" })
        } else {
            $output = @()
            & $FilePath @ArgumentList | Out-Host
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    if ($SuccessCode -notcontains $code) {
        # A quiet command's output is shown only when it failed.
        $output | Out-Host
        throw "$FilePath $($ArgumentList -join ' ') failed with exit code $code"
    }
    return $code
}

# The output lines of a command (stdout and stderr), or none when it cannot
# run. For probes, never for installs: RUSTUP_AUTO_INSTALL=0 keeps
# `rustup --version` and the cargo and rustc proxies from silently installing
# the toolchain rust-toolchain.toml names.
function Get-CommandOutput {
    param([string]$Command, [string[]]$ArgumentList = @())
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return @() }
    $previous = $ErrorActionPreference
    $previousAutoInstall = $env:RUSTUP_AUTO_INSTALL
    $ErrorActionPreference = 'Continue'
    $env:RUSTUP_AUTO_INSTALL = '0'
    try {
        return @(& $Command @ArgumentList 2>&1 | ForEach-Object { "$_" })
    } catch {
        return @()
    } finally {
        $ErrorActionPreference = $previous
        $env:RUSTUP_AUTO_INSTALL = $previousAutoInstall
    }
}

# The first X.Y.Z a command prints, or $null.
function Get-ToolVersion {
    param([string]$Command, [string[]]$ArgumentList = @())
    foreach ($line in (Get-CommandOutput -Command $Command -ArgumentList $ArgumentList)) {
        if ($line -match '(\d+\.\d+\.\d+)') { return $Matches[1] }
    }
    return $null
}

# The first output line that holds a version number, as `just doctor` shows.
function Get-VersionLine {
    param([string]$Command, [string[]]$ArgumentList = @())
    foreach ($line in (Get-CommandOutput -Command $Command -ArgumentList $ArgumentList)) {
        if ($line -match '\d+\.\d+') { return $line.Trim() }
    }
    return ''
}

function Test-Command([string]$Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-PathListed([string]$List, [string]$Entry) {
    if (-not $List) { return $false }
    $want = $Entry.TrimEnd('\')
    foreach ($item in $List.Split(';')) {
        if ($item -and ([Environment]::ExpandEnvironmentVariables($item).TrimEnd('\') -eq $want)) { return $true }
    }
    return $false
}

# Rebuilds $env:Path from the Machine and User values, so this session sees
# what an installer just added, and keeps the session's own extra entries.
function Sync-SessionPath {
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $entries = New-Object System.Collections.Generic.List[string]
    $sources = @(
        [Environment]::GetEnvironmentVariable('Path', 'Machine'),
        [Environment]::GetEnvironmentVariable('Path', 'User'),
        $env:Path,
        $script:CargoBin
    )
    foreach ($source in $sources) {
        if (-not $source) { continue }
        foreach ($entry in $source.Split(';')) {
            if ($entry -and $seen.Add($entry)) { $entries.Add($entry) }
        }
    }
    $env:Path = $entries -join ';'
}

# Downloads $Url into a fresh directory and returns the file's path; throws
# unless its sha256 is the pinned one.
function Get-VerifiedFile {
    param([string]$Key, [string]$Url)
    $want = $Sha256[$Key]
    if (-not $want) { throw "no pinned sha256 for $Key" }
    $dir = Join-Path $script:TempRoot ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    $file = Join-Path $dir ([IO.Path]::GetFileName(([uri]$Url).AbsolutePath))
    for ($attempt = 1; ; $attempt++) {
        try {
            # -UseBasicParsing: without it Windows PowerShell 5.1 can stop
            # to ask before parsing the page; PowerShell 7 ignores it.
            Invoke-WebRequest -Uri $Url -OutFile $file -UseBasicParsing -TimeoutSec 600
            break
        } catch {
            if ($attempt -ge 3) { throw "download failed: $Url ($($_.Exception.Message))" }
            Start-Sleep -Seconds (2 * $attempt)
        }
    }
    # Get-FileHash prints upper case; -ne ignores case.
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash
    if ($got -ne $want) { throw "$Url has sha256 $got, expected $want; refusing to use it" }
    return $file
}

# Downloads a pinned zip, checks it, and copies $Member out of it into the
# cargo bin directory.
function Install-Prebuilt {
    param([string]$Tool, [string]$Url, [string]$Member)
    $zip = Get-VerifiedFile -Key "${Tool}:$script:Arch" -Url $Url
    $unpacked = Join-Path (Split-Path -Parent $zip) 'unpacked'
    Expand-Archive -LiteralPath $zip -DestinationPath $unpacked -Force
    New-Item -ItemType Directory -Path $script:CargoBin -Force | Out-Null
    # Windows renames a running .exe but will not overwrite one, and
    # `just setup` runs from the just.exe it replaces: move the old copy
    # aside (the next run deletes it), then copy the new one in.
    $target = Join-Path $script:CargoBin (Split-Path -Leaf $Member)
    if (Test-Path -LiteralPath $target) {
        Move-Item -LiteralPath $target -Destination ("$target.old-" + [guid]::NewGuid().ToString('N')) -Force
    }
    Copy-Item -LiteralPath (Join-Path $unpacked $Member) -Destination $target
    $script:Installed.Add($Tool)
    $script:InstalledBins.Add($Tool)
}

# The tool's copy in the cargo bin directory when there is one, else the
# bare name for PATH to find: setup.sh puts that directory first on PATH,
# so both scripts probe the copy they install.
function Resolve-Tool([string]$Name) {
    $own = Join-Path $script:CargoBin "$Name.exe"
    if (Test-Path -LiteralPath $own) { return $own }
    return $Name
}

# True (and says so) when a tool is missing or at another version.
function Test-Outdated {
    param([string]$Tool, [string]$Version, [string]$Command, [string[]]$ArgumentList)
    $got = Get-ToolVersion -Command (Resolve-Tool $Command) -ArgumentList $ArgumentList
    if ($got -eq $Version) {
        Write-Note 'ok' "$Tool $Version"
        return $false
    }
    $suffix = ''
    if ($got) { $suffix = " (replacing $got)" }
    Write-Note 'install' "$Tool $Version$suffix"
    return $true
}

function Invoke-Winget {
    param([string[]]$ArgumentList)
    if (-not (Test-Command 'winget')) {
        throw 'winget is missing (it comes with App Installer from the Microsoft Store): install the package by hand, then re-run'
    }
    $common = @('--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    return Invoke-Native -FilePath 'winget' -ArgumentList (@('install') + $ArgumentList + $common) -SuccessCode $WingetOk
}

# The installation path of a Visual Studio (Build Tools included) with the
# MSVC C++ toolset for this machine's architecture, or $null.
function Find-Msvc {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return $null }
    $component = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
    if ($script:Arch -eq 'arm64') { $component = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64' }
    $found = @(Get-CommandOutput -Command $vswhere -ArgumentList @('-latest', '-products', '*', '-requires', $component, '-property', 'installationPath'))
    if ($found.Count -gt 0 -and $found[0]) { return $found[0].Trim() }
    return $null
}

# Git Bash, which Claude Code's Bash tool needs on Windows. Not the bash.exe
# in System32: that one starts WSL.
function Find-GitBash {
    if ($env:CLAUDE_CODE_GIT_BASH_PATH -and (Test-Path -LiteralPath $env:CLAUDE_CODE_GIT_BASH_PATH)) {
        return $env:CLAUDE_CODE_GIT_BASH_PATH
    }
    $candidates = New-Object System.Collections.Generic.List[string]
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        # git.exe lives in <Git>\cmd or <Git>\bin.
        $candidates.Add((Join-Path (Split-Path -Parent (Split-Path -Parent $git.Source)) 'bin\bash.exe'))
    }
    if ($env:ProgramFiles) { $candidates.Add((Join-Path $env:ProgramFiles 'Git\bin\bash.exe')) }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

# Windows PowerShell 5.1 is the shell the justfile runs recipes in on
# Windows, so PSScriptAnalyzer is probed and installed there even when this
# script runs under PowerShell 7.
function ConvertTo-EncodedCommand([string]$Script) {
    return [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Script))
}

function Get-PSScriptAnalyzerVersion {
    $probe = ConvertTo-EncodedCommand 'Get-Module -ListAvailable -Name PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1 | ForEach-Object { $_.Version.ToString() }'
    return Get-ToolVersion -Command 'powershell.exe' -ArgumentList @('-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', $probe)
}

# The pinned Gallery package, checked like every other download, unpacked
# where Install-Module -Scope CurrentUser would put it for Windows
# PowerShell. A .nupkg is a zip of the module plus NuGet's own files, which
# are removed; no NuGet provider or Install-Module is involved.
function Install-PSScriptAnalyzer {
    $package = Get-VerifiedFile -Key 'psscriptanalyzer' -Url "https://cdn.powershellgallery.com/packages/psscriptanalyzer.$PSScriptAnalyzerVersion.nupkg"
    # Expand-Archive in 5.1 opens only a file named .zip.
    $zip = [IO.Path]::ChangeExtension($package, '.zip')
    Copy-Item -LiteralPath $package -Destination $zip
    $documents = [Environment]::GetFolderPath('MyDocuments')
    if (-not $documents) { throw 'this account has no Documents folder, where Windows PowerShell looks for user modules' }
    $target = Join-Path $documents "WindowsPowerShell\Modules\PSScriptAnalyzer\$PSScriptAnalyzerVersion"
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $target
    foreach ($name in @('_rels', 'package', '[Content_Types].xml', '.signature.p7s')) {
        $path = Join-Path $target $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
    Get-ChildItem -LiteralPath $target -Filter '*.nuspec' | Remove-Item -Force
}

# --- -Help ----------------------------------------------------------------------
if ($Help) {
    # A fixed width: with no console (CI, a pipe) the help renders blank.
    Get-Help -Name $PSCommandPath -Detailed | Out-String -Width 100
    exit 0
}

# --- where are we ---------------------------------------------------------------
if ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) {
    Write-Host 'scripts/setup.ps1 is for native Windows; macOS, Linux and WSL use scripts/setup.sh'
    exit 2
}
# The registry holds the machine's own architecture, also when this shell
# is an x64 process emulated on an arm64 machine.
$nativeArch = $null
try {
    $nativeArch = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
} catch {
    $nativeArch = $env:PROCESSOR_ARCHITEW6432
    if (-not $nativeArch) { $nativeArch = $env:PROCESSOR_ARCHITECTURE }
}
switch ($nativeArch) {
    'AMD64' { $Arch = 'x64'; $RustTarget = 'x86_64-pc-windows-msvc' }
    'ARM64' { $Arch = 'arm64'; $RustTarget = 'aarch64-pc-windows-msvc' }
    default {
        Write-Host "unsupported architecture '${nativeArch}': Windows x64 and arm64 are supported"
        exit 1
    }
}
if ($env:CARGO_HOME) { $CargoBin = Join-Path $env:CARGO_HOME 'bin' } else { $CargoBin = Join-Path $env:USERPROFILE '.cargo\bin' }
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Installed = New-Object System.Collections.Generic.List[string]
# The subset of $Installed that are programs in $CargoBin, for the PATH
# shadowing check at the end.
$InstalledBins = New-Object System.Collections.Generic.List[string]
$sessionPath = $env:Path
Sync-SessionPath

# --- -Doctor --------------------------------------------------------------------
if ($Doctor) {
    $script:missing = 0
    $script:required = $true
    function Write-Report {
        param([string]$Name, [string]$NeededBy, [string]$Found)
        if ($Found) {
            Write-Host ('  ok       {0,-16} {1}' -f $Name, $Found)
        } else {
            Write-Host ('  missing  {0,-16} needed by {1}' -f $Name, $NeededBy)
            if ($script:required) { $script:missing++ }
        }
    }
    function Write-ToolReport {
        param([string]$Command, [string]$NeededBy, [string[]]$ArgumentList)
        $found = ''
        if (Test-Command $Command) {
            $found = Get-VersionLine -Command $Command -ArgumentList $ArgumentList
            # On PATH but printing no version: still installed.
            if (-not $found) { $found = '(installed)' }
        }
        Write-Report -Name $Command -NeededBy $NeededBy -Found $found
    }
    Write-Host 'required for just check:'
    Write-ToolReport -Command 'just' -NeededBy 'everything' -ArgumentList @('--version')
    Write-ToolReport -Command 'rustup' -NeededBy 'everything' -ArgumentList @('--version')
    Write-ToolReport -Command 'cargo' -NeededBy 'everything' -ArgumentList @('--version')
    Write-ToolReport -Command 'cargo-nextest' -NeededBy 'just test' -ArgumentList @('nextest', '--version')
    Write-Report -Name 'msvc' -NeededBy 'everything (the linker: VS Build Tools)' -Found "$(Find-Msvc)"
    Write-Host 'required for just ci:'
    Write-ToolReport -Command 'cargo-deny' -NeededBy 'just deny' -ArgumentList @('--version')
    Write-ToolReport -Command 'cargo-shear' -NeededBy 'just shear' -ArgumentList @('--version')
    Write-ToolReport -Command 'actionlint' -NeededBy 'just actionlint' -ArgumentList @('-version')
    Write-ToolReport -Command 'zizmor' -NeededBy 'just zizmor' -ArgumentList @('--version')
    Write-Report -Name 'PSScriptAnalyzer' -NeededBy 'just lint-powershell' -Found "$(Get-PSScriptAnalyzerVersion)"
    Write-Host 'optional:'
    $script:required = $false
    Write-ToolReport -Command 'cargo-llvm-cov' -NeededBy 'just coverage' -ArgumentList @('llvm-cov', '--version')
    Write-ToolReport -Command 'bacon' -NeededBy 'just watch' -ArgumentList @('--version')
    Write-Report -Name 'git-bash' -NeededBy 'the Claude Code Bash tool' -Found "$(Find-GitBash)"
    if ($script:missing -gt 0) {
        Write-Host "$($script:missing) required tool(s) missing: install them with scripts\setup.ps1 -All"
        exit 1
    }
    exit 0
}

# TLS 1.2 for Windows PowerShell 5.1, whose .NET Framework may still offer
# older protocols first; PowerShell 7 negotiates it on its own.
if ($PSVersionTable.PSEdition -ne 'Core') {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}

$TempRoot = Join-Path ([IO.Path]::GetTempPath()) ('setup-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $TempRoot | Out-Null
$restartNeeded = $false
$failure = $null
Push-Location -LiteralPath $RepoRoot
try {
    $shell = "Windows PowerShell $($PSVersionTable.PSVersion)"
    if ($PSVersionTable.PSEdition -eq 'Core') { $shell = "PowerShell $($PSVersionTable.PSVersion)" }
    Write-Step "setup: Windows $([Environment]::OSVersion.Version) ($Arch), $shell"

    # --- Git for Windows --------------------------------------------------------
    if (Test-Command 'git') {
        Write-Note 'ok' "git $(Get-ToolVersion -Command 'git' -ArgumentList @('--version'))"
    } else {
        Write-Note 'install' 'Git for Windows (winget Git.Git)'
        Invoke-Winget -ArgumentList @('--id', 'Git.Git') | Out-Null
        Sync-SessionPath
        if (-not (Test-Command 'git')) { throw 'Git for Windows is installed but git is not on PATH yet: open a new terminal and re-run' }
        $Installed.Add('git')
    }
    # Deep target\ trees pass Windows' 260-character path limit.
    Invoke-Native -FilePath 'git' -ArgumentList @('config', '--global', 'core.longpaths', 'true') | Out-Null

    # --- MSVC: VS Build Tools ---------------------------------------------------
    # rustup-init -y never installs Visual Studio, so the C++ toolset that
    # rustc links with comes first.
    $msvc = Find-Msvc
    if ($msvc) {
        Write-Note 'ok' "MSVC C++ build tools ($msvc)"
    } else {
        $override = '--wait --quiet --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
        if ($Arch -eq 'arm64') { $override += ' --add Microsoft.VisualStudio.Component.VC.Tools.ARM64' }
        if (-not (Test-Administrator)) {
            $command = "winget install --id Microsoft.VisualStudio.BuildTools --exact --source winget --accept-package-agreements --accept-source-agreements --override `"$override`""
            throw "no MSVC C++ build tools found, and installing them needs an elevated shell. In PowerShell run as administrator:`n  $command`nthen re-run scripts\setup.ps1 here."
        }
        Write-Note 'install' 'Visual Studio Build Tools with the C++ workload (winget; several minutes)'
        $code = Invoke-Winget -ArgumentList @('--id', 'Microsoft.VisualStudio.BuildTools', '--override', $override)
        if ($WingetRestart -contains $code) { $restartNeeded = $true }
        # winget's --override cannot change an existing install, so Build
        # Tools without the C++ workload has to be modified by hand.
        if (-not (Find-Msvc)) {
            throw 'Visual Studio Build Tools has no C++ toolset: open Visual Studio Installer, Modify, tick "Desktop development with C++" (on arm64 also the ARM64 build tools), then re-run'
        }
        $Installed.Add('vs-buildtools')
    }

    # --- rustup -----------------------------------------------------------------
    if (-not (Test-Command 'rustup')) {
        Write-Note 'install' "rustup $RustupVersion"
        $init = Get-VerifiedFile -Key "rustup:$Arch" -Url "https://static.rust-lang.org/rustup/archive/$RustupVersion/$RustTarget/rustup-init.exe"
        # Puts the cargo bin directory on the user PATH, which a dev machine
        # wants; the toolchain comes from rust-toolchain.toml below.
        Invoke-Native -FilePath $init -ArgumentList @('-y', '--default-toolchain', 'none', '--profile', 'minimal') -Quiet | Out-Null
        Sync-SessionPath
        $Installed.Add('rustup')
        $InstalledBins.Add('rustup')
    }
    # `rustup toolchain install` reads rust-toolchain.toml from rustup 1.28 on.
    $rustupVersion = Get-ToolVersion -Command 'rustup' -ArgumentList @('--version')
    if ($rustupVersion -and ([version]$rustupVersion -lt [version]'1.28.0')) {
        Write-Note 'update' "rustup $rustupVersion (1.28 or newer is needed)"
        Invoke-Native -FilePath 'rustup' -ArgumentList @('self', 'update') | Out-Null
    } else {
        Write-Note 'ok' "rustup $rustupVersion"
    }

    # --- toolchain: rust-toolchain.toml, then the newest nightly ----------------
    $channel = $null
    foreach ($line in (Get-Content -LiteralPath 'rust-toolchain.toml')) {
        if ($line -match '^channel\s*=\s*"([^"]+)"') { $channel = $Matches[1]; break }
    }
    if (-not $channel) { throw 'rust-toolchain.toml names no channel' }
    $toolchains = Get-CommandOutput -Command 'rustup' -ArgumentList @('toolchain', 'list')
    if ($toolchains | Where-Object { $_ -like "$channel-$RustTarget*" }) {
        Invoke-Native -FilePath 'rustup' -ArgumentList @('toolchain', 'install') -Quiet | Out-Null
    } else {
        Write-Note 'install' "$channel toolchain (rust-toolchain.toml; a few minutes the first time)"
        Invoke-Native -FilePath 'rustup' -ArgumentList @('toolchain', 'install') | Out-Null
    }
    # `toolchain install` leaves an installed nightly where it is; update
    # moves it and its components to the newest build.
    Invoke-Native -FilePath 'rustup' -ArgumentList @('update', '--no-self-update', $channel) -Quiet | Out-Null

    # --- tools for `just check` -------------------------------------------------
    Write-Step 'tools'
    # What Install-Prebuilt moved aside on earlier runs; a copy that is
    # still running stays until the next run.
    Get-ChildItem -LiteralPath $CargoBin -Filter '*.exe.old-*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $cpu = $RustTarget.Split('-')[0]
    if (Test-Outdated -Tool 'just' -Version $JustVersion -Command 'just' -ArgumentList @('--version')) {
        Install-Prebuilt -Tool 'just' -Member 'just.exe' -Url "https://github.com/casey/just/releases/download/$JustVersion/just-$JustVersion-$cpu-pc-windows-msvc.zip"
    }
    if (Test-Outdated -Tool 'cargo-nextest' -Version $NextestVersion -Command 'cargo-nextest' -ArgumentList @('nextest', '--version')) {
        Install-Prebuilt -Tool 'cargo-nextest' -Member 'cargo-nextest.exe' -Url "https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-$NextestVersion/cargo-nextest-$NextestVersion-$RustTarget.zip"
    }

    # --- tools for `just ci` and `just coverage` --------------------------------
    if ($All) {
        $components = Get-CommandOutput -Command 'rustup' -ArgumentList @('component', 'list', '--installed')
        if ($components | Where-Object { $_ -like 'llvm-tools*' }) {
            Write-Note 'ok' 'llvm-tools (rustup component)'
        } else {
            Write-Note 'install' 'llvm-tools (rustup component)'
            Invoke-Native -FilePath 'rustup' -ArgumentList @('component', 'add', 'llvm-tools') -Quiet | Out-Null
            $Installed.Add('llvm-tools')
        }
        $crates = @(
            @{ Name = 'cargo-deny'; Version = $CargoDenyVersion; Probe = @('--version') },
            @{ Name = 'cargo-shear'; Version = $CargoShearVersion; Probe = @('--version') },
            @{ Name = 'cargo-llvm-cov'; Version = $CargoLlvmCovVersion; Probe = @('llvm-cov', '--version') },
            @{ Name = 'bacon'; Version = $BaconVersion; Probe = @('--version') },
            @{ Name = 'zizmor'; Version = $ZizmorVersion; Probe = @('--version') }
        )
        foreach ($crate in $crates) {
            if (Test-Outdated -Tool $crate.Name -Version $crate.Version -Command $crate.Name -ArgumentList $crate.Probe) {
                Invoke-Native -FilePath 'cargo' -ArgumentList @('install', '--locked', '--version', $crate.Version, $crate.Name) | Out-Null
                $Installed.Add($crate.Name)
                $InstalledBins.Add($crate.Name)
            }
        }
        $goArch = 'amd64'
        if ($Arch -eq 'arm64') { $goArch = 'arm64' }
        if (Test-Outdated -Tool 'actionlint' -Version $ActionlintVersion -Command 'actionlint' -ArgumentList @('-version')) {
            Install-Prebuilt -Tool 'actionlint' -Member 'actionlint.exe' -Url "https://github.com/rhysd/actionlint/releases/download/v$ActionlintVersion/actionlint_${ActionlintVersion}_windows_$goArch.zip"
        }
        $psa = Get-PSScriptAnalyzerVersion
        if ($psa -eq $PSScriptAnalyzerVersion) {
            Write-Note 'ok' "PSScriptAnalyzer $psa"
        } else {
            Write-Note 'install' "PSScriptAnalyzer $PSScriptAnalyzerVersion (current user, Windows PowerShell)"
            Install-PSScriptAnalyzer
            $Installed.Add('PSScriptAnalyzer')
        }
    }

    # --- summary ----------------------------------------------------------------
    Write-Step "ready: $(Get-VersionLine -Command 'rustc' -ArgumentList @('--version'))"
    if ($Installed.Count -gt 0) {
        Write-Note 'installed' ($Installed -join ' ')
    } else {
        Write-Note 'installed' 'nothing: every tool was at its pinned version'
    }
    # Another copy earlier on PATH (Machine entries come before User ones)
    # would run instead of the pinned one.
    foreach ($tool in $InstalledBins) {
        $own = [IO.Path]::GetFullPath((Join-Path $CargoBin "$tool.exe"))
        $found = Get-Command -Name $tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found -and ([IO.Path]::GetFullPath($found.Source) -ne $own)) {
            Write-Note 'warning' "your PATH finds $($found.Source) before $own; move $CargoBin earlier to use the pinned $tool"
        }
    }
    $autocrlf = (Get-CommandOutput -Command 'git' -ArgumentList @('config', '--global', '--get', 'core.autocrlf')) -join ''
    if (-not $autocrlf) { $autocrlf = 'unset' }
    Write-Note 'note' "core.autocrlf is $autocrlf; this repository checks out LF either way (.gitattributes)"
    if (-not (Test-PathListed -List $sessionPath -Entry $CargoBin)) {
        if ($env:GITHUB_PATH) { [IO.File]::AppendAllText($env:GITHUB_PATH, "$CargoBin`n") }
        if (Test-PathListed -List ([Environment]::GetEnvironmentVariable('Path', 'User')) -Entry $CargoBin) {
            Write-Note 'PATH' "$CargoBin is on your user PATH now: open a new terminal before using cargo or just"
        } else {
            Write-Note 'PATH' "add $CargoBin to your PATH"
        }
    }
    if ($restartNeeded) { Write-Note 'restart' 'Visual Studio Build Tools asked for a restart: restart Windows before building' }
    Write-Host 'Next: just doctor (what is installed), just check (the pre-commit gate), just hooks (run it on every commit).'
} catch {
    $failure = $_.Exception.Message
} finally {
    Pop-Location
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failure) {
    Write-Host "setup: $failure"
    exit 1
}
exit 0
