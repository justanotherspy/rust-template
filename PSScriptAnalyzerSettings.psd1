# PSScriptAnalyzer settings for scripts/*.ps1: `just lint-powershell` and the
# VS Code PowerShell extension both read this file.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # The scripts are console programs that talk to a person; Write-Host
        # keeps that text out of the output stream, which carries return
        # values between functions.
        'PSAvoidUsingWriteHost'
    )
    # The scripts must run in Windows PowerShell 5.1, which every Windows
    # machine has, as well as PowerShell 7: flag syntax, cmdlets and .NET
    # types that 5.1 lacks, also when the lint runs under pwsh.
    Rules        = @{
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseCompatibleTypes    = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
    }
}
