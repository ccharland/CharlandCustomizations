<#
.SYNOPSIS
    CharlandCustomizations module loader.

.DESCRIPTION
    Main module file for CharlandCustomizations. Validates prerequisites, then
    dot-sources all public and private function files.

    Public functions (src/Public/*.ps1) are exported automatically.
    Private functions (src/Private/*.ps1) are available internally but not exported.

    AWS-specific functions are loaded via NestedModules defined in the manifest.

.NOTES
    Requires PowerShell 7.2+
    Requires AWS.Tools.Common v5+ or AWSPowerShell.NetCore v5+ (see docs/INSTALLATION.md)
    Modified by Kiro (aws-common-params spec): removed Export-ModuleMember,
    exports now controlled by manifest FunctionsToExport list.
#>

# Require AWS PowerShell tools v5+.
# Prompt to install if not found, or throw if version < 5.

$awsCmd = Get-Command -Name 'Set-AWSCredential' -ErrorAction SilentlyContinue
if (-not $awsCmd) {
    $ask = 'AWS PowerShell tools not found. Install current AWS.Tools.Common ?'
    $installAwsTools = $false
    $canPrompt = ($Host -and $Host.UI -and $Host.UI.RawUI -and [Environment]::UserInteractive)

    $installAwsTools = $false
    if ($env:CHAR_AUTO_INSTALL_AWS_TOOLS -eq 'true') {
        $installAwsTools = $true
    } elseif ($PSCmdlet -and $PSCmdlet.ShouldContinue) {
        $installAwsTools = $PSCmdlet.ShouldContinue($ask, 'Install AWS Tools.Common')
    } elseif ($Host -and $Host.UI -and (-not [System.Environment]::UserInteractive -eq $false)) {
        $choices = [System.Management.Automation.Host.ChoiceDescription[]] @(
            (New-Object System.Management.Automation.Host.ChoiceDescription '&Yes', 'Install AWS.Tools.Common now'),
            (New-Object System.Management.Automation.Host.ChoiceDescription '&No', 'Do not install and stop module import')
        )
        $selection = $Host.UI.PromptForChoice('Install AWS Tools.Common', $ask, $choices, 1)
        $installAwsTools = ($selection -eq 0)
    }

    if ($installAwsTools) {
        Install-Module -Name 'AWS.Tools.Common'  -Scope CurrentUser
        $awsCmd = Get-Command -Name 'Set-AWSCredential' -ErrorAction SilentlyContinue
        if (-not $awsCmd) {
            throw 'AWS.Tools.Common install failed. This module requires AWS.Tools.Common v5+ or AWSPowerShell.NetCore v5+.'
        }
    } else {
        throw 'AWS.Tools.Common install declined. This module requires AWS.Tools.Common v5+ or AWSPowerShell.NetCore v5+.'
    }
}
# Minimum supported AWS PowerShell version. It is a floor, not a pin: newer versions are fine.
# Keep this in step with docs/INSTALLATION.md (AWS PowerShell baseline).
$minimumAwsVersion = [version]'5.0.0'
$awsVersion = $awsCmd.Module.Version
if ($awsVersion -lt $minimumAwsVersion) {
    throw "AWS PowerShell tools $($awsCmd.Module.Name) v$awsVersion detected. Version 5+ is required (minimum $minimumAwsVersion). Run: Update-AWSToolsModule, or Update-Module $($awsCmd.Module.Name)"
} else {
    Write-Verbose "AWS PowerShell tools v$awsVersion detected."
}

# Dot-source public functions (exported)
$publicScripts = Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -File -ErrorAction SilentlyContinue
foreach ($file in $publicScripts) {
    . $file.FullName
}

# Dot-source private functions (internal helpers, not exported)
$privateScripts = Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -File -ErrorAction SilentlyContinue
foreach ($file in $privateScripts) {
    . $file.FullName
}
