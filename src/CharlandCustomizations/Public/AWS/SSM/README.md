# SSM

AWS Systems Manager (SSM) functions for CharlandCustomizations.

## Files

| File | Description |
|------|-------------|
| `SSM-Customizations.psm1` | Nested module. Exports `Copy-CHARSSMDocument`, which copies SSM documents (by name or wildcard, one version or all versions) between accounts and regions. Private helpers live in `../../../Private/SSMPrivateFunctions.ps1`: they read the source, write the destination, and copy tags and sharing permissions. |

## Prerequisites

- PowerShell 7 or later.
- AWS Tools for PowerShell with the `SimpleSystemsManagement` and `SecurityToken` cmdlets.
- Two AWS CLI/SDK profiles: one for the source account and one for the destination account.

## Usage

```powershell
Copy-CHARSSMDocument -DocumentName 'Team-*' -DocumentVersion All -Force -IncludeTag `
    -SourceProfile 'dev' -SourceRegion 'us-east-1' `
    -DestinationProfile 'prod' -DestinationRegion 'us-west-2' -WhatIf
```

Remove `-WhatIf` to perform the copy. See `Get-Help Copy-CHARSSMDocument -Full`.
