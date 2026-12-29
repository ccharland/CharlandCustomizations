<#
.SYNOPSIS
    Build and optionally install the CharlandCustomizations module
.DESCRIPTION
    Validates module structure, signs files (if certificate available), and optionally installs to user module path.
    Creates a versioned build output in the 'build' directory.

    Safety guardrails:
    - Aborts if a git tag matching the current version already exists.
    - Aborts if duplicate function names are detected across source files.
    - Aborts if the working tree is dirty when -Package or -PrepareRelease is used.
    - Runs Pester tests before packaging (-Package) and aborts on any failure.
    - Throws if -UpdateAllSignatures and -SkipSigning are both specified.

    By default, the signing step only re-signs files with invalid or missing Authenticode
    signatures (including files without a timestamp counter-signature). Use
    -UpdateAllSignatures to force re-signing of all PowerShell files regardless of
    their current signature state.
.PARAMETER Install
    Install module to user's PowerShell modules directory after building
.PARAMETER SkipSigning
    Skip code signing step
.PARAMETER UpdateAllSignatures
    Force re-sign all PowerShell files in the build output, even those with valid
    signatures. Without this switch, only files with invalid, missing, or
    non-timestamped signatures are re-signed.
.PARAMETER SkipAnalysis
    Skip PSScriptAnalyzer code quality check
.PARAMETER Clean
    Remove the build directory before building
.PARAMETER Package
    Create a distributable zip file (requires all files to be signed)
.PARAMETER InstallOnly
    Install module directly from source to versioned module path without build/sign/package steps
.PARAMETER Version
    Set the module version in the manifest before building (for example: 0.3.3)
.PARAMETER BumpVersion
    Increment the module version in the manifest before building (Major, Minor, or Patch)
.PARAMETER Prerelease
    Set the module prerelease label in the manifest (for example: beta1, rc1)
.PARAMETER ClearPrerelease
    Remove the module prerelease label from the manifest.
.PARAMETER PrepareRelease
    Ensure changelog contains an entry for the full version (ModuleVersion plus any prerelease label, for example 1.0.0-preview1) and print release commit and tag commands for tag v<full version>
.EXAMPLE
    ./Build-Module.ps1 -Install
    Builds, signs invalid/missing signatures, and installs the module
.EXAMPLE
    ./Build-Module.ps1 -UpdateAllSignatures -Install
    Builds, re-signs all files, and installs the module
.EXAMPLE
    ./Build-Module.ps1 -Clean
    Cleans and rebuilds without installing
.EXAMPLE
    ./Build-Module.ps1 -Package
    Builds, signs, and creates a distributable zip file
.EXAMPLE
    ./Build-Module.ps1 -BumpVersion Patch -Install
    Increments patch version, then builds, signs, and installs
.EXAMPLE
    ./Build-Module.ps1 -Version 1.0.0 -Package
    Sets version to 1.0.0, then builds, signs, and creates a package
.EXAMPLE
    ./Build-Module.ps1 -InstallOnly
    Installs current source module version without running build/sign/package steps
.EXAMPLE
    ./Build-Module.ps1 -BumpVersion Patch -PrepareRelease
    Increments patch version and prepares changelog/release commands
.EXAMPLE
    ./Build-Module.ps1 -Prerelease beta1 -PrepareRelease
    Sets prerelease label to beta1 and prepares changelog/release commands
#>
[CmdletBinding()]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
    Justification = 'Build script uses Write-Host for real-time build progress output')]
param(
    [switch]$Install,
    [switch]$SkipSigning,
    [switch]$UpdateAllSignatures,
    [switch]$SkipAnalysis,
    [switch]$Clean,
    [switch]$Package,
    [switch]$InstallOnly,
    [version]$Version,
    [ValidateSet('Major', 'Minor', 'Patch')]
    [string]$BumpVersion,
    [string]$Prerelease,
    [switch]$ClearPrerelease,
    [switch]$PrepareRelease
)

$ErrorActionPreference = 'Stop'
$ModuleName = 'CharlandCustomizations'
$SourcePath = Join-Path (Split-Path $PSScriptRoot -Parent) "src/$ModuleName"
Write-Verbose "Sourcepath: $SourcePath"
$ManifestPath = Join-Path $SourcePath "$ModuleName.psd1"
Write-Verbose "Manifest Path: $ManifestPath"
$BuildRoot = Join-Path (Split-Path $PSScriptRoot -Parent) "build"
Write-Verbose "Buildroot: $BuildRoot"
$ChangelogPath = Join-Path (Split-Path $PSScriptRoot -Parent) "docs/CHANGELOG.md"
$didBuild = $false
$performInstall = $Install -or $InstallOnly

Write-Output "Building $ModuleName module..."

if ($InstallOnly -and $Package) {
    throw "-InstallOnly cannot be used with -Package."
}
if ($InstallOnly -and $Clean) {
    throw "-InstallOnly cannot be used with -Clean."
}
if ($InstallOnly -and $SkipSigning) {
    Write-Warning "-SkipSigning has no effect with -InstallOnly."
}
if ($UpdateAllSignatures -and $SkipSigning) {
    throw "-UpdateAllSignatures cannot be used with -SkipSigning."
}

# Clean build directory if requested
if ($Clean -and (Test-Path $BuildRoot)) {
    Write-Output "Cleaning build directory..."
    Remove-Item $BuildRoot -Recurse -Force
}

# Dirty working tree check — prevent packaging/releasing with uncommitted changes
if ($Package -or $PrepareRelease) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "Build aborted: git is required to verify a clean working tree for -Package/-PrepareRelease."
    }

    $gitStatus = git status --porcelain 2>$null
    if ($gitStatus) {
        $dirtyCount = @($gitStatus).Count
        Write-Error "Build aborted: working tree has $dirtyCount uncommitted change(s). Commit or stash changes before using -Package or -PrepareRelease."
        exit 1
    }
    else {
        Write-Verbose "Working tree is clean — safe to proceed with release operations"
    }
}

# Duplicate function name detection — scan source for conflicting definitions
Write-Host "Checking for duplicate function definitions..." -ForegroundColor Yellow
$functionDefinitions = @{}
$sourceFiles = Get-ChildItem -Path $SourcePath -Include *.ps1, *.psm1 -Recurse
foreach ($srcFile in $sourceFiles) {
    $content = Get-Content -Path $srcFile.FullName -Raw
    $matchList = [regex]::Matches($content, '(?mi)^\s*function\s+([\w-]+)')
    foreach ($m in $matchList) {
        $funcName = $m.Groups[1].Value
        if ($functionDefinitions.ContainsKey($funcName)) {
            Write-Error "Build aborted: duplicate function '$funcName' defined in both '$($functionDefinitions[$funcName])' and '$($srcFile.FullName)'."
            exit 1
        }
        $functionDefinitions[$funcName] = $srcFile.FullName
    }
}
Write-Verbose "  Scanned $($sourceFiles.Count) files, found $($functionDefinitions.Count) unique function definitions"

# Pester gate — run tests before packaging to prevent shipping broken code
if ($Package) {
    Write-Host "Running Pester tests (required for -Package)..." -ForegroundColor Yellow
    $testsPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'tests'
    if (Test-Path $testsPath) {
        $pesterResult = Invoke-Pester -Path $testsPath -PassThru -Output Minimal
        if ($pesterResult.FailedCount -gt 0) {
            Write-Error "Build aborted: $($pesterResult.FailedCount) Pester test(s) failed. Fix failing tests before packaging."
            exit 1
        }
        Write-Host "  All $($pesterResult.TotalCount) tests passed" -ForegroundColor Green
    }
    else {
        Write-Warning "Tests directory not found at $testsPath — skipping Pester gate"
    }
}

# Validate source module structure
Write-Host "Validating source module structure..." -ForegroundColor Yellow
if (-not (Test-Path $ManifestPath)) {
    throw "Module manifest not found at $ManifestPath"
}

if ($PSBoundParameters.ContainsKey('Version') -and $PSBoundParameters.ContainsKey('BumpVersion')) {
    throw "Specify either -Version or -BumpVersion, not both."
}

if ($PSBoundParameters.ContainsKey('Prerelease') -and $ClearPrerelease) {
    throw "Specify either -Prerelease or -ClearPrerelease, not both."
}

# Optionally update the module version in the manifest before build.
if ($PSBoundParameters.ContainsKey('Version') -or
    $PSBoundParameters.ContainsKey('BumpVersion') -or
    $PSBoundParameters.ContainsKey('Prerelease') -or
    $ClearPrerelease) {

    $manifestData = Import-PowerShellDataFile -Path $ManifestPath
    $currentVersion = [version]$manifestData.ModuleVersion
    $currentPrerelease = $manifestData.PrivateData.PSData.Prerelease
    $targetVersion = $currentVersion
    $targetPrerelease = $currentPrerelease

    if ($PSBoundParameters.ContainsKey('Version')) {
        $targetVersion = $Version
        Write-Output "Updating module version: $currentVersion -> $targetVersion"
    }
    else {
        switch ($BumpVersion) {
            'Major' { $targetVersion = [version]::new($currentVersion.Major + 1, 0, 0) }
            'Minor' { $targetVersion = [version]::new($currentVersion.Major, $currentVersion.Minor + 1, 0) }
            'Patch' { $targetVersion = [version]::new($currentVersion.Major, $currentVersion.Minor, $currentVersion.Build + 1) }
        }
        Write-Output "Bumping module version ($BumpVersion): $currentVersion -> $targetVersion"
    }

    if ($PSBoundParameters.ContainsKey('Prerelease')) {
        $targetPrerelease = $Prerelease
        Write-Output "Setting prerelease label: '$currentPrerelease' -> '$targetPrerelease'"
    }
    elseif ($ClearPrerelease) {
        $targetPrerelease = $null
        Write-Output "Clearing prerelease label: '$currentPrerelease' -> ''"
    }

    $updateManifestParams = @{
        Path          = $ManifestPath
        ModuleVersion = $targetVersion
        ErrorAction   = 'Stop'
    }

    if ($targetPrerelease) {
        $updateManifestParams.Prerelease = $targetPrerelease
    }

    Update-ModuleManifest @updateManifestParams
}

if (-not $InstallOnly) {
    # Run PSScriptAnalyzer if available
    if ($SkipAnalysis) {
        Write-Host "Skipping PSScriptAnalyzer (SkipAnalysis flag set)" -ForegroundColor Yellow
    }
    elseif (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
        Write-Host "Running PSScriptAnalyzer..." -ForegroundColor Yellow
        Import-Module PSScriptAnalyzer
        Write-Verbose "Path: $($SourcePath)"
        $analysisResults = Invoke-ScriptAnalyzer -Path $SourcePath -Recurse -Severity Error, Warning

        if ($analysisResults) {
            Write-Warning "PSScriptAnalyzer found issues:"
            $analysisResults | Format-Table -Property Severity, RuleName, ScriptName, Line, Message -AutoSize
            $errors = $analysisResults | Where-Object Severity -eq 'Error'
            if ($errors) {
                Write-Error "Build failed: PSScriptAnalyzer found $($errors.Count) error(s)"
                Write-Host "Run './Test-CodeQuality.ps1' for detailed analysis" -ForegroundColor Yellow
                exit 1
            }

            $warnings = $analysisResults | Where-Object Severity -eq 'Warning'
            if ($warnings) {
                Write-Warning "Found $($warnings.Count) warning(s) - consider fixing before release"
            }
        }
        else {
            Write-Host "  PSScriptAnalyzer: No issues found" -ForegroundColor Green
        }
    }
    else {
        Write-Host "  PSScriptAnalyzer not installed - skipping code analysis" -ForegroundColor Yellow
        Write-Host "  Install with: Install-Module PSScriptAnalyzer" -ForegroundColor Yellow
    }
}
else {
    Write-Host "Install-only mode: skipping PSScriptAnalyzer/build/sign/package steps" -ForegroundColor Yellow
}

# Test manifest and get version
Write-Host "Reading module manifest..." -ForegroundColor Yellow
$manifest = Test-ModuleManifest -Path $ManifestPath -ErrorAction Stop
$version = $manifest.Version.ToString()
$manifestData = Import-PowerShellDataFile -Path $ManifestPath
$prerelease = $manifestData.PrivateData.PSData.Prerelease
# Full version (ModuleVersion plus PSData.Prerelease), for example 1.0.0-preview1.
# auto-tag-publish.yml and publish.yml build the same value: tag v<full version>.
$releaseVersion = $version
if ($prerelease) {
    $releaseVersion = "$version-$prerelease"
}
$releaseTag = "v$releaseVersion"
$artifactVersion = $releaseVersion
Write-Output "  Version: $version"
if ($prerelease) {
    Write-Output "  Prerelease: $prerelease"
}
Write-Output "  GUID: $($manifest.Guid)"

# Abort if a git tag for this version already exists in the repository
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Build aborted: git is required to validate tag collisions (tag '$releaseTag')."
}

# Ensure tags are available in shallow clones (best-effort)
try { git fetch --tags --quiet 2>$null } catch { }

# Check the v-prefixed tag that auto-tagging creates and the bare version
$existingTag = @(git tag -l $releaseTag 2>$null) + @(git tag -l $releaseVersion 2>$null) | Where-Object { $_ }

# Building the tagged commit itself (publish.yml checks out the release tag) is not a collision
$tagAtHead = $false
if ($existingTag) {
    $headCommit = git rev-parse --verify --quiet 'HEAD^{commit}' 2>$null
    $tagCommit = @($existingTag | ForEach-Object { git rev-parse --verify --quiet "refs/tags/$_^{commit}" 2>$null })
    $tagAtHead = [bool]$headCommit -and
        $tagCommit.Count -eq @($existingTag).Count -and
        @($tagCommit | Where-Object { $_ -ne $headCommit }).Count -eq 0
}

if ($existingTag -and $tagAtHead) {
    Write-Output "  Tag '$releaseTag' points at HEAD; building the tagged release"
}
elseif ($existingTag) {
    Write-Error "Build aborted: tag '$releaseTag' already exists in the repository. Bump the version before building."
    exit 1
}
else {
    Write-Verbose "Tag '$releaseTag' does not exist — safe to build"
}

if (-not $InstallOnly) {
    # Create versioned build directory
    $BuildPath = Join-Path $BuildRoot "$ModuleName\$artifactVersion"
    Write-Output "Creating build directory: $BuildPath"
    if (Test-Path $BuildPath) {
        Remove-Item $BuildPath -Recurse -Force
    }
    New-Item -ItemType Directory -Path $BuildPath -Force | Out-Null

    # Copy module files to build directory
    Write-Output "Copying module files to build directory..."
    Copy-Item -Path "$SourcePath\*" -Destination $BuildPath -Recurse -Force
    Write-Output "  Copied to: $BuildPath"

    Write-Output "Looking for .gitkeep placeholders in $($BuildPath)"
    # Delete any .gitkeep placeholders in $BuildPath
    Get-ChildItem -Path $BuildRoot -Filter '.gitkeep' -Recurse -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue

    # Remove any non-PowerShell files that shouldn't be in the published module
    $allowedBuildExtensions = @('.ps1', '.psm1', '.psd1')
    $junkFiles = @(Get-ChildItem -Path $BuildPath -Recurse -File |
        Where-Object { $_.Extension -notin $allowedBuildExtensions })
    if ($junkFiles.Count -gt 0) {
        Write-Output "  Removing $($junkFiles.Count) non-PowerShell file(s) from build output:"
        foreach ($junk in $junkFiles) {
            Write-Output "    Removed: $($junk.Name)"
            Remove-Item -Path $junk.FullName -Force
        }
    }


    # Validate all files declared in the manifest FileList exist in the build output
    Write-Host "Validating manifest FileList..." -ForegroundColor Yellow
    $manifestData = Import-PowerShellDataFile -Path $ManifestPath
    $missingFiles = @()

    # Check RootModule
    if ($manifestData.RootModule) {
        $rootModulePath = Join-Path $BuildPath $manifestData.RootModule
        if (-not (Test-Path $rootModulePath)) {
            $missingFiles += "RootModule: $($manifestData.RootModule)"
        }
    }

    # Check NestedModules
    if ($manifestData.NestedModules) {
        foreach ($nested in $manifestData.NestedModules) {
            $nestedPath = Join-Path $BuildPath ($nested -replace '^\.\/', '' -replace '^\.\\', '')
            if (-not (Test-Path $nestedPath)) {
                $missingFiles += "NestedModule: $nested"
            }
        }
    }

    # Check FileList
    if ($manifestData.FileList) {
        foreach ($file in $manifestData.FileList) {
            $filePath = Join-Path $BuildPath ($file -replace '^\.\/', '' -replace '^\.\\', '')
            if (-not (Test-Path $filePath)) {
                $missingFiles += "FileList: $file"
            }
        }
    }

    if ($missingFiles.Count -gt 0) {
        Write-Error "Build validation failed - files declared in manifest are missing from build output:"
        $missingFiles | ForEach-Object { Write-Error "  $_" }
        exit 1
    }
    else {
        $totalChecked = @($manifestData.RootModule).Count +
        @($manifestData.NestedModules).Count +
        @($manifestData.FileList).Count
        Write-Host "  All $totalChecked manifest-declared files present in build output" -ForegroundColor Green
    }

    # Test the built module
    $builtManifestPath = Join-Path $BuildPath "$ModuleName.psd1"
    Write-Output "Testing built module..."
    Remove-Module $ModuleName -ErrorAction SilentlyContinue
    Import-Module $builtManifestPath -Force -ErrorAction Stop
    $commands = Get-Command -Module $ModuleName
    Write-Output "  Exported $($commands.Count) functions"
    $didBuild = $true
}

# Sign files if certificate available and not skipped
$allFilesSigned = $false
if (-not $InstallOnly -and -not $SkipSigning) {
    Write-Output "Checking for code signing certificate..."
    $cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
    Where-Object { $_.NotAfter -gt (Get-Date) -and $_.HasPrivateKey } |
    Sort-Object NotAfter -Descending |
    Select-Object -First 1

    if ($cert) {
        Write-Output "  Found certificate: $($cert.Subject)"

        # Load Set-CHARAuthenticodeSignature if not already available
        if (-not (Get-Command Set-CHARAuthenticodeSignature -ErrorAction SilentlyContinue)) {
            . (Join-Path (Split-Path $PSScriptRoot -Parent) 'src/CharlandCustomizations/Public/Set-CHARAuthenticodeSignature.ps1')
        }

        $allFiles = Get-ChildItem -Path $BuildPath -Include *.ps1, *.psm1, *.psd1 -Recurse

        if ($UpdateAllSignatures) {
            Write-Output "Signing all built module files (-UpdateAllSignatures)..."
            $filesToSign = $allFiles
        }
        else {
            # Default: only sign files with invalid, missing, or non-timestamped signatures
            Write-Output "Checking signatures and signing invalid/missing files..."
            $filesToSign = @()
            foreach ($file in $allFiles) {
                $sig = Get-AuthenticodeSignature -FilePath $file.FullName
                if ($sig.Status -ne 'Valid') {
                    Write-Verbose "  Needs signing (status: $($sig.Status)): $($file.Name)"
                    $filesToSign += $file
                }
                elseif (-not $sig.TimeStamperCertificate) {
                    Write-Verbose "  Needs signing (missing timestamp): $($file.Name)"
                    $filesToSign += $file
                }
                else {
                    Write-Verbose "  Valid signature: $($file.Name)"
                }
            }

            $alreadyValid = $allFiles.Count - $filesToSign.Count
            if ($alreadyValid -gt 0) {
                Write-Output "  $alreadyValid file(s) already have valid signatures"
            }
        }

        $signedCount = 0
        $failedCount = 0

        if ($filesToSign.Count -eq 0) {
            Write-Output "  All files already have valid signatures — nothing to sign"
            $allFilesSigned = $true
        }
        else {
            Write-Output "  Signing $($filesToSign.Count) file(s)..."
            foreach ($file in $filesToSign) {
                try {
                    $result = Set-CHARAuthenticodeSignature -MyCert $cert -Path $file.FullName
                    if ($result.Status -eq 'Valid') {
                        Write-Output "  Signed: $($file.Name)"
                        $signedCount++
                    }
                    else {
                        Write-Warning "Signing failed for $($file.Name): $($result.Status)"
                        $failedCount++
                    }
                }
                catch {
                    Write-Warning "Failed to sign $($file.Name): $_"
                    $failedCount++
                }
            }

            if ($failedCount -eq 0) {
                $allFilesSigned = $true
                Write-Output "  All files signed successfully ($signedCount signed)"
            }
            else {
                Write-Warning "Some files failed to sign: $failedCount failed, $signedCount succeeded"
            }
        }
    }
    else {
        Write-Output "  No code signing certificate found, skipping signing"
    }
}
elseif (-not $InstallOnly) {
    Write-Output "Skipping code signing (SkipSigning flag set)"
}

# Create distribution package if requested
if (-not $InstallOnly -and $Package) {
    Write-Output "`nCreating distribution package..."

    # Verify all files are signed
    if (-not $allFilesSigned) {
        Write-Error "Cannot create package: Not all files are signed. Run without -SkipSigning to sign files."
        exit 1
    }

    # Verify signatures
    Write-Output "Verifying signatures..."
    $filesToVerify = Get-ChildItem -Path $BuildPath -Include *.ps1, *.psm1, *.psd1 -Recurse
    $invalidSignatures = @()

    foreach ($file in $filesToVerify) {
        $sig = Get-AuthenticodeSignature -FilePath $file.FullName
        if ($sig.Status -ne 'Valid') {
            $invalidSignatures += [PSCustomObject]@{
                File   = $file.Name
                Status = $sig.Status
            }
        }
    }

    if ($invalidSignatures.Count -gt 0) {
        Write-Error "Cannot create package: Some files have invalid signatures:"
        $invalidSignatures | Format-Table -AutoSize
        exit 1
    }

    Write-Output "  All signatures verified"

    # Create package directory
    $packageDir = Join-Path $BuildRoot "packages"
    if (-not (Test-Path $packageDir)) {
        New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
    }

    # Create zip file
    $zipName = "$ModuleName-$artifactVersion.zip"
    $zipPath = Join-Path $packageDir $zipName

    if (Test-Path $zipPath) {
        Remove-Item $zipPath -Force
    }

    Write-Output "Creating package: $zipName"
    Compress-Archive -Path $BuildPath -DestinationPath $zipPath -CompressionLevel Optimal

    # Calculate hash
    $hash = Get-FileHash -Path $zipPath -Algorithm SHA256
    $hashFile = "$zipPath.sha256"
    "$($hash.Hash)  $zipName" | Set-Content -Path $hashFile -Encoding ASCII

    Write-Output "  Package created: $zipPath"
    Write-Output "  SHA256: $($hash.Hash)"
    Write-Output "  Hash file: $hashFile"

    # Create README for package
    $readmePath = Join-Path $packageDir "README-$artifactVersion.txt"
    $readmeContent = @"
$ModuleName v$artifactVersion
Distribution Package

Created: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
SHA256: $($hash.Hash)

Installation:
1. Extract $zipName
2. Copy the extracted folder to: `$HOME\Documents\PowerShell\Modules\
3. Import-Module $ModuleName

Verification:
- All files are digitally signed
- Verify hash: Get-FileHash $zipName -Algorithm SHA256
- Expected: $($hash.Hash)

Requirements:
- PowerShell 7.2 or later
- AWS.Tools.Common, AWSPowerShell.NetCore, or AWSPowerShell

For more information, see the module documentation.
"@

    Set-Content -Path $readmePath -Value $readmeContent -Encoding UTF8
    Write-Output "  Package README: $readmePath"
}

# Install if requested
if ($performInstall) {
    Write-Output "`nInstalling module..."
    # Find the user-scoped module directory from PSModulePath
    # On Windows: ~/Documents/PowerShell/Modules
    # On macOS/Linux: ~/.local/share/powershell/Modules
    $userModulePath = ($env:PSModulePath -split [System.IO.Path]::PathSeparator) |
    Where-Object { $_ -like "*$HOME*" -and $_ -notlike "*$PSHOME*" } |
    Select-Object -First 1

    if (-not $userModulePath) {
        throw "Could not determine user module path from `$env:PSModulePath"
    }

    $installBasePath = Join-Path $userModulePath $ModuleName
    $installPath = Join-Path $installBasePath $artifactVersion

    # Remove old versions if they exist
    if (Test-Path $installBasePath) {
        Write-Output "  Removing existing installations..."
        Get-ChildItem $installBasePath -Directory | ForEach-Object {
            Write-Output "    Removing version: $($_.Name)"
            Remove-Item $_.FullName -Recurse -Force
        }
    }

    # Create base directory if needed
    if (-not (Test-Path $installBasePath)) {
        New-Item -ItemType Directory -Path $installBasePath -Force | Out-Null
    }

    if ($InstallOnly) {
        Write-Output "  Install-only: copying source module files..."
        New-Item -ItemType Directory -Path $installPath -Force | Out-Null
        Copy-Item -Path "$SourcePath\*" -Destination $installPath -Recurse -Force
    }
    else {
        # Copy built module to install location
        Copy-Item -Path $BuildPath -Destination $installBasePath -Recurse -Force
    }
    Write-Output "  Installed to: $installPath"

    # Verify installation
    Remove-Module $ModuleName -ErrorAction SilentlyContinue
    Import-Module (Join-Path $installPath "$ModuleName.psd1") -Force
    $installedModule = Get-Module $ModuleName
    Write-Output "  Module imported successfully: v$($installedModule.Version)"
}

if ($PrepareRelease) {
    if (Test-Path -Path $ChangelogPath) {
        $changelogContent = Get-Content -Path $ChangelogPath -Raw
        # Same heading match as auto-tag-publish.yml: ## [1.0.0] or ## [1.0.0-preview1]
        $entryPattern = "(?m)^## \[$([regex]::Escape($releaseVersion))\]"

        if ($changelogContent -notmatch $entryPattern) {
            $newEntry = @"
## [$releaseVersion] - $(Get-Date -Format 'yyyy-MM-dd')

### Added
-

### Changed
-

### Fixed
-

"@
            $firstReleaseMatch = [regex]::Match($changelogContent, "(?m)^## \[")
            if ($firstReleaseMatch.Success) {
                $before = $changelogContent.Substring(0, $firstReleaseMatch.Index)
                $after = $changelogContent.Substring($firstReleaseMatch.Index)
                $updatedChangelog = $before + $newEntry + $after
            }
            else {
                $updatedChangelog = $changelogContent.TrimEnd() + "`r`n`r`n" + $newEntry
            }

            Set-Content -Path $ChangelogPath -Value $updatedChangelog -Encoding UTF8
            Write-Output "Added changelog template entry for ${releaseVersion}: $ChangelogPath"
        }
        else {
            Write-Output "Changelog already contains an entry for $releaseVersion"
        }
    }
    else {
        Write-Warning "Changelog not found: $ChangelogPath"
    }
}

Write-Output "`nBuild complete!"
Write-Output "Module: $ModuleName v$releaseVersion"
if ($didBuild) {
    Write-Output "Build output: $BuildPath"
}
else {
    Write-Output "Mode: Install-only (no build output created)"
}

if ($Package) {
    Write-Output "Distribution package: build/packages/$ModuleName-$artifactVersion.zip"
}

if (-not $performInstall) {
    Write-Output "`nTo install, run: ./Build-Module.ps1 -Install"
}
if (-not $InstallOnly -and -not $Package -and $allFilesSigned) {
    Write-Output "To create distribution package, run: ./Build-Module.ps1 -Package"
}
if (-not $InstallOnly) {
    Write-Output "To clean and rebuild, run: ./Build-Module.ps1 -Clean"
}

Write-Output "`nRelease commands (for $releaseTag):"
Write-Output "  git add src/$ModuleName/$ModuleName.psd1 docs/CHANGELOG.md"
Write-Output "  git commit -m \"Release $releaseTag\""
Write-Output "  Merge branch publish/$releaseTag into main; auto-tag-publish.yml then creates tag $releaseTag"
if (-not $PrepareRelease) {
    Write-Output "Optional: add changelog entry automatically with ./Build-Module.ps1 -PrepareRelease"
}

# SIG # Begin signature block
# MIIgygYJKoZIhvcNAQcCoIIguzCCILcCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCBFRXtcWtdDZDKg
# oeO9vqxv8HqHIad4zkuSZ4fNVZKo/aCCG1gwggN5MIIC/qADAgECAhAcz51nzeIZ
# /xLZmv82guWnMAoGCCqGSM49BAMDMHwxCzAJBgNVBAYTAlVTMQ4wDAYDVQQIDAVU
# ZXhhczEQMA4GA1UEBwwHSG91c3RvbjEYMBYGA1UECgwPU1NMIENvcnBvcmF0aW9u
# MTEwLwYDVQQDDChTU0wuY29tIFJvb3QgQ2VydGlmaWNhdGlvbiBBdXRob3JpdHkg
# RUNDMB4XDTE5MDMwNzE5MzU0N1oXDTM0MDMwMzE5MzU0N1oweDELMAkGA1UEBhMC
# VVMxDjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3VzdG9uMREwDwYDVQQKDAhT
# U0wgQ29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNpZ25pbmcgSW50ZXJtZWRp
# YXRlIENBIEVDQyBSMjB2MBAGByqGSM49AgEGBSuBBAAiA2IABOpt7gyJbfdl1TyX
# rJy6JZGueJwq39d2z/FOJTbnNRuYrlS823MWKvLp+ziKPRCumlXWYiCS5X0xZxWv
# 2FIxsD9Tf7tCm8JcqSsa6W8uRyjXT+yEBglVRcOJGZiIjeFxJKOCAUcwggFDMBIG
# A1UdEwEB/wQIMAYBAf8CAQAwHwYDVR0jBBgwFoAUgtGFczDnNQTTjgKS++Wk0cQh
# 6M0weAYIKwYBBQUHAQEEbDBqMEYGCCsGAQUFBzAChjpodHRwOi8vd3d3LnNzbC5j
# b20vcmVwb3NpdG9yeS9TU0xjb20tUm9vdENBLUVDQy0zODQtUjEuY3J0MCAGCCsG
# AQUFBzABhhRodHRwOi8vb2NzcHMuc3NsLmNvbTARBgNVHSAECjAIMAYGBFUdIAAw
# EwYDVR0lBAwwCgYIKwYBBQUHAwMwOwYDVR0fBDQwMjAwoC6gLIYqaHR0cDovL2Ny
# bHMuc3NsLmNvbS9zc2wuY29tLWVjYy1Sb290Q0EuY3JsMB0GA1UdDgQWBBQyeLEO
# kNtGzxrPtmMRbf4w52dUMDAOBgNVHQ8BAf8EBAMCAYYwCgYIKoZIzj0EAwMDaQAw
# ZgIxAIZwNaUUH2Oi1OfK9PES0J4Ay3EIm1mAOjpxEHItL3pSmV+5tJ/iQQqK2Dwg
# evkxFQIxAIHLuf6CWo8Wvxn2XZR/+3do0Q/XjqQSbfhJlqwRUVPlxUz5aK1vpJwv
# LRHaPzhzXTCCA8AwggNHoAMCAQICEFEd7vPtDKtYV7OYcsTNL88wCgYIKoZIzj0E
# AwMweDELMAkGA1UEBhMCVVMxDjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3Vz
# dG9uMREwDwYDVQQKDAhTU0wgQ29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNp
# Z25pbmcgSW50ZXJtZWRpYXRlIENBIEVDQyBSMjAeFw0yNjA4MDcxOTA3NTdaFw0y
# NzExMDgxOTA3NTdaMHkxCzAJBgNVBAYTAlVTMRYwFAYDVQQIDA1OZXcgSGFtcHNo
# aXJlMRQwEgYDVQQHDAtOZXcgSXBzd2ljaDEdMBsGA1UECgwUQ2hyaXN0b3BoZXIg
# Q2hhcmxhbmQxHTAbBgNVBAMMFENocmlzdG9waGVyIENoYXJsYW5kMHYwEAYHKoZI
# zj0CAQYFK4EEACIDYgAEnBTifag8qbU07/B2aFtw7h3deXWsME/+F18vvlqQOnQg
# 5YNQyYRisw1XkwtXq2m1AMiqAddMEVOkmxIi71eYqVi87p/RQct3k/HuXi/clk4C
# YqaYFCEpq7tFMUDd8cUCo4IBkzCCAY8wDAYDVR0TAQH/BAIwADAfBgNVHSMEGDAW
# gBQyeLEOkNtGzxrPtmMRbf4w52dUMDB5BggrBgEFBQcBAQRtMGswRwYIKwYBBQUH
# MAKGO2h0dHA6Ly9jZXJ0LnNzbC5jb20vU1NMY29tLVN1YkNBLWNvZGVTaWduaW5n
# LUVDQy0zODQtUjIuY2VyMCAGCCsGAQUFBzABhhRodHRwOi8vb2NzcHMuc3NsLmNv
# bTBRBgNVHSAESjBIMAgGBmeBDAEEATA8BgwrBgEEAYKpMAEDAwEwLDAqBggrBgEF
# BQcCARYeaHR0cHM6Ly93d3cuc3NsLmNvbS9yZXBvc2l0b3J5MBMGA1UdJQQMMAoG
# CCsGAQUFBwMDMEwGA1UdHwRFMEMwQaA/oD2GO2h0dHA6Ly9jcmxzLnNzbC5jb20v
# U1NMY29tLVN1YkNBLWNvZGVTaWduaW5nLUVDQy0zODQtUjIuY3JsMB0GA1UdDgQW
# BBRaKfdK1zqVgfdqPHp69Ump7V7QDjAOBgNVHQ8BAf8EBAMCB4AwCgYIKoZIzj0E
# AwMDZwAwZAIwfyXRtBRHbkmoEP6vHjnUe6Xb6WUcfzZ+r2mFqz3pxpokqXkdYfbn
# ySinlBy2oScEAjAmFdwaA7/yG/M+bPD8UviQ9p13KC3R2X1eXbRlCoRwLwdKSF89
# FQPG4jtmL9FPIawwggaCMIIEaqADAgECAhA2wrC9fBs656Oz3TbLyXVoMA0GCSqG
# SIb3DQEBDAUAMIGIMQswCQYDVQQGEwJVUzETMBEGA1UECBMKTmV3IEplcnNleTEU
# MBIGA1UEBxMLSmVyc2V5IENpdHkxHjAcBgNVBAoTFVRoZSBVU0VSVFJVU1QgTmV0
# d29yazEuMCwGA1UEAxMlVVNFUlRydXN0IFJTQSBDZXJ0aWZpY2F0aW9uIEF1dGhv
# cml0eTAeFw0yMTAzMjIwMDAwMDBaFw0zODAxMTgyMzU5NTlaMFcxCzAJBgNVBAYT
# AkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLjAsBgNVBAMTJVNlY3RpZ28g
# UHVibGljIFRpbWUgU3RhbXBpbmcgUm9vdCBSNDYwggIiMA0GCSqGSIb3DQEBAQUA
# A4ICDwAwggIKAoICAQCIndi5RWedHd3ouSaBmlRUwHxJBZvMWhUP2ZQQRLRBQIF3
# FJmp1OR2LMgIU14g0JIlL6VXWKmdbmKGRDILRxEtZdQnOh2qmcxGzjqemIk8et8s
# E6J+N+Gl1cnZocew8eCAawKLu4TRrCoqCAT8uRjDeypoGJrruH/drCio28aqIVEn
# 45NZiZQI7YYBex48eL78lQ0BrHeSmqy1uXe9xN04aG0pKG9ki+PC6VEfzutu6Q3I
# cZZfm00r9YAEp/4aeiLhyaKxLuhKKaAdQjRaf/h6U13jQEV1JnUTCm511n5avv4N
# +jSVwd+Wb8UMOs4netapq5Q/yGyiQOgjsP/JRUj0MAT9YrcmXcLgsrAimfWY3MzK
# m1HCxcquinTqbs1Q0d2VMMQyi9cAgMYC9jKc+3mW62/yVl4jnDcw6ULJsBkOkrcP
# LUwqj7poS0T2+2JMzPP+jZ1h90/QpZnBkhdtixMiWDVgh60KmLmzXiqJc6lGwqoU
# qpq/1HVHm+Pc2B6+wCy/GwCcjw5rmzajLbmqGygEgaj/OLoanEWP6Y52Hflef3XL
# vYnhEY4kSirMQhtberRvaI+5YsD3XVxHGBjlIli5u+NrLedIxsE88WzKXqZjj9Zi
# 5ybJL2WjeXuOTbswB7XjkZbErg7ebeAQUQiS/uRGZ58NHs57ZPUfECcgJC+v2wID
# AQABo4IBFjCCARIwHwYDVR0jBBgwFoAUU3m/WqorSs9UgOHYm8Cd8rIDZsswHQYD
# VR0OBBYEFPZ3at0//QET/xahbIICL9AKPRQlMA4GA1UdDwEB/wQEAwIBhjAPBgNV
# HRMBAf8EBTADAQH/MBMGA1UdJQQMMAoGCCsGAQUFBwMIMBEGA1UdIAQKMAgwBgYE
# VR0gADBQBgNVHR8ESTBHMEWgQ6BBhj9odHRwOi8vY3JsLnVzZXJ0cnVzdC5jb20v
# VVNFUlRydXN0UlNBQ2VydGlmaWNhdGlvbkF1dGhvcml0eS5jcmwwNQYIKwYBBQUH
# AQEEKTAnMCUGCCsGAQUFBzABhhlodHRwOi8vb2NzcC51c2VydHJ1c3QuY29tMA0G
# CSqGSIb3DQEBDAUAA4ICAQAOvmVB7WhEuOWhxdQRh+S3OyWM637ayBeR7djxQ8Si
# hTnLf2sABFoB0DFR6JfWS0snf6WDG2gtCGflwVvcYXZJJlFfym1Doi+4PfDP8s0c
# qlDmdfyGOwMtGGzJ4iImyaz3IBae91g50QyrVbrUoT0mUGQHbRcF57olpfHhQESt
# z5i6hJvVLFV/ueQ21SM99zG4W2tB1ExGL98idX8ChsTwbD/zIExAopoe3l6JrzJt
# Pxj8V9rocAnLP2C8Q5wXVVZcbw4x4ztXLsGzqZIiRh5i111TW7HV1AtsQa6vXy63
# 3vCAbAOIaKcLAo/IU7sClyZUk62XD0VUnHD+YvVNvIGezjM6CRpcWed/ODiptK+e
# vDKPU2K6synimYBaNH49v9Ih24+eYXNtI38byt5kIvh+8aW88WThRpv8lUJKaPn3
# 7+YHYafob9Rg7LyTrSYpyZoBmwRWSE4W6iPjB7wJjJpH29308ZkpKKdpkiS9WNsf
# /eeUtvRrtIEiSJHN899L1P4l6zKVsdrUu1FX1T/ubSrsxrYJD+3f3aKg6yxdbugo
# t06YwGXXiy5UUGZvOu3lXlxA+fC13dQ5OlL2gIb5lmF6Ii8+CQOYDwXM+yd9dbmo
# cQsHjcRPsccUd5E9FiswEqORvz8g3s+jR3SFCgXhN4wz7NgAnOgpCdUo4uDyllU9
# PzCCBqcwggSPoAMCAQICEQCQrAhyIP3Fp8RrXMcN9z0GMA0GCSqGSIb3DQEBDAUA
# MFcxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLjAsBgNV
# BAMTJVNlY3RpZ28gUHVibGljIFRpbWUgU3RhbXBpbmcgUm9vdCBSNDYwHhcNMjYw
# MzI1MDAwMDAwWhcNNDEwMzI0MjM1OTU5WjBVMQswCQYDVQQGEwJHQjEYMBYGA1UE
# ChMPU2VjdGlnbyBMaW1pdGVkMSwwKgYDVQQDEyNTZWN0aWdvIFB1YmxpYyBUaW1l
# IFN0YW1waW5nIENBIFI0MTCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIB
# AK7kSqIBrYIcYvlmLVuaA8zw1RfBhkn4G1CoemzjcYtML6yNUvKmwGH7y6/5MuSC
# 1UYP/+9KYDSqvMQt/1hEKHYxMAD9oZpBkoaDQFEKbOJHelsKe+BaO0ZcENTKfePc
# raVkA7wrGAW2XHA5gQCQv4IKori/3PNOXxnDMOk8yIMgVrlMeTxqfWJ4XkjT1xc2
# s9DD7URHWWJOFobTPoWs6mrDFlaY9FlAHDYTfbzvxQHVsvRmn3W+5ZmCwyk02I8K
# gGPT/UX4sTz41GiR+ppwUjQXa1+2tEHZbsdAKUtH3OPEVtZvlt7atx4h83IdRR8o
# Yi8wjY3OjFKXFecWpQbzzsPxbUKPwMWiTrzwkrFa8dH/1pDKRJt371W62PfqKPay
# Cr/XbnBOlRn8CALSmHnRtGzuAWtTJpcT3BKw6oy8IIL6wSbu938F6ZIbRNIc1dKb
# IJtr4ULN6R5ZfTdNEhwXctqp3RHDbg4fuOl6LjNoaFwjud92EEDhzxFJzE1jqN4c
# sceZIwxOT1aqfsfh0uFQE/lgTBuBs3i6/WL2W1OceWLy3XEdXRK1f0EWCuea6dNf
# X2RRdjUfk5EltFnJkN2+bWhnK14OPRKcyjOv5hKZ0iV4NRNd1+hjtva1rPyzb5Bs
# 7EvFxqEQhgZbOq7qH3nm0rBwA0dxniBOYCFPdu246JCxAgMBAAGjggFuMIIBajAf
# BgNVHSMEGDAWgBT2d2rdP/0BE/8WoWyCAi/QCj0UJTAdBgNVHQ4EFgQUOnSlDGfG
# QlDC/bX8x7spNIL0erkwDgYDVR0PAQH/BAQDAgGGMBIGA1UdEwEB/wQIMAYBAf8C
# AQAwEwYDVR0lBAwwCgYIKwYBBQUHAwgwIwYDVR0gBBwwGjAIBgZngQwBBAIwDgYM
# KwYBBAGyMQECAQMIMEwGA1UdHwRFMEMwQaA/oD2GO2h0dHA6Ly9jcmwuc2VjdGln
# by5jb20vU2VjdGlnb1B1YmxpY1RpbWVTdGFtcGluZ1Jvb3RSNDYuY3JsMHwGCCsG
# AQUFBwEBBHAwbjBHBggrBgEFBQcwAoY7aHR0cDovL2NydC5zZWN0aWdvLmNvbS9T
# ZWN0aWdvUHVibGljVGltZVN0YW1waW5nUm9vdFI0Ni5wN2MwIwYIKwYBBQUHMAGG
# F2h0dHA6Ly9vY3NwLnNlY3RpZ28uY29tMA0GCSqGSIb3DQEBDAUAA4ICAQAy3lJH
# ZvGeA2b43yhzoarvobHVzbfl+RfuPDwej0wCQkYAN6scTt2GwFe22qbOCv/tllqF
# lLKQZE+E9jVyuPTbyQHwrM7R0oLapAEDC1+CowsqSRf/ptira5Pfd4PoHICnb9co
# PQtyZmHSQp5y9IGvqWf1qNfq7V2fHZ8DvEQrLUzeoGF9BJRYu2OzacW3QQtUum3N
# OVf0gPRwv6I4991uhncJ6VP4lcpUpHZKB7R3hiIUC09mR9KjzPVnXHvL9n2bAwiU
# ECfK5Zezhiw27F2tgi39DETfU8M4n0N6xLgFzsf05M5GURX8C9+IX9V6kpmmKtrU
# zMti4LD66gtmf+mSm934K81NL6YQeMEk1rpYrWPypcW76Mir6wb1AgseLIHqn/Gk
# euQm7zOTDf3f5WoX14qVNjZWNHF3JxkutV6ZnhinfCLfdv5bnwKWUfceqOajCVnt
# I6uCbHxjBg6SCsexc5AfIGno7gVFvwifT4XONPsSUaJ71XsJ+EvciVUVnjOO4qxm
# 0fWJTd8a7jP8mc4ZPqwJvQFtOp7+6G+kUJAF0fnE8YgD8uttBReNTa1YmAeFMiqc
# 38e8fI4eLm0zjM/eeGCHasnoqqrbGwcF41iz9HXzFDwN4iD5z3QShp6HRiU3UpTw
# DJiiXcr0z6pjl7PyzJ3/tmWtGehV7CAfc/WlyzCCBuIwggTKoAMCAQICEQDnTvJV
# sFBP+tum3/f8i6MVMA0GCSqGSIb3DQEBDAUAMFUxCzAJBgNVBAYTAkdCMRgwFgYD
# VQQKEw9TZWN0aWdvIExpbWl0ZWQxLDAqBgNVBAMTI1NlY3RpZ28gUHVibGljIFRp
# bWUgU3RhbXBpbmcgQ0EgUjQxMB4XDTI2MDMyNTAwMDAwMFoXDTM3MDYyNDIzNTk1
# OVowcjELMAkGA1UEBhMCR0IxFzAVBgNVBAgTDkdyZWF0ZXIgTG9uZG9uMRgwFgYD
# VQQKEw9TZWN0aWdvIExpbWl0ZWQxMDAuBgNVBAMTJ1NlY3RpZ28gUHVibGljIFRp
# bWUgU3RhbXBpbmcgU2lnbmVyIFIzNzCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCC
# AgoCggIBALL/w21L3FDZRS0FEXfZuPtUrefibnRSqOT/NNyJLOJhXjQfUspqHT+g
# SSVgbjYThUI/cO+wFQHoOakKQNnSMKdkE8gR69ofXlkk5DAVY/ZlevliOUmlvrw2
# Vuz4SU28rHfb/Vgd17eqpRIvJuO6XE8vPpPzn4c4iorszUF6nwuynKEQ/+rqfDmQ
# bFNKsa+5+Z4f4kXwKdUFxUwUDjQWUhiHRwMlUWGF9N91aAvL+9a4sxCgqR/ez8W8
# HJ/XqvSu1vIeb+J6bDFKKgkv3PJkMMpQ0BsdeXR2FejZXFRXY1w9dZe6gqyMv7px
# +TpWbYMefECUV0WxoEMgXUk6RKcLo94uUHOdmfZu4Xe8ghglyro3/N4VEKTj8dcP
# PvOBGxFEx1QH6uHKTkWhloGPDScurcZnd8KUtTHl6zmlQDHM04MwGfsmQViKnYEA
# YE8RHl5XRE6GTq0ZMb59SIyJX6+CODVic/kW+dhbIS1Z5AP8HaGne/PRG+12QzSn
# eKDJp3Ot+k4GrmmlWT9iy6FNCQ/32K+d4cAZ+Ll7uWbEn6Z6gE+tEu7MyZvzWvPN
# sRKMkcyyflFW1zpRyzutwypALXc9Qg7sFsYERNXa58KZXqU9Onc/tck6+adQJFM9
# tW8xOnE//P5I4eDj84IGGKqzgUD37ihC+WST3DfY0YBKWL0ZaubnAgMBAAGjggGO
# MIIBijAfBgNVHSMEGDAWgBQ6dKUMZ8ZCUML9tfzHuyk0gvR6uTAdBgNVHQ4EFgQU
# YRDpehKvUcSF1PLPpHQPUM0gr/gwDgYDVR0PAQH/BAQDAgbAMAwGA1UdEwEB/wQC
# MAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwSgYDVR0gBEMwQTAIBgZngQwBBAIw
# NQYMKwYBBAGyMQECAQMIMCUwIwYIKwYBBQUHAgEWF2h0dHBzOi8vc2VjdGlnby5j
# b20vQ1BTMEoGA1UdHwRDMEEwP6A9oDuGOWh0dHA6Ly9jcmwuc2VjdGlnby5jb20v
# U2VjdGlnb1B1YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNybDB6BggrBgEFBQcBAQRu
# MGwwRQYIKwYBBQUHMAKGOWh0dHA6Ly9jcnQuc2VjdGlnby5jb20vU2VjdGlnb1B1
# YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNydDAjBggrBgEFBQcwAYYXaHR0cDovL29j
# c3Auc2VjdGlnby5jb20wDQYJKoZIhvcNAQEMBQADggIBAAPqPY3RrM36GXqTpsoH
# n9TpW5I6z3dkFvc9zPL1W0Egq7j3jtnkbAvRoWeAjGX4ZK4sWsmA+u4EJG8okQmy
# buS/4tDUI5UIQb21n4hG2vihxShrneWB0VoQ2VLQ3jCCRmRtAQ+/7H7WVKNiH5Pg
# l4v2ZTOdPsStzpKnl1YuRrmww/+bcZmLqgk909ywIpZqAfubYfbEMYjIckLk90f2
# mG+L8qaGSS2JJVM02pV5XltZ1fbOFETpRN/PQhwygIv33qUUjJ1fE4ITgw0McMzR
# qziWdOJP8ocxxw7qXxz1OdRWCalyL1qvUgAFnZTVdSRiMYZKf0wLcQcM/1Xf1W4F
# W9nff8ERX8RZJGt/TtPuMWmUpf6BCv9Q6o8YyUTtknvZRpSQ0nLttWXdtwsrN2mM
# gfMuR//gxVrVXvDzCoK/lbiA6dEZOW53lQwBFtEzwE/FH8JdhegyYg4PymZOTZrG
# BEvgsbxe25yEhJ0IdGa1pwCYsarldJhJVMdNcAOU7jyIMqHcczav3wtIXp/SwbXZ
# 3xX0mfsLfANSJ47G4qPgx1atb6GIlTaQXzu/p4fTQeAIUVzZXT4K984IyfuO7NLj
# WMtog1wGUpZD98pv+4Mt9Y5bvfPUjaUVjtePy1DVdi0rl5ESNYi0zyOmXVxtA5zz
# xu1H7RdLZOZugT/XjX69rY9bMYIEyDCCBMQCAQEwgYwweDELMAkGA1UEBhMCVVMx
# DjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3VzdG9uMREwDwYDVQQKDAhTU0wg
# Q29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNpZ25pbmcgSW50ZXJtZWRpYXRl
# IENBIEVDQyBSMgIQUR3u8+0Mq1hXs5hyxM0vzzANBglghkgBZQMEAgEFAKCBhDAY
# BgorBgEEAYI3AgEMMQowCKACgAChAoAAMBkGCSqGSIb3DQEJAzEMBgorBgEEAYI3
# AgEEMBwGCisGAQQBgjcCAQsxDjAMBgorBgEEAYI3AgEVMC8GCSqGSIb3DQEJBDEi
# BCDoBYgNVe6ED2KWfi77jazAwfnZWlDLtCtQZdB0H67fEDALBgcqhkjOPQIBBQAE
# ZjBkAjBLHiGHxvSOOrk2z2sWu/N84rmwttqQbXsNDHcRFxHCv9HGoSOSxCsrCovJ
# ASjmqVkCMH58QsZa/0nLupP0BMfmaDX3v76bPC1ClF4Uda+vd1hDluyYAnxL8HEA
# 97uORf+TC6GCAyMwggMfBgkqhkiG9w0BCQYxggMQMIIDDAIBATBqMFUxCzAJBgNV
# BAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLDAqBgNVBAMTI1NlY3Rp
# Z28gUHVibGljIFRpbWUgU3RhbXBpbmcgQ0EgUjQxAhEA507yVbBQT/rbpt/3/Iuj
# FTANBglghkgBZQMEAgIFAKB5MBgGCSqGSIb3DQEJAzELBgkqhkiG9w0BBwEwHAYJ
# KoZIhvcNAQkFMQ8XDTI2MTIyOTE2MzU0NlowPwYJKoZIhvcNAQkEMTIEMBo0Z8hs
# KdMgCcQFsLmpYjj/0s2AxBLJsh/hD1dNbkcE2UkNmZgSbGsr4Lhn4zsrxTANBgkq
# hkiG9w0BAQEFAASCAgBOkHRD6SqOychLJD3QDGTizZxMf+VJMwGHQ21mXH8UJSig
# iMEouLEGTzLzd/QtxAPgkfWn7ZrMWvaQL3ki5EphQcCzb2lx4DFf9/JUbXxQ/FGq
# 5YmYPo4rjRr/FdyL8DawfrTe45zXO0YzL3Ua9Db0eTbpkMR4tN7f5spKD55odyvZ
# CRCOyWtnrgK5Ya0FdsB6Jae+kvokf1soEoPbdpnfSFqoadnakQd/+Sdc3+FhTU3p
# o8d1YDr/MdWVYYU6mp6Bh4qHbtErr54SvBjpAQVEevVCk5dBnN4OhvPxjKLM9B49
# 7HC/QwHP6/1cA7ClWrsQxtIYXWIu/bsrfEyn1zs/mQL3dN6Fz9UF/T9CRaI+fHOH
# T5DegAHc3Ij0RoiDcbNV3nOCu7TPKOaQJqP/8tRlrIp4tJCWneENM8ulND7ivNSR
# wDT/y1ninBSumrl8F/rUfmACzLZ1OsJFUaJ7Wx5G0i+NeeDmNat1Q5uAIuFPCX00
# nU3S4/AlvOLG6vA5DAt30Pnbb3dOFBB1GBYcJswpQwxwIPlkHTSiSy4GUOCssOG/
# CQYeVPWyIHqy6Swky7X0urQB7i6sWOFgOLStN65ucf3w+ghmqYDWQLZSvX455bbQ
# FAronNFf5slZL+r0/rSGHVbkKyfTju3YEGHKyL/f31DuDVfCIgokBBISwig7pQ==
# SIG # End signature block
