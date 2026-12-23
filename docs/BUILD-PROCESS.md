# Build Process

## Overview

The build process creates versioned, signed module artifacts from source while keeping the source directory clean and version-agnostic.

## Directory Structure

```
Source:  src/CharlandCustomizations/               (no version in path)
Build:   build/CharlandCustomizations/<version>/   (versioned output)
Install: $HOME/Documents/PowerShell/Modules/CharlandCustomizations/<version>/
```

## Build Script Usage

### Basic Build

```powershell
# Validate and build (no install)
./Scripts/Build-Module.ps1
```

Creates versioned output in `build/CharlandCustomizations/<version>/`

### Build and Install

```powershell
# Build, sign, and install
./Scripts/Build-Module.ps1 -Install
```

Installs to user's PowerShell modules directory with version number.

### Install Only (No Build)

```powershell
# Install current source version only
./Scripts/Build-Module.ps1 -InstallOnly
```

Install-only mode:
- Skips analyzer, build output creation, signing, and packaging
- Copies source module files directly to: `$HOME/Documents/PowerShell/Modules/CharlandCustomizations/<version>/`

### Create Distribution Package

```powershell
# Build, sign, and create distributable zip
./Scripts/Build-Module.ps1 -Package
```

**Requirements for packaging:**
- All files must be signed (cannot use `-SkipSigning`)
- All signatures must be valid
- Creates versioned zip in `build/packages/`
- Includes SHA256 hash file for verification
- Generates installation README

**Package contents:**
- `CharlandCustomizations-<version>.zip` - Module package
- `CharlandCustomizations-<version>.zip.sha256` - Hash for verification
- `README-<version>.txt` - Installation instructions

### Clean Build

```powershell
# Remove build directory and rebuild
./Scripts/Build-Module.ps1 -Clean -Install
```

### Skip Signing

```powershell
# Build without code signing
./Scripts/Build-Module.ps1 -SkipSigning -Install
```

### Update Version During Build

```powershell
# Set an explicit version before build
./Scripts/Build-Module.ps1 -Version 0.3.3

# Increment semantic version before build
./Scripts/Build-Module.ps1 -BumpVersion Patch
./Scripts/Build-Module.ps1 -BumpVersion Minor
./Scripts/Build-Module.ps1 -BumpVersion Major
```

Notes:
- Use either `-Version` or `-BumpVersion` (not both in the same run).
- The selected version is written to `src/CharlandCustomizations/CharlandCustomizations.psd1` before build output is created.

### Prepare Changelog and Release Commands

```powershell
# Add changelog template (if missing) and print release commands
./Scripts/Build-Module.ps1 -PrepareRelease

# Common release flow
./Scripts/Build-Module.ps1 -BumpVersion Patch -PrepareRelease -Clean -Install
```

`-PrepareRelease` behavior:
- Ensures `docs/CHANGELOG.md` contains a section for the current version
- Prints version-aware git commands for commit and tag (for example, `Release v0.3.3` and `v0.3.3`)

### Publish to PowerShell Repository

Use the publish script after a successful build so publish validation runs against the signed build output.

```powershell
# Read current manifest version
$version = (Test-ModuleManifest ./src/CharlandCustomizations/CharlandCustomizations.psd1).Version.ToString()

# Publish path should target the signed build output, not src/
$publishPath = "./build/CharlandCustomizations/$version"

# Dry run first
./Scripts/Publish-CharlandCustomizations.ps1 -Path $publishPath -Repository PSGallery -WhatIf

# Actual publish
./Scripts/Publish-CharlandCustomizations.ps1 -Path $publishPath -Repository PSGallery
```

Notes:
- The publish script validates Authenticode signatures by default.
- Signature validation cannot be bypassed — the publish script always requires all module files to have valid Authenticode signatures before publishing.
- API key can come from `PSGALLERY_API_KEY`, `Get-Secret PSGalleryApiKey`, or prompt input.
- PSGallery publishing is only allowed when:
   - Current branch is `main`
   - `HEAD` has immutable release tag `ModuleVersion[-Prerelease]` from `CharlandCustomizations.psd1` (for example, `0.2.0-beta1` or `0.2.0`)

### Release Secrets and Renewal

The release automation (`auto-tag-publish.yml` and `publish.yml`) depends on these repository secrets. If one expires, releases stop.

| Secret | Used by | What it is | Renew |
|---|---|---|---|
| `RELEASE_PAT` | `auto-tag-publish.yml` (tag push) | Fine-grained PAT, only this repo, **Contents: Read and write** | **Before 2027-07-01** (set 2026-12-11, expires 2027-07-01) |
| `PSGALLERY_API_KEY` | `publish.yml` | PowerShell Gallery API key (push scope for this package) | Before its expiry on PowerShell Gallery |
| `TAG_SIGNING_GPG_PRIVATE_KEY` / `TAG_SIGNING_GPG_PASSPHRASE` | `auto-tag-publish.yml` (tag signing) | GPG key `FD11E7D17FE07968` | When the key expires or is rotated |
| `TAG_SIGNING_GPG_PUBLIC_KEY` | `publish.yml` (tag verification) | Public half of the same key | With the private key |

> **Owner action:** renew `RELEASE_PAT` before it expires. An expired `RELEASE_PAT` stopped the v0.9.0 release:
> auto-tag run [45099732111](https://github.com/ccharland/CharlandCustomizations/actions/runs/45099732111) failed with
> `remote: Invalid username or token` and no `v0.9.0` tag was created.

To renew `RELEASE_PAT`:

1. Create a fine-grained PAT: repository access **Only** `ccharland/CharlandCustomizations`, permission **Contents: Read and write**, nothing else.
2. Save it (it prompts, so the token is not shown):

   ```bash
   gh secret set RELEASE_PAT --repo ccharland/CharlandCustomizations
   ```

3. Check it with a dry run. The **Check RELEASE_PAT works** step must print `RELEASE_PAT is valid.`:

   ```bash
   gh workflow run auto-tag-publish.yml --repo ccharland/CharlandCustomizations --ref main -f dry_run=true
   ```

### Source Signature Compliance Gate

Validate source and release scripts before packaging/publishing:

```powershell
./Scripts/Test-SignatureCompliance.ps1
```

Default gate scope:
- `Scripts/`
- `src/CharlandCustomizations/`

The gate validates `.ps1`, `.psm1`, and `.psd1` files and fails if any signature status is not `Valid`.

## Manifest Compliance Gate

Validate the module manifest before packaging/publishing:

```powershell
./Scripts/Test-ManifestCompliance.ps1
```

The gate verifies that `FunctionsToExport` matches the public function surface and that every `.psd1` array and `.psm1` `Export-ModuleMember -Function` array is sorted alphabetically with one element per line. The PR quality gate and main status checks run this same script, so malformed export arrays block merges.

## Build Process Steps

1. **Validate Source**
   - Checks module manifest exists
   - Tests manifest syntax
   - Runs manifest compliance checks for export drift, `.psd1` array formatting, and nested module export-list formatting
   - Reads version number
   - Runs PSScriptAnalyzer (if installed)

2. **Create Build Directory**
   - Creates `build/CharlandCustomizations/<version>/`
   - Removes existing build for that version

3. **Copy Files**
   - Copies all module files from source to build directory
   - Preserves directory structure

4. **Test Module**
   - Imports built module
   - Validates all functions export correctly
   - Reports function count

5. **Sign Files** (if certificate available)
   - Finds valid code signing certificate
   - Signs all `.ps1`, `.psm1`, `.psd1` files in build output
   - Uses Sectigo timestamp server
   - Verifies all signatures

6. **Create Package** (if `-Package` flag)
   - Verifies all files are signed
   - Creates zip file
   - Generates SHA256 hash
   - Creates installation README

7. **Install** (if `-Install` flag)
   - Removes old versions from install location
   - Copies built module to `$HOME/Documents/PowerShell/Modules/`
   - Imports and validates installed module

## Version Management

### Source (src/)
- No version in directory path
- Version only in `.psd1` manifest
- Easy to work with, no path changes

### Build (build/)
- Versioned directory: `build/CharlandCustomizations/0.3.0/`
- Ready for distribution
- Gitignored (not committed)

### Install ($HOME/Documents/PowerShell/Modules/)
- Versioned directory: `CharlandCustomizations/<version>/`
- PowerShell automatically loads highest version
- Multiple versions can coexist

## Workflow

### Development
```powershell
# Edit files in src/CharlandCustomizations/
# Test directly from source
Import-Module ./src/CharlandCustomizations/CharlandCustomizations.psd1 -Force
```

### Release
```powershell
# 1. Update CHANGELOG.md
# 2. Build and test (optionally bump version as part of build)
./Scripts/Build-Module.ps1 -Clean -BumpVersion Patch -Install

# 3. Validate source signatures (Scripts + src)
./Scripts/Test-SignatureCompliance.ps1

# 4. Commit release changes on main
git checkout main
git add src/CharlandCustomizations/CharlandCustomizations.psd1 docs/CHANGELOG.md
git commit -m "Release v0.3.0"

# 5. Create immutable release tag from manifest version/prerelease
$manifest = Test-ModuleManifest ./src/CharlandCustomizations/CharlandCustomizations.psd1
$releaseTag = 'v' + $manifest.Version.ToString()
if ($manifest.PrivateData.PSData.Prerelease) {
   $releaseTag = "$releaseTag-$($manifest.PrivateData.PSData.Prerelease)"
}
git tag $releaseTag

# 6. Determine version and publish from signed build output
$version = (Test-ModuleManifest ./src/CharlandCustomizations/CharlandCustomizations.psd1).Version.ToString()
$publishPath = "./build/CharlandCustomizations/$version"
./Scripts/Publish-CharlandCustomizations.ps1 -Path $publishPath -Repository PSGallery -WhatIf
./Scripts/Publish-CharlandCustomizations.ps1 -Path $publishPath -Repository PSGallery

# 7. Verify
Get-Module CharlandCustomizations
Get-Command -Module CharlandCustomizations

# 8. Push branch and tags
git push
git push --tags
```

### Distribution
```powershell
# Build and create signed distribution package
./Scripts/Build-Module.ps1 -Package

# Package is in: build/packages/CharlandCustomizations-<version>.zip
# With hash file: build/packages/CharlandCustomizations-<version>.zip.sha256

# Verify package integrity
Get-FileHash build/packages/CharlandCustomizations-0.3.0.zip -Algorithm SHA256
# Compare with .sha256 file
```

## Release Flow with Develop

Planned release work flows through `develop` (see [ADR-011](architecture-decisions/011-develop-branch-and-release-planning.md)):

1. Work for a planned release is built on `feature/release-X.Y.Z`, branched from `develop`, and merged to `develop` by pull request.
2. A pull request from `develop` into `main` is merged with a merge commit (never squash or "Rebase and merge").
3. A `publish/vX.Y.Z` branch off `main` bumps the version, updates the changelog and re-signs files, as described above.
4. After the tag, rebase `develop`, then the open release branches, onto `main`. Every commit stays signed.

Hotfixes and Dependabot updates go straight to `main` and reach `develop` through that rebase.

## Troubleshooting

### Build Directory Not Created
Check permissions on repository directory.

### Module Not Found After Install
```powershell
# Check module path
$env:PSModulePath -split ';'

# Should include: C:\Users\<You>\Documents\PowerShell\Modules
```

### Old Version Still Loading
```powershell
# Remove all versions
Remove-Module CharlandCustomizations
Remove-Item $HOME/Documents/PowerShell/Modules/CharlandCustomizations -Recurse

# Reinstall
./Scripts/Build-Module.ps1 -Install
```

### Signing Fails
- Ensure you have a valid code signing certificate
- Certificate must not be expired
- Certificate must have private key
- Use `-SkipSigning` to bypass

## Distribution

### API Key Storage

The publish script looks for a PSGallery API key in this order:

1. `PSGALLERY_API_KEY` environment variable
2. `Get-Secret PSGalleryApiKey` (SecretManagement module)
3. Interactive prompt

Do not commit the API key to this repository, a module manifest, a script, or a tracked `.psd1` file.

```powershell
# Environment variable
$env:PSGALLERY_API_KEY = 'paste-key-here'

# SecretManagement
Set-Secret -Name PSGalleryApiKey -Secret 'paste-key-here'
```

### Private Distribution

If the module must stay private, publish to a private NuGet-compatible repository:

- Azure Artifacts
- JFrog Artifactory
- ProGet
- Nexus

Register the feed once, then publish with `-Repository <FeedName>` instead of `PSGallery`.

### Verifying Packages

```powershell
# Verify hash
$hash = Get-FileHash build/packages/CharlandCustomizations-0.3.0.zip -Algorithm SHA256
Get-Content build/packages/CharlandCustomizations-0.3.0.zip.sha256

# Verify signatures after extraction
Expand-Archive build/packages/CharlandCustomizations-0.3.0.zip -DestinationPath temp/
Get-ChildItem temp/0.3.0/ -Include *.ps1,*.psm1,*.psd1 -Recurse | ForEach-Object {
    $sig = Get-AuthenticodeSignature $_.FullName
    [PSCustomObject]@{
        File   = $_.Name
        Status = $sig.Status
        Signer = $sig.SignerCertificate.Subject
    }
} | Format-Table
```

### Consumer Installation

#### From PowerShell Gallery

```powershell
Install-PSResource CharlandCustomizations -Repository PSGallery -Scope CurrentUser
Import-Module CharlandCustomizations
```

#### From Package File

```powershell
# 1. Verify hash
Get-FileHash CharlandCustomizations-0.3.0.zip -Algorithm SHA256
Get-Content CharlandCustomizations-0.3.0.zip.sha256

# 2. Extract and install
Expand-Archive CharlandCustomizations-0.3.0.zip -DestinationPath .
Copy-Item -Recurse 0.3.0 $HOME/Documents/PowerShell/Modules/CharlandCustomizations/

# 3. Import and verify
Import-Module CharlandCustomizations
Get-Command -Module CharlandCustomizations
```
