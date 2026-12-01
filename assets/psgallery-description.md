# CharlandCustomizations

**AWS operations toolkit for PowerShell 7** — troubleshoot CloudFormation stack failures, audit IAM policies for deleted principals, manage ACM certificates, detect Config drift, inventory EC2/S3/Lambda resources, and automate multi-account/multi-region workflows.

## Features

### CloudFormation
- `Find-CHARCFNStackError` — pinpoint stack deployment failures with detailed error messages
- `New-CHARCFNStackFromDirectory` / `Update-CHARCFNStackFromDirectory` — deploy stacks from organized directory structures
- `Start-CHARMultiStackDriftDetection` — detect drift across multiple stacks

### IAM Policy Auditing
- `Find-CHARDeletedPrincipalPolicy` — detect deleted principals in customer-managed policies
- `Find-CHARDeletedPrincipalRole` — detect deleted principals in role trust policies
- `Search-CHARPolicyStatement` — search policy documents for arbitrary text
- `Get-CHARPrincipalPermission` — audit permissions of any IAM principal

### ACM Certificate Management
- `Get-CHARACMCertificateInventory` — inventory all certificates with expiration tracking
- `Test-CHARACMCertificate` — validate certificate configurations
- `Import-CHARPfxCertificateToACM` / `Update-CHARPfxCertificateInACM` — import and update certificates safely

### AWS Config & Compliance
- `Get-CHARConfigNonCompliantResource` — query non-compliant resources
- `Get-CHARConfigResourceComplianceReport` — generate compliance reports
- `Get-CHARAWSAccountListOfDriftedResource` — find drift across accounts

### EC2 Operations
- `Find-CHAROpenSecurityGroup` — audit security groups for overly permissive rules
- `Find-CHAREC2Process` / `Find-CHAREC2MissingProcess` — discover running processes across instances via SSM
- `Get-CHAREC2SnapshotReport` / `Get-CHAREC2VolumeReport` — storage inventory
- `Get-CHARAllEC2Patch` — patch compliance reporting

### Multi-Account & Credential Management
- `Set-CHARAWSEnv` — configure AWS environment with SSO profiles
- `Update-CHARSSOCredentialList` — refresh SSO credentials across profiles
- `Get-CHARAccountListFromProfile` — enumerate accounts from profiles
- `Invoke-CHARScriptMultiRegionProfile` — run scripts across regions and accounts

### S3 Utilities
- `Clear-CHARS3Bucket` — safely empty buckets
- `Get-CHARAWSObjectCount` — count objects across buckets

### Lambda
- `Get-CHARDeprecatedLMFunctionList` — find functions using deprecated runtimes

## Quick Start

```powershell
# Install
Install-Module CharlandCustomizations -Scope CurrentUser

# Import and use
Import-Module CharlandCustomizations
Set-AWSCredential -ProfileName my-sso-profile
Set-CHARAWSEnv
Find-CHARCFNStackError -RootStackName my-failed-stack -ProfileName my-sso-profile
```

## Requirements

- PowerShell 7.2 or later (PSCore)
- AWS credentials configured (SSO, profiles, or environment variables)

## Links

- **GitHub**: [ccharland/CharlandCustomizations](https://github.com/ccharland/CharlandCustomizations)
- **Changelog**: [CHANGELOG.md](https://github.com/ccharland/CharlandCustomizations/blob/main/docs/CHANGELOG.md)
- **License**: [Apache License 2.0](https://github.com/ccharland/CharlandCustomizations/blob/main/LICENSE)
