Describe 'CharlandCustomizations manifest metadata' -Tag 'Unit' {
    It 'uses the correct lowercase assets path for IconUri' {
        $manifestPath = Join-Path $PSScriptRoot '../../src/CharlandCustomizations/CharlandCustomizations.psd1'
        $manifest = Import-PowerShellDataFile -Path $manifestPath

        $manifest.PrivateData.PSData.IconUri | Should -Be 'https://raw.githubusercontent.com/ccharland/CharlandCustomizations/main/assets/icon-512.png'
    }

    It 'registers the SSM nested module and exports Copy-CHARSSMDocument' {
        $manifestPath = Join-Path $PSScriptRoot '../../src/CharlandCustomizations/CharlandCustomizations.psd1'
        $manifest = Import-PowerShellDataFile -Path $manifestPath

        $manifest.NestedModules | Should -Contain 'Public/AWS/SSM/SSM-Customizations.psm1'
        $manifest.FunctionsToExport | Should -Contain 'Copy-CHARSSMDocument'
        Test-Path (Join-Path $PSScriptRoot '../../src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1') | Should -BeTrue
    }
}
