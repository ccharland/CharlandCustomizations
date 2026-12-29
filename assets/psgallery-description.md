# CharlandCustomizations

**Run any script block across many AWS accounts and regions in one call with Invoke-CHARScriptMultiRegionProfile. Troubleshoot CloudFormation stack failures, find IAM policies that reference deleted principals, audit EC2 security groups and inventory ACM certificates. Requires PowerShell 7.6 or later.** Missing AWS.Tools modules are installed on demand, and commands accept near-miss input and sensible defaults, so you can run useful commands on your first try.

## Features

### CloudFormation
- `Find-CHARCFNStackError` — pinpoint stack deployment failures with detailed error messages
- `New-CHARCFNStackFromDirectory` / `Update-CHARCFNStackFromDirectory` — deploy stacks from organized directory structures
- `Start-CHARMultiStackDriftDetection` — detect drift across multiple stacks
- `Get-CHARAWSAccountListOfDriftedResource` — report CloudFormation resource drift for one AWS account and region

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

### EC2 Operations
- `Find-CHAROpenSecurityGroup` — audit security groups for overly permissive rules
- `Find-CHAREC2Process` / `Find-CHAREC2MissingProcess` — discover running processes across instances via SSM
- `Get-CHAREC2SnapshotReport` / `Get-CHAREC2VolumeReport` — storage inventory
- `Get-CHARAllEC2Patch` — patch compliance reporting

### Beginner-Friendly Helpers
- `Test-CHARAWSCmdlet` — check for a cmdlet's `AWS.Tools.*` module and install the version matching `AWS.Tools.Common`
- `Test-CHARConfigResourceType` — normalize resource type names (`aws::ec2::instance` becomes `AWS::EC2::Instance`)
- `Get-CHAREC2SGInUse` — find security groups in use, with no arguments required

### Multi-Account & Credential Management
- `Set-CHARAWSEnv` — configure AWS environment with SSO profiles
- `Update-CHARSSOCredentialList` — refresh SSO credentials across profiles
- `Get-CHARAccountListFromProfile` — enumerate accounts from profiles
- `Invoke-CHARScriptMultiRegionProfile` — run scripts across regions and accounts

### S3 Utilities
- `Clear-CHARS3Bucket` — safely empty buckets
- `Get-CHARAWSObjectCount` — report regional counts of S3 buckets, CloudFormation stacks, VPCs, EC2 instances, and Lambda functions

### Lambda
- `Get-CHARDeprecatedLMFunctionList` — find functions using deprecated runtimes

## Quick Start

```powershell
# Install
Install-Module CharlandCustomizations -Scope CurrentUser

# Import and use (first import prompts to install AWS.Tools.Common if missing)
Import-Module CharlandCustomizations
Set-AWSCredential -ProfileName my-sso-profile
Set-CHARAWSEnv

# Read-only: describes stacks and resources, changes nothing
Find-CHARCFNStackError -RootStackName my-failed-stack -ProfileName my-sso-profile -Region us-east-1
```

## Requirements

- PowerShell 7.6 or later (PowerShell Core). Windows PowerShell 5.1 and Windows 7 and earlier are not supported.
- AWS credentials configured (SSO, profiles, or environment variables)
- `AWS.Tools.Common`, which the module offers to install on import. Set `CHAR_AUTO_INSTALL_AWS_TOOLS=true` to skip the prompt.

## Links

- **GitHub**: [ccharland/CharlandCustomizations](https://github.com/ccharland/CharlandCustomizations)
- **Changelog**: [CHANGELOG.md](https://github.com/ccharland/CharlandCustomizations/blob/main/docs/CHANGELOG.md)
- **Design rationale**: [ADR-009: Newcomer-friendly design choices](https://github.com/ccharland/CharlandCustomizations/blob/main/docs/architecture-decisions/009-newcomer-friendly-design-choices.md)
- **License**: [Apache License 2.0](https://github.com/ccharland/CharlandCustomizations/blob/main/LICENSE)
