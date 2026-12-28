Describe 'CharlandCustomizations manifest metadata' -Tag 'Unit' {
    It 'uses the correct lowercase assets path for IconUri' {
        $manifestPath = Join-Path $PSScriptRoot '../../src/CharlandCustomizations/CharlandCustomizations.psd1'
        $manifest = Import-PowerShellDataFile -Path $manifestPath

        $manifest.PrivateData.PSData.IconUri | Should -Be 'https://raw.githubusercontent.com/ccharland/CharlandCustomizations/main/assets/icon-512.png'
    }

    # Regression: the Account Guard functions were exported in FunctionsToExport but the nested
    # module was missing from NestedModules, so they were not available after Import-Module.
    It 'lists every nested module file that exists under Public and no missing ones' {
        $srcRoot = Join-Path $PSScriptRoot '../../src/CharlandCustomizations'
        $manifest = Import-PowerShellDataFile -Path (Join-Path $srcRoot 'CharlandCustomizations.psd1')

        foreach ($nested in $manifest.NestedModules) {
            Test-Path (Join-Path $srcRoot $nested) | Should -BeTrue -Because "$nested is listed in NestedModules"
        }
        $onDisk = Get-ChildItem -Path (Join-Path $srcRoot 'Public') -Recurse -Filter '*.psm1' -File |
            ForEach-Object { [System.IO.Path]::GetRelativePath($srcRoot, $_.FullName).Replace('\', '/') }
        foreach ($file in $onDisk) {
            $manifest.NestedModules | Should -Contain $file -Because "$file exists under Public but is not in NestedModules"
        }
    }

    It 'registers the SSM nested module and exports Copy-CHARSSMDocument' {
        $manifestPath = Join-Path $PSScriptRoot '../../src/CharlandCustomizations/CharlandCustomizations.psd1'
        $manifest = Import-PowerShellDataFile -Path $manifestPath

        $manifest.NestedModules | Should -Contain 'Public/AWS/SSM/SSM-Customizations.psm1'
        $manifest.FunctionsToExport | Should -Contain 'Copy-CHARSSMDocument'
        Test-Path (Join-Path $PSScriptRoot '../../src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1') | Should -BeTrue
    }
}

BeforeDiscovery {
    $script:HasAwsTools = [bool](Get-Module -ListAvailable -Name 'AWS.Tools.Common', 'AWSPowerShell.NetCore')
}

Describe 'CharlandCustomizations manifest PowerShell compatibility' -Tag 'Unit' {
    BeforeAll {
        $script:ManifestPath = Join-Path $PSScriptRoot '../../src/CharlandCustomizations/CharlandCustomizations.psd1'
        $script:Manifest = Import-PowerShellDataFile -Path $script:ManifestPath
    }

    It 'requires PowerShell 7.6' {
        [version]$script:Manifest.PowerShellVersion | Should -Be ([version]'7.6')
    }

    It 'is limited to the Core edition' {
        $script:Manifest.CompatiblePSEditions | Should -Be @('Core')
    }

    It 'runs on a host that meets the minimum version' {
        $PSVersionTable.PSVersion | Should -BeGreaterOrEqual ([version]$script:Manifest.PowerShellVersion)
    }

    It 'imports on the host pwsh (7.6 or later)' -Skip:(-not $script:HasAwsTools) {
        $command = "`$env:CHAR_AUTO_INSTALL_AWS_TOOLS = 'true'; Import-Module '$($script:ManifestPath.Replace("'", "''"))' -ErrorAction Stop; (Get-Command -Name Find-CHARCFNStackError).Name"
        $result = & pwsh -NoProfile -NonInteractive -Command $command 2>&1
        $LASTEXITCODE | Should -Be 0
        ($result | Out-String) | Should -Match 'Find-CHARCFNStackError'
    }

    It 'is rejected with a minimum-version error when the required version is higher than the host' {
        $higher = Join-Path $TestDrive 'Higher'
        New-Item -Path $higher -ItemType Directory | Out-Null
        $manifestText = (Get-Content -Path $script:ManifestPath -Raw) -replace "PowerShellVersion = '7\.6'", "PowerShellVersion = '99.0'"
        Set-Content -Path (Join-Path $higher 'Higher.psd1') -Value $manifestText
        $command = "Import-Module '$((Join-Path $higher 'Higher.psd1').Replace("'", "''"))' -ErrorAction Stop"
        $result = & pwsh -NoProfile -NonInteractive -Command $command 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($result | Out-String) | Should -Match 'minimum.*PowerShell version'
    }
}
