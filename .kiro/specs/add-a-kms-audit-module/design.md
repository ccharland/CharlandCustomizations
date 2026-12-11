# Design Document

## Overview

Add a nested module `Public/AWS/KMS/KMS-Customizations.psm1` with two exported audit
functions, plus one private helper in `Private/`. Everything is read-only.

| Piece | Kind | File |
|-------|------|------|
| `Find-CHARKMSKeyResource` | Exported | `src/CharlandCustomizations/Public/AWS/KMS/KMS-Customizations.psm1` |
| `Find-CHARKMSKeyPolicyDeletedPrincipal` | Exported | same file |
| `Test-CHARConfigRecordedPrincipal` | Private, reusable | `src/CharlandCustomizations/Private/Test-CHARConfigRecordedPrincipal.ps1` |
| Per-service scanners (`Get-KMSUsageS3` etc.) | Private to the nested module, not exported | same `.psm1` |

Modelled on `IAM-Customizations.psm1` (nested module, dot-sources its helpers, `begin`/`process`
layout) and `Config-Operations.psm1` (Config cmdlets, `Test-CHARAWSCmdlet`).

The "last used" report is deferred. No CloudTrail code is added.

## Module loading

The nested module has its own scope, so it dot-sources what it needs, as the IAM module does:

```powershell
. "$PSScriptRoot/../../../Private/New-AWSParamSplat.ps1"
. "$PSScriptRoot/../../../Private/Test-CHARConfigRecordedPrincipal.ps1"
. "$PSScriptRoot/../../Test-CHARAWSCmdlet.ps1"
```

The last path matches `Config-Operations.psm1` (`Public/AWS/<Domain>/` to `Public/`).

The module ends with:

```powershell
Export-ModuleMember -Function @(
    'Find-CHARKMSKeyPolicyDeletedPrincipal',
    'Find-CHARKMSKeyResource'
)
```

The manifest gets `'Public/AWS/KMS/KMS-Customizations.psm1'` in `NestedModules` (sorted, between
`IAM` and `Lambda`) and both names in `FunctionsToExport` (sorted).

The private helper is dot-sourced, not exported. A future audit function in another nested
module dot-sources the same file.

## Function 1: `Find-CHARKMSKeyResource`

### Parameters

| Name | Type | Notes |
|------|------|-------|
| `KeyArn` | `[string]`, mandatory | `ValidatePattern('^arn:aws[a-z-]*:kms:[a-z0-9-]+:\d{12}:key/[0-9a-f-]{36}$')`. Multi-Region keys (`mrk-...`) are also accepted by a second alternative in the pattern. |
| `ServiceFilter` | `[string[]]` | `ValidateSet` of the service names below. Singular name, because it is a standard filter name; it takes several values. Default: all. |
| AWS common set | 8 params | `Region`, `ProfileName`, `AccessKey`, `SecretKey`, `SessionToken`, `Credential`, `ProfileLocation`, `EndpointUrl` |

`[CmdletBinding()]` only. The function reads and does not change state, so no `ShouldProcess`.

### Flow

1. `begin`: parse `KeyArn` into partition, Region, account, key ID. If `-Region` is bound and differs
   from the ARN Region, throw an error naming both. Otherwise set `Region` in the bound parameters
   so `New-AWSParamSplat` carries the key's Region. Run `Test-CHARAWSCmdlet` once per service
   module used by the selected services (one representative cmdlet each). Build `$awsParams`.
2. `process`: resolve the key's aliases with `Get-KMSAliasList -KeyId <id>`. Build a match set:
   `{ KeyArn, KeyId, alias names (alias/x) }`.
3. For each selected service, call its scanner inside `try/catch`. A scanner returns raw
   `(ResourceId, ResourceArn, ResourceType, KeyReference)` rows. A failure writes a warning
   (`Service`, error) and adds the service to a `$skippedServices` list.
4. A row is emitted when its `KeyReference` is in the match set (case-insensitive). Match on the
   full ARN, the bare key ID, or an alias name or alias ARN.
5. `end`: if any service was skipped, write one summary warning listing them. Results stay on the
   pipeline as they are found, so the summary is a warning and not an extra output object.

Requirement 1.8 says "report the skipped service in the output summary". The design meets it with
the closing warning, because adding a non-resource object to the pipeline would break
`| Where-Object` and `| Export-Csv` use.

### Service scanners

Each scanner reads resource-level configuration only (requirement 1.5). The table gives the
cmdlet used and the field compared.

| Service name | Cmdlets (AWS.Tools module) | Field compared |
|--------------|-----------------------------|----------------|
| `S3` | `Get-S3Bucket`, `Get-S3BucketLocation`, `Get-S3BucketEncryption` (AWS.Tools.S3) | `ServerSideEncryptionConfiguration` rule `KMSMasterKeyID`. Buckets outside the key's Region are skipped after the location check. |
| `EBS` | `Get-EC2Volume` (AWS.Tools.EC2) | `KmsKeyId` |
| `RDS` | `Get-RDSDBInstance`, `Get-RDSDBCluster` (AWS.Tools.RDS) | `KmsKeyId` |
| `DynamoDB` | `Get-DDBTableList`, `Get-DDBTable` (AWS.Tools.DynamoDBv2) | `SSEDescription.KMSMasterKeyArn` |
| `SQS` | `Get-SQSQueue`, `Get-SQSQueueAttribute -AttributeName KmsMasterKeyId` (AWS.Tools.SQS) | `KmsMasterKeyId` |
| `SNS` | `Get-SNSTopic`, `Get-SNSTopicAttribute` (AWS.Tools.SimpleNotificationService) | `KmsMasterKeyId` |
| `SecretsManager` | `Get-SECSecretList` (AWS.Tools.SecretsManager) | `KmsKeyId` |
| `Lambda` | `Get-LMFunctionList` (AWS.Tools.Lambda) | `KMSKeyArn` (environment variable key) |
| `CloudWatchLogs` | `Get-CWLLogGroup` (AWS.Tools.CloudWatchLogs) | `KmsKeyId` |
| `EFS` | `Get-EFSFileSystem` (AWS.Tools.ElasticFileSystem) | `KmsKeyId` |

Notes that drive the code:

- The aws `Get-*` list cmdlets page automatically in AWS Tools for PowerShell; the scanners do not hand-roll paging.
- `Get-S3BucketEncryption` throws `ServerSideEncryptionConfigurationNotFoundError` for a bucket with no explicit rule. The scanner catches that one error code and treats it as "no key". Any other error goes to the warning path.
- A bucket with SSE-S3 (AES256) has no `KMSMasterKeyID` and is not a match.
- `Get-S3Bucket` lists all buckets in the account. Per-bucket location calls cost one request each. This is the slowest scanner. Users can drop it with `-ServiceFilter`.
- Each scanner is a private function that takes the `$awsParams` hashtable and returns plain rows. This keeps them testable with one mock per cmdlet.

### Output

`[PSCustomObject]` with `PSTypeName = 'AWS.KMS.KeyResource'`:
`KeyArn`, `Service`, `ResourceType` (for example `AWS::S3::Bucket`), `ResourceId`, `ResourceArn`, `Region`.

When a resource has no ARN field (EBS, EFS, Lambda return one; S3, SQS need building), the scanner
builds it from partition, Region, and account taken from the key ARN. S3 ARNs have no Region or account.

## Function 2: `Find-CHARKMSKeyPolicyDeletedPrincipal`

### Parameters

| Name | Type | Notes |
|------|------|-------|
| `KeyArn` | `[string]` | Optional. Same pattern as above. When omitted, all customer-managed keys in the Region are checked. |
| `ConfigRegion` | `[string]` | Region whose Config recorder records IAM. Default: the effective `Region`. |
| AWS common set | 8 params | As above |

### Why `ConfigRegion` exists

IAM is global. AWS Config records IAM users and roles only in Regions where
"include global resource types" is on (a home Region, normally). A key in `eu-west-1` may need
IAM answers from `us-east-1`. Without this parameter the helper would return `NotRecorded` for
every principal in that case.

### Flow

1. `begin`: `Test-CHARAWSCmdlet` for `Get-KMSKeyList` and `Get-CFGConfigurationRecorder`. Build
   `$awsParams`. Create a `$cache` hashtable that lives for the whole invocation and is passed to the helper.
2. `process`: choose keys. With `-KeyArn`, use that key. Otherwise `Get-KMSKeyList`, then
   `Get-KMSKey` per key and keep `KeyManager -eq 'CUSTOMER'` and `KeyState` not `PendingDeletion`.
   Aliases come from one `Get-KMSAliasList` call, grouped by `TargetKeyId`.
3. For each key: `Get-KMSKeyPolicy -KeyId <id> -PolicyName default`. On failure, warn and continue.
4. `ConvertFrom-Json` the policy. For each statement (index `i`), collect `Principal.AWS` values.
   `Principal` may be `"*"`, a string, or an object with `AWS`, `Service`, `Federated`. `AWS` may be a string or an array.
5. Classify each value:

   | Value | Action |
   |-------|--------|
   | `*`, account root ARN, 12-digit ID, service or federated principal | Ignore |
   | Matches unique-ID regex `^(AIDA|AROA|AGPA|AIPA|ASCA|APKA)[A-Z0-9]{16,}$` | Emit `Deleted`, `Confirmed`, no lookup |
   | `arn:<p>:iam::<acct>:user/...` or `role/...` in another account | Skip, `Write-Verbose` |
   | `arn:<p>:iam::<acct>:user/...` or `role/...` in this account | Call the helper |
   | Anything else (for example `:group/`, assumed-role session ARNs) | Ignore with `Write-Verbose` |

   The caller's account comes from the `KeyArn` account field (or from `Get-STSCallerIdentity` when no key ARN was given, called once in `begin`; `Test-CHARAWSCmdlet` also checks `Get-STSCallerIdentity`).
6. Emit when the helper returns `Deleted` (`Confirmed`) or `NotRecorded` (`Unconfirmed`). `Active` is dropped.
7. The recorder warning (below) is raised by the helper. The function does not duplicate it.

### Output

`PSTypeName = 'AWS.KMS.KeyPolicyDeletedPrincipal'`: `KeyArn`, `KeyAlias`, `Statement`
(Sid or `Statement[i]`), `Principal`, `RecorderStatus`, `Confidence`.

## Private helper: `Test-CHARConfigRecordedPrincipal`

File: `src/CharlandCustomizations/Private/Test-CHARConfigRecordedPrincipal.ps1`. One function, name equals file name.
No `CHAR`-prefixed public contract is implied: private functions in this repo are not exported (ADR-001, Neutral).
The `CHAR` name is kept for consistency with `Resolve-CHARPrincipalArn` in `IAMPrivateFunctions.ps1`.

### Signature

```powershell
function Test-CHARConfigRecordedPrincipal {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string]$PrincipalArn,
        [Parameter()] [hashtable]$Cache,      # caller-owned; the helper reads and writes it
        # AWS common set (8)
    )
}
```

Returns the string `Active`, `Deleted`, or `NotRecorded`. A caller-owned `$Cache` hashtable is used
instead of module-level state, so the cache dies with the caller's invocation (requirement 3.7) and
no state leaks between runs.

### Algorithm

1. Parse the ARN. Type from `:user/` or `:role/` maps to `AWS::IAM::User` or `AWS::IAM::Role`. Name is the last path segment (Config's `resourceName` has no path). Other types throw an argument error.
2. Cache key: the full ARN. A hit returns at once.
3. Recorder check, once per invocation (cached under key `__recorder`):
   - `Get-CFGConfigurationRecorder` and `Get-CFGConfigurationRecorderStatus`.
   - Usable when a recorder exists, `Recording` is true, and either `RecordingGroup.AllSupported` is true (with `IncludeGlobalResourceTypes`), or `ResourceTypes` contains the target type.
   - If not usable: `Write-Warning` once ("Config recorder in <Region> is off or does not record <type>; results are unconfirmed"), cache `Unusable`, return `NotRecorded` for every principal. No throw.
4. Lookup: `Get-CFGDiscoveredResource -ResourceType <type> -ResourceName <name> -IncludeDeletedResource $true @awsParams`.
   - Any result with no `ResourceDeletionTime`: `Active`.
   - Results exist and all have a deletion time: `Deleted`.
   - No results: `NotRecorded`.
5. Store in the cache and return.

Why `Get-CFGDiscoveredResource` and not `Get-CFGResourceConfigHistory`: Config's resource ID for an IAM
role or user is the unique ID (`AROA...`), not the name. The principal in a policy is a name-based ARN, so
the history call cannot be made directly. `ListDiscoveredResources` accepts a name filter and can include
deleted resources. Requirement 3 text is adjusted to match (no configuration-item status check).

### The never-recorded gap

`NotRecorded` has three real causes: the principal was deleted before recording began, it was never
recorded, or the recorder is off or misconfigured. The helper cannot tell them apart. Only `Deleted`
is a positive deletion. This text appears:

- In both functions' `.DESCRIPTION` and `.NOTES`.
- In the helper's `.DESCRIPTION`.
- In `docs/KMS-Customizations.md`, with the mitigation: turn recording on for IAM users and roles
  (and for global resource types in the home Region) before relying on the result.
- In the output: `Confidence = 'Unconfirmed'` on every `NotRecorded` row.

A deleted-then-recreated name returns `Active`. This is a known false negative and is stated in the docs.

## Error handling

| Case | Behaviour |
|------|-----------|
| Bad `KeyArn` | Parameter-validation error, no AWS call |
| `-Region` differs from the key ARN Region | Terminating error naming both |
| One service scan fails (Function 1) | Warning, continue, closing summary warning |
| Key policy unreadable (Function 2) | Warning with key ID, continue |
| Config recorder off or not recording IAM | One warning, helper returns `NotRecorded`, continue |
| `ServerSideEncryptionConfigurationNotFoundError` | Treated as "no key" for that bucket |
| Missing AWS Tools module | `Test-CHARAWSCmdlet` error, before any AWS call |

Errors are raised through `Write-Error`/`throw` or `Write-Warning` with the service or key named. No silent failure.

## IAM permissions (read-only)

Documented in the module doc, so operators can grant the least set:
`kms:ListKeys`, `kms:DescribeKey`, `kms:ListAliases`, `kms:GetKeyPolicy`,
`config:DescribeConfigurationRecorders`, `config:DescribeConfigurationRecorderStatus`,
`config:ListDiscoveredResources`, `sts:GetCallerIdentity`, plus the list and describe calls for each scanned service
(`s3:ListAllMyBuckets`, `s3:GetBucketLocation`, `s3:GetEncryptionConfiguration`, `ec2:DescribeVolumes`,
`rds:DescribeDBInstances`, `rds:DescribeDBClusters`, `dynamodb:ListTables`, `dynamodb:DescribeTable`,
`sqs:ListQueues`, `sqs:GetQueueAttributes`, `sns:ListTopics`, `sns:GetTopicAttributes`,
`secretsmanager:ListSecrets`, `lambda:ListFunctions`, `logs:DescribeLogGroups`, `elasticfilesystem:DescribeFileSystems`).

## Testing

Pester v5. All AWS cmdlets are mocked. Test files:

| File | Covers |
|------|--------|
| `tests/src/Private/Test-CHARConfigRecordedPrincipal.Tests.ps1` | Active, Deleted, NotRecorded; deleted-and-recreated name; user vs role mapping; path in ARN; cache hit makes one Config call; recorder off warns once and returns `NotRecorded`; unsupported principal type throws |
| `tests/src/Public/AWS/KMS/KMS-Customizations/Find-CHARKMSKeyResource.Tests.ps1` | Each scanner matches by ARN, key ID, alias; non-matching and SSE-S3 rows dropped; S3 not-found-config error handled; one service failing warns and the rest continue; `-ServiceFilter` limits calls; Region mismatch error; bad ARN rejected; empty result; no object-level cmdlets are called (`Should -Invoke -Times 0` on `Get-S3Object`, `Receive-SQSMessage`, `Get-DDBItem`) |
| `tests/src/Public/AWS/KMS/KMS-Customizations/Find-CHARKMSKeyPolicyDeletedPrincipal.Tests.ps1` | Principal string and array forms; `*`, root, service, federated ignored; unique ID is `Confirmed` with no helper call; cross-account skipped; `Deleted` and `NotRecorded` reported, `Active` dropped; unreadable policy warns; all keys path filters AWS-managed and pending-deletion keys; `ConfigRegion` passed to the helper |
| `tests/src/Public/AWS/KMS/KMS-Customizations/KMS-Customizations.Module.Tests.ps1` | Exports exactly the two functions; helper not exported; each has the eight AWS parameters; help sections present |

The existing `tests/src/CharlandCustomizations.psd1.Tests.ps1` and `Help/HelpDiscoverability` tests cover the manifest and help gates.

## Documentation and housekeeping

- New `docs/KMS-Customizations.md` (usage, permissions, the gap, deferred last-used).
- Update `docs/QUICK-REFERENCE.md`, `docs/TEST-PLAN.md`, `docs/CHANGELOG.md`.
- New `README.md` in `src/CharlandCustomizations/Public/AWS/KMS/` and `tests/src/Public/AWS/KMS/`; update `src/CharlandCustomizations/Private/` README if present.
- Manifest version bump through `Scripts/Build-Module.ps1 -BumpVersion Minor`.
- Signed files: if an edited file carries a signature block, strip it first with `./.vscode/Remove-SignatureBlock.ps1 <path>`.
- Checks before finishing: `./Scripts/Test-ManifestCompliance.ps1`, `./Scripts/Test-CodeQuality.ps1`, `Invoke-Pester -Path ./tests`.

## Decisions recorded

| Decision | Choice | Alternative rejected |
|----------|--------|----------------------|
| Usage discovery | Per-service API calls over a fixed list | Config advanced query: sees only recorded resources and needs per-type field paths |
| Last used | Not in v1 | Stub that throws: puts an unfinished command in the public API |
| Config lookup call | `Get-CFGDiscoveredResource` by name | `Get-CFGResourceConfigHistory`: needs the unique ID, which the policy ARN lacks |
| Cache | Caller-owned hashtable | Module-level cache: leaks across runs |
| Recorder off | Warn once, continue | Terminate: user chose a non-terminating warning |
| Skipped service report | Closing warning | Extra summary object: breaks pipeline use |
| Naming | Singular nouns | Plural names |
