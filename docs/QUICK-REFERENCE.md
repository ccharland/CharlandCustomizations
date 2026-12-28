# Quick Reference

## Common Commands

### AWS Authentication

```powershell
# Get MFA session
$creds = Get-CHARAWSMFASession -TokenCode 123456
Set-AWSCredential -Credential $creds

# Set profile with MFA
Set-CHARAWSProfileWithMFA -ProfileName myprofile -TokenCode 123456

# Export to environment variables
Set-CHARAWSEnv

# Assume a role
Use-CHARAssumedRole -Role "MyRoleName"
```

### CloudFormation

```powershell
# Create a stack working directory from a template body
New-CHARCFNStackDirectory -StackName "MyStack" -TemplateBody (Get-Content ./template.yaml -Raw)

# Validate a stack directory
Test-CHARCFNStackFromDirectory -StackName "MyStack"

# Create a stack from a directory containing template.template, parameters.json, tags.json, and capabilities.json
New-CHARCFNStackFromDirectory -StackName "MyStack"

# Create a change set from a stack directory
Update-CHARCFNStackFromDirectory -StackName "MyStack"

# Create and execute the change set
Update-CHARCFNStackFromDirectory -StackName "MyStack" -ExecuteChangeSet

# Export an existing stack to an account/region/stack directory
Out-CHARCFNStackInfo -StackName "MyStack" -RootPath ./accounts

# Find stacks with errors
Find-CHARCFNStackError

# Find errors in specific stack tree
Find-CHARCFNStackError -RootStackName "MyStack"

# Detect drift on all stacks
Get-CFNStack | Start-CHARMultiStackDriftDetection

# List drifted resources
Get-CHARAWSAccountListOfDriftedResource
```

### AWS Account Audit

```powershell
# Show security groups and associated resources
Get-CHAREC2SGInUse -Region us-east-1

# Report unattached and attached EBS volumes
Get-CHAREC2VolumeReport

# Report snapshots owned by the account
Get-CHAREC2SnapshotReport

# Check required EC2 resource tags
Get-CHAREC2KeyTagNameStatus -TagKey "Name"

# Export account supporting information
Out-CHARAWSSupportingInfo -Region us-east-1 -RootPath ./accounts

# Export VPC/networking inventory
Out-CHARAWSNetworkingComponent -Region us-east-1 -RootPath ./accounts
```

### Account Management

```powershell
# List accounts from profiles
Get-CHARAccountListFromProfile

# Clean up expired credentials
Remove-CHARExpiredAWSProfile

# Quick resource scan by region
Get-CHARAWSObjectCount
Get-CHARAWSObjectCount -Region us-east-1
```

### S3

```powershell
# Preview emptying a versioned bucket
Clear-CHARS3Bucket -BucketName "my-bucket" -Region us-east-1 -WhatIf

# Empty a bucket after typed confirmation
Clear-CHARS3Bucket -BucketName "my-bucket" -Region us-east-1

# Empty and delete the bucket
Clear-CHARS3Bucket -BucketName "my-bucket" -Region us-east-1 -DeleteBucket
```

### Account Guard (block destructive operations outside development)

```powershell
# Classify an account (Production, Development, or Sandbox). Use '*' for every region.
Set-CHARAccountGuardEntry -AccountId 123456789012 -Region '*' -Type Production
Set-CHARAccountGuardEntry -AccountId 123456789012 -Region us-west-2 -Type Development

# List or remove entries. -Reload re-reads the file after an outside edit.
Get-CHARAccountGuardEntry -Reload
Remove-CHARAccountGuardEntry -AccountId 123456789012 -Region us-west-2

# Put the guard before a destructive command in a script. It throws CHARAccountGuard.Blocked.
$ErrorActionPreference = 'Stop'
Assert-CHARDestructiveOperationAllowed -Operation 'Delete test stacks' -ProfileName team-dev

# Allow one blocked call for 30 minutes without changing the registry (interactive only)
Grant-CHARAccountGuardOverride -AccountId 123456789012 -Region us-east-1 -Count 1 -ExpiresInMinutes 30 -Reason 'Remove old stack'
Get-CHARAccountGuardOverride
Revoke-CHARAccountGuardOverride -AccountId 123456789012 -Region us-east-1
Clear-CHARAccountGuardOverride
```

The registry is stored in `~/.charlandcustomizations/account-guard.json` (override with `CHAR_ACCOUNTGUARD_PATH`) and is loaded once when the module is imported.

### SSM Documents

```powershell
# Preview copying one SSM document to another account and region
Copy-CHARSSMDocument -DocumentName 'MyDoc' -SourceProfile dev -SourceRegion us-east-1 `
    -DestinationProfile prod -DestinationRegion us-west-2 -WhatIf

# Copy every owned document whose name starts with Team-, all versions, with tags
# (-Force adds a version when the document already exists in the destination)
Copy-CHARSSMDocument -DocumentName 'Team-*' -DocumentVersion All -Force -IncludeTag `
    -SourceProfile dev -SourceRegion us-east-1 -DestinationProfile prod -DestinationRegion us-west-2

# Copy a specific version under a new name
Copy-CHARSSMDocument -DocumentName 'MyDoc' -DocumentVersion 3 -NewDocumentName 'MyDoc-v3' `
    -SourceProfile dev -SourceRegion us-east-1 -DestinationProfile prod -DestinationRegion us-east-1
```

### ACM Certificate Management

```powershell
# Import a PFX file into ACM
Import-CHARPfxCertificateToACM -PfxPath ./cert.pfx -Region us-east-1

# Replace an existing ACM certificate with a renewed PFX
# (fails if DNS names differ from the existing certificate; add -Force to override)
Update-CHARPfxCertificateInACM -PfxPath ./renewed.pfx -CertificateArn arn:aws:acm:us-east-1:123456789012:certificate/... -Region us-east-1

# Export PFX to PEM files (cert, key, chain)
Export-CHARPfxCertificatePem -PfxPath ./cert.pfx -OutputPath ./pem-output

# Inspect a local PFX file
Test-CHARPfxCertificate -PfxPath ./cert.pfx

# Check an ACM certificate's status and expiration
Test-CHARACMCertificate -CertificateArn arn:aws:acm:us-east-1:123456789012:certificate/... -Region us-east-1

# List all ACM certificates in a region
Get-CHARACMCertificateInventory -Region us-east-1
```

### IAM and EC2 Auditing

```powershell
# Audit the permissions of an IAM principal, optionally filtered by action
Get-CHARPrincipalPermission -PrincipalArn arn:aws:iam::123456789012:role/my-role -Action 's3:*' -Region us-east-1

# Find running processes by name on EC2 instances (via SSM)
Find-CHAREC2Process -InstanceId i-0123456789abcdef0 -LinuxProcess nginx -Region us-east-1

# Report instances that are NOT running the given processes
Find-CHAREC2MissingProcess -InstanceId i-0123456789abcdef0 -LinuxProcess nginx -Region us-east-1
```

### KMS Auditing

```powershell
# List resources (S3, EBS, RDS, DynamoDB, SQS, SNS, Secrets Manager, Lambda, Logs, EFS) that use a key
Find-CHARKMSKeyResource -KeyArn arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab

# Find key policies that name deleted IAM principals (needs the AWS Config recorder for IAM)
Find-CHARKMSKeyPolicyDeletedPrincipal -Region us-east-1 -ConfigRegion us-east-1
```

See [KMS-Customizations.md](KMS-Customizations.md) for the Config gap and required permissions.

### IP and Utility Helpers

```powershell
# Resolve an IP address to its AWS region
Get-CHARAWSRegionFromIp -IpAddress 52.94.76.1

# Check if an AWS Tools cmdlet is available, and install if missing
Test-CHARAWSCmdlet -Name Get-ACMCertificate

# Preflight one representative cmdlet from each required service module
'Get-EC2Instance', 'Get-S3Bucket' | Test-CHARAWSCmdlet
```

### Git Utilities

```powershell
# Validate commit signatures
Test-CHARCommitSignature

# Check last 10 commits
Test-CHARCommitSignature -Count 10

# Install the pre-commit path policy hook
Install-CHARGitHook -Force
```

## Module Management

```powershell
# Import module
Import-Module CharlandCustomizations

# Reload module
Remove-Module CharlandCustomizations
Import-Module CharlandCustomizations -Force

# List all functions
Get-Command -Module CharlandCustomizations

# Get help
Get-Help <FunctionName> -Full
Get-Help Get-CHARAWSMFASession -Examples
```

## Build and Deploy

```powershell
# Build and install
./Scripts/Build-Module.ps1 -Install

# Build without signing (development only)
./Scripts/Build-Module.ps1 -SkipSigning -Install

# Create distribution package (requires signing)
./Scripts/Build-Module.ps1 -Package

# Clean build with package
./Scripts/Build-Module.ps1 -Clean -Package

# Just validate
./Scripts/Build-Module.ps1
```

## File Locations

```
src/CharlandCustomizations/         # Main module source
Scripts/                            # Build and deployment scripts
tests/                              # Pester tests
docs/                               # Documentation
build/                              # Build output (gitignored)
.github/workflows/                  # CI/CD workflows
.githooks/                          # Local git hooks
```

## Environment Variables

```powershell
# AWS credentials (set by Set-CHARAWSEnv)
$env:AWS_ACCESS_KEY_ID
$env:AWS_SECRET_ACCESS_KEY
$env:AWS_SESSION_TOKEN
$env:AWS_DEFAULT_REGION

# PowerShell paths
$PROFILE                            # Current profile path
$HOME/Documents/PowerShell/Modules  # User modules
```

## Useful Aliases

Add to your profile for quick access:

```powershell
# AWS shortcuts
Set-Alias -Name mfa -Value Get-CHARAWSMFASession
Set-Alias -Name awsenv -Value Set-CHARAWSEnv

# Module shortcuts
Set-Alias -Name reload-module -Value {
    Remove-Module CharlandCustomizations
    Import-Module CharlandCustomizations -Force
}
```
