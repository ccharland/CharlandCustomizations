# Installation Guide

## Prerequisites

- PowerShell 7.6 or later (Core edition). Windows PowerShell 5.1 is not supported.
- One of the following AWS PowerShell modules:
  - `AWS.Tools.Common` (recommended - modular)
  - `AWSPowerShell.NetCore` (monolithic)
  - `AWSPowerShell` (legacy)

## Supported platforms

The module manifest sets `PowerShellVersion = '7.6'` and `CompatiblePSEditions = 'Core'`. `Import-Module` fails with a minimum-version error on PowerShell 7.5 and earlier, and on Windows PowerShell 5.1.

- Supported: PowerShell 7.6 or later on Windows, Linux and macOS.
- Not supported: Windows 7 and earlier, and Windows PowerShell 5.1 (Desktop edition).

Check your version with:

```powershell
pwsh --version
$PSVersionTable.PSVersion
```

### AWS CloudShell

CloudShell ships its own PowerShell version, which can lag the current release. Before relying on the module there, run this in a CloudShell PowerShell session:

```powershell
pwsh --version
Import-Module CharlandCustomizations -ErrorAction Stop
```

If the version is below 7.6, the import fails with the minimum-version error and the module cannot be used in that CloudShell session until AWS updates it.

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
