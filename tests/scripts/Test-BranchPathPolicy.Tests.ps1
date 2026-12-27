BeforeAll {
    $script:ScriptPath = "$PSScriptRoot/../../Scripts/Test-BranchPathPolicy.ps1"

    function Invoke-BranchPolicyScript {
        param(
            [Parameter(Mandatory)]
            [string]$BranchName,

            [Parameter(Mandatory)]
            [AllowEmptyCollection()]
            [string[]]$ChangedPath,

            [string]$TargetBranch
        )

        # Invoke via -Command (not -File) so a multi-element $ChangedPath array binds to the
        # [string[]] parameter correctly. `pwsh -File` splits arrays into stray positional
        # args, which breaks any test that passes more than one changed path.
        $null = & pwsh -NoProfile -ExecutionPolicy Bypass -Command {
            param($ScriptPath, $BranchName, $ChangedPath, $TargetBranch)
            & $ScriptPath -BranchName $BranchName -ChangedPath $ChangedPath -TargetBranch $TargetBranch
        } -args $script:ScriptPath, $BranchName, $ChangedPath, $TargetBranch 2>&1
        return $LASTEXITCODE
    }
}

Describe 'Test-BranchPathPolicy' -Tag 'Unit' {

    Context 'Protected branch synchronization' {
        It 'Checks <Source> into <Target> with mixed code and infrastructure paths' -ForEach @(
            @{ Source = 'main'; Target = 'develop'; Expected = 0 }
            @{ Source = 'develop'; Target = 'main'; Expected = 0 }
            @{ Source = 'develop'; Target = ''; Expected = 1 }
            @{ Source = 'main'; Target = ''; Expected = 1 }
            @{ Source = 'develop'; Target = 'develop'; Expected = 1 }
            @{ Source = 'main'; Target = 'feature/example'; Expected = 1 }
            @{ Source = 'develop/fix'; Target = 'main'; Expected = 1 }
            @{ Source = 'Develop'; Target = 'main'; Expected = 1 }
            @{ Source = 'main'; Target = 'Develop'; Expected = 1 }
            @{ Source = 'feature/account-guard'; Target = 'develop'; Expected = 1 }
            @{ Source = 'infra/example'; Target = 'develop'; Expected = 1 }
        ) {
            $paths = @('src/Module.psm1', 'Scripts/example.ps1')
            Invoke-BranchPolicyScript -BranchName $Source -TargetBranch $Target -ChangedPath $paths |
                Should -Be $Expected
        }

        It 'Allows account guard source changes into develop' {
            Invoke-BranchPolicyScript -BranchName 'feature/account-guard' -TargetBranch 'develop' -ChangedPath @(
                'src/CharlandCustomizations/Public/AWS/AccountGuard/AccountGuard-Operations.psm1'
            ) | Should -Be 0
        }
    }

    Context 'Branch name format validation' {

        It 'Blocks all changes when branch name has no forward slash' {
            (Invoke-BranchPolicyScript -BranchName 'my-branch-no-slash' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Blocks workflow changes when branch name has no forward slash' {
            (Invoke-BranchPolicyScript -BranchName 'update-workflows' -ChangedPath @(
                '.github/workflows/publish.yml'
            )) | Should -Be 1
        }

        It 'Passes when branch name contains a forward slash' {
            {
                & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @(
                    'src/CharlandCustomizations/Public/Test-Thing.ps1'
                )
            } | Should -Not -Throw
        }

        It 'Returns exit code 0 for passing policy checks' {
            (Invoke-BranchPolicyScript -BranchName 'feature/add-command' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 0
        }

        It 'Allows requirements.txt changes on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'requirements.txt'
            )) | Should -Be 0
        }

        It 'Allows workflow changes on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/github_actions/checkout-5' -ChangedPath @(
                '.github/workflows/publish.yml'
            )) | Should -Be 0
        }

        It 'Allows requirements.txt and workflow changes together on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'requirements.txt',
                '.github/workflows/pr-quality-gate.yml'
            )) | Should -Be 0
        }

        It 'Blocks Scripts changes on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'Scripts/Build-Module.ps1'
            )) | Should -Be 1
        }

        It 'Blocks src changes on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Blocks non-workflow .github changes on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/github_actions/checkout-5' -ChangedPath @(
                '.github/dependabot.yml'
            )) | Should -Be 1
        }

        It 'Blocks requirements.txt lookalikes on Dependabot branches' {
            foreach ($path in @('requirements.txt.bak', 'requirements.txt-extra.ps1')) {
                (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                    $path
                )) | Should -Be 1
            }
        }

        It 'Blocks a directory replacing the requirements.txt manifest on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'requirements.txt/payload.ps1'
            )) | Should -Be 1
        }

        It 'Blocks a mix of allowed and disallowed paths on Dependabot branches' {
            (Invoke-BranchPolicyScript -BranchName 'dependabot/pip/uv-update' -ChangedPath @(
                'requirements.txt',
                'docs/CHANGELOG.md'
            )) | Should -Be 1
        }

        It 'Blocks all changes when branch prefix is not approved' {
            (Invoke-BranchPolicyScript -BranchName 'experiment/new-policy' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Allows approved AI branch prefix copilot-code' {
            {
                & $script:ScriptPath -BranchName 'copilot-code/test-improvements' -ChangedPath @(
                    'src/CharlandCustomizations/Public/Test-Thing.ps1'
                )
            } | Should -Not -Throw
        }
    }

    Context 'Path separation policy' {

        It 'Allows workflow configuration changes on normal code branches' {
            {
                & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @('.github/workflows/pr-quality-gate.yml')
            } | Should -Not -Throw
        }

        It 'Returns exit code 1 when policy validation fails' {
            (Invoke-BranchPolicyScript -BranchName 'feature/add-command' -ChangedPath @('Scripts/Test-ManifestCompliance.ps1')) | Should -Be 1
        }

        It 'Blocks Scripts changes on normal code branches' {
            (Invoke-BranchPolicyScript -BranchName 'feature/add-command' -ChangedPath @(
                'Scripts/Test-ManifestCompliance.ps1'
            )) | Should -Be 1
        }

        It 'Allows source and tests/src changes on normal code branches' {
            {
                & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @(
                    'src/CharlandCustomizations/Public/Test-Thing.ps1',
                    'tests/src/CharlandCustomizations/Public/Git/Test-Thing.Tests.ps1'
                )
            } | Should -Not -Throw
        }

        It 'Allows only the cSpell configuration under .vscode on normal code branches' {
            {
                & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @('.vscode/cspell.json')
            } | Should -Not -Throw

            {
                & $script:ScriptPath -BranchName 'codex-code/add-command' -ChangedPath @('.vscode/cspell.json')
            } | Should -Not -Throw
        }

        It 'Allows neighboring VS Code configuration on normal code branches' {
            foreach ($path in @('.vscode/settings.json', '.vscode/tasks.json', '.vscode/other.json')) {
                {
                    & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @($path)
                } | Should -Not -Throw
            }
        }

        It 'Allows tests/scripts changes on normal code branches' {
            {
                & $script:ScriptPath -BranchName 'feature/add-command' -ChangedPath @('tests/scripts/Build-Module.Tests.ps1')
            } | Should -Not -Throw
        }

        It 'Blocks source changes on infrastructure branches' {
            (Invoke-BranchPolicyScript -BranchName 'infrastructure/update-ci' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Blocks tests/src changes on infrastructure branches' {
            (Invoke-BranchPolicyScript -BranchName 'infrastructure/update-ci' -ChangedPath @(
                'tests/src/CharlandCustomizations/Public/Test-Thing.Tests.ps1'
            )) | Should -Be 1
        }

        It 'Allows Scripts changes on infrastructure branches' {
            {
                & $script:ScriptPath -BranchName 'infrastructure/update-ci' -ChangedPath @('Scripts/Test-BranchPathPolicy.ps1')
            } | Should -Not -Throw
        }

        It 'Allows workflow configuration changes on infrastructure branches' {
            {
                & $script:ScriptPath -BranchName 'workflow/update-quality-gate' -ChangedPath @('.github/workflows/pr-quality-gate.yml')
            } | Should -Not -Throw
        }

        It 'Allows VS Code configuration changes on infrastructure branches' {
            {
                & $script:ScriptPath -BranchName 'infra/editor-config' -ChangedPath @(
                    '.vscode/cspell.json',
                    '.vscode/settings.json'
                )
            } | Should -Not -Throw
        }

        It 'Allows tests/scripts changes on infrastructure branches' {
            {
                & $script:ScriptPath -BranchName 'ci/update-tests' -ChangedPath @('tests/scripts/Build-Module.Tests.ps1')
            } | Should -Not -Throw
        }

        It 'Treats ci as a branch prefix, not a substring' {
            {
                & $script:ScriptPath -BranchName 'feature/concise-docs' -ChangedPath @('src/CharlandCustomizations/Public/Test-Thing.ps1')
            } | Should -Not -Throw

            {
                & $script:ScriptPath -BranchName 'chore/ci-config' -ChangedPath @('src/CharlandCustomizations/Public/Test-Thing.ps1')
            } | Should -Not -Throw
        }
    }

    Context 'AI root branch policy' {

        It 'Blocks src changes on bare copilot/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/new-quality-check' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Blocks Scripts changes on bare copilot/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/add-build-step' -ChangedPath @(
                'Scripts/Build-Module.ps1'
            )) | Should -Be 1
        }

        It 'Blocks tests/src changes on bare copilot/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/refactor-tests' -ChangedPath @(
                'tests/src/CharlandCustomizations/Public/Test-Thing.Tests.ps1'
            )) | Should -Be 1
        }

        It 'Blocks docs changes on bare copilot/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/update-docs' -ChangedPath @(
                'docs/CHANGELOG.md'
            )) | Should -Be 1
        }

        It 'Blocks .github changes on bare copilot/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/workflow-fix' -ChangedPath @(
                '.github/workflows/publish.yml'
            )) | Should -Be 1
        }

        It 'Blocks src changes on bare codex/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'codex/new-feature' -ChangedPath @(
                'src/CharlandCustomizations/Public/Get-Something.ps1'
            )) | Should -Be 1
        }

        It 'Blocks Scripts changes on bare codex/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'codex/infra-update' -ChangedPath @(
                'Scripts/Test-CodeQuality.ps1'
            )) | Should -Be 1
        }

        It 'Blocks tests/src changes on bare kiro/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'kiro/experiment' -ChangedPath @(
                'tests/src/CharlandCustomizations/Public/Something.Tests.ps1'
            )) | Should -Be 1
        }

        It 'Blocks src changes on bare kiro/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'kiro/add-command' -ChangedPath @(
                'src/CharlandCustomizations/Public/New-Thing.ps1'
            )) | Should -Be 1
        }

        It 'Blocks docs changes on bare kiro/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'kiro/doc-updates' -ChangedPath @(
                'docs/QUICK-REFERENCE.md'
            )) | Should -Be 1
        }

        It 'Blocks root file changes on bare codex/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'codex/readme-tweak' -ChangedPath @(
                'README.md'
            )) | Should -Be 1
        }

        It 'Blocks .kiro changes on bare kiro/ branches' {
            (Invoke-BranchPolicyScript -BranchName 'kiro/settings' -ChangedPath @(
                '.kiro/settings/mcp.json'
            )) | Should -Be 1
        }

        It 'Does not confuse bare copilot/ with copilot-code/' {
            (Invoke-BranchPolicyScript -BranchName 'copilot/src-change' -ChangedPath @(
                'src/CharlandCustomizations/Public/Test-Thing.ps1'
            )) | Should -Be 1

            {
                & $script:ScriptPath -BranchName 'copilot-code/src-change' -ChangedPath @(
                    'src/CharlandCustomizations/Public/Test-Thing.ps1'
                )
            } | Should -Not -Throw
        }
    }

    Context 'Publish branch policy' {

        It 'Allows source changes on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @(
                    'src/CharlandCustomizations/CharlandCustomizations.psd1'
                )
            } | Should -Not -Throw
        }

        It 'Allows docs changes on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @(
                    'docs/CHANGELOG.md'
                )
            } | Should -Not -Throw
        }

        It 'Allows .github changes on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @('.github/workflows/publish.yml')
            } | Should -Not -Throw
        }

        It 'Blocks Scripts changes on publish branches' {
            (Invoke-BranchPolicyScript -BranchName 'publish/v0.5.0' -ChangedPath @(
                'Scripts/Build-Module.ps1'
            )) | Should -Be 1
        }

        It 'Allows tests changes on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @('tests/src/Something.Tests.ps1')
            } | Should -Not -Throw
        }

        It 'Allows .kiro changes on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @('.kiro/settings/mcp.json')
            } | Should -Not -Throw
        }

        It 'Allows the cSpell configuration on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.6.0' -ChangedPath @('.vscode/cspell.json')
            } | Should -Not -Throw
        }

        It 'Allows root files on publish branches' {
            {
                & $script:ScriptPath -BranchName 'publish/v0.5.0' -ChangedPath @('README.md')
            } | Should -Not -Throw
        }
    }
}
