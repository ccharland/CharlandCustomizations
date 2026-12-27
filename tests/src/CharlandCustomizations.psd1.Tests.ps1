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
