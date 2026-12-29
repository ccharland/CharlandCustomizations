# Installation Guide

## Prerequisites

- PowerShell 7.2 or later
- One of the following AWS PowerShell modules:
  - `AWS.Tools.Common` (recommended - modular)
  - `AWSPowerShell.NetCore` (monolithic)
  - `AWSPowerShell` (legacy)

### AWS PowerShell module baseline

The minimum supported version is **5.0.0**. Newer versions work. The check is a floor, not a pin.

| Module | Minimum | Used for |
|---|---|---|
| `AWS.Tools.Common` or `AWSPowerShell.NetCore` | 5.0.0 | Always. Checked on import |
| `AWS.Tools.<Service>` (EC2, S3, IAM and so on) | 5.0.0 | Only the functions that call that service. The cmdlet must exist before the first AWS call |

The module does not set `RequiredModules` in its manifest. It accepts either the modular `AWS.Tools.*` set or the monolithic `AWSPowerShell.NetCore`, and `RequiredModules` can only name one of them.

If the installed version is too old, import stops with an error that names the module, the version found and the minimum. Fix it with `Update-AWSToolsModule` (for `AWS.Tools.*`) or `Update-Module AWSPowerShell.NetCore`.

## Quick Install

### Option 1: PowerShell Gallery (Recommended)

```powershell
Install-PSResource CharlandCustomizations -Repository PSGallery -Scope CurrentUser
```

### Option 2: Using Build Script

```powershell
# Clone the repository
git clone https://github.com/ccharland/CharlandCustomizations.git
cd CharlandCustomizations

# Build and install
./Scripts/Build-Module.ps1 -Install
```

This will:
- Create a versioned build in `build/CharlandCustomizations/<version>/`
- Validate the module structure
- Sign files (if you have a code signing certificate)
- Install to `$HOME/Documents/PowerShell/Modules/CharlandCustomizations/<version>`
- Import and verify the module

### Option 3: Manual Installation

```powershell
# Copy module to PowerShell modules directory
Copy-Item -Recurse ./src/CharlandCustomizations $HOME/Documents/PowerShell/Modules/

# Import the module
Import-Module CharlandCustomizations
```

## Command Prefix

All exported functions in this module have a `CHAR` prefix hardcoded into the noun portion of their names. This makes command names explicit and discoverable in source code:

```powershell
# Function names have CHAR inserted after the verb
Find-CHARCFNStackError
Get-CHAREC2SGInUse
Clear-CHARS3Bucket
```

## Verify Installation

```powershell
# Check module is loaded
Get-Module CharlandCustomizations

# List available functions
Get-Command -Module CharlandCustomizations

# Test a function
Get-Help Find-CHARCFNStackError -Full
```

## Auto-Load on Startup

Add to your PowerShell profile (`$PROFILE`):

```powershell
Import-Module CharlandCustomizations
```

## Installing AWS PowerShell Tools

If you don't have AWS PowerShell tools installed:

```powershell
# Install modular AWS Tools (recommended)
Install-Module -Name AWS.Tools.Installer
Install-AWSToolsModule AWS.Tools.Common, AWS.Tools.CloudFormation, AWS.Tools.IdentityManagement, AWS.Tools.S3, AWS.Tools.EC2, AWS.Tools.SecurityToken, AWS.Tools.SimpleSystemsManagement, AWS.Tools.SecretsManager

# OR install monolithic version
Install-Module -Name AWSPowerShell.NetCore
```

## Updating

```powershell
# Pull latest changes
git pull

# Rebuild and reinstall
./Scripts/Build-Module.ps1 -Install
```

## Uninstall

```powershell
# Remove module
Remove-Module CharlandCustomizations
Remove-Item -Recurse $HOME/Documents/PowerShell/Modules/CharlandCustomizations
```

## Troubleshooting

### Module Not Found

Ensure the module path is in `$env:PSModulePath`:

```powershell
$env:PSModulePath -split ';'
```

Should include: `C:\Users\<YourName>\Documents\PowerShell\Modules`

### Import Errors

Check for conflicting AWS module versions:

```powershell
Get-Module -Name AWSPowerShell,AWSPowerShell.NetCore,AWS.Tools.Common -ListAvailable
```

Only one variant should be installed.

### Signature Errors

If you get signature validation errors:

```powershell
# Rebuild with signing
./Scripts/Build-Module.ps1 -Install

# Or skip signing for development
./Scripts/Build-Module.ps1 -SkipSigning -Install
```
