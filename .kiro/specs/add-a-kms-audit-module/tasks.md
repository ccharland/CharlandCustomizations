# Implementation Plan

Branch: `feature/add-a-kms-audit-module`. Commit after each numbered task (signed commits, message starts with a verb).
Do not run live AWS write calls. All tests mock AWS cmdlets. Do not install anything system-wide.
If a file you edit has a signature block, run `./.vscode/Remove-SignatureBlock.ps1 <path>` first.

- [ ] 1. Scaffold the nested module and manifest entries
  - Create `src/CharlandCustomizations/Public/AWS/KMS/KMS-Customizations.psm1` with the file-level help block (`.SYNOPSIS`, `.DESCRIPTION`, `.NOTES` with Kiro attribution and "Created: <month year>"), the three dot-sources from the design, and an `Export-ModuleMember -Function @()` placeholder to be filled in tasks 4 and 5.
  - Create `src/CharlandCustomizations/Public/AWS/KMS/README.md` describing the module.
  - Add `'Public/AWS/KMS/KMS-Customizations.psm1'` to `NestedModules` in `src/CharlandCustomizations/CharlandCustomizations.psd1`, sorted between the IAM and Lambda entries.
  - _Requirements: 6.2, 6.3_

- [ ] 2. Build the private helper `Test-CHARConfigRecordedPrincipal`
  - [ ] 2.1 Write `src/CharlandCustomizations/Private/Test-CHARConfigRecordedPrincipal.ps1`
    - Parameters: `PrincipalArn` (mandatory), `Cache` (`[hashtable]`), the eight AWS common parameters. `[OutputType([string])]`.
    - Map `:user/` and `:role/` to `AWS::IAM::User` and `AWS::IAM::Role`; use the last path segment as the name; throw an argument error for other types.
    - Recorder check once per invocation (cache key `__recorder`): `Get-CFGConfigurationRecorder` plus `Get-CFGConfigurationRecorderStatus`. If off or not recording the type, write one warning, cache the result, return `NotRecorded`, never throw.
    - Lookup with `Get-CFGDiscoveredResource -ResourceType -ResourceName -IncludeDeletedResource $true`: any row without `ResourceDeletionTime` returns `Active`; only deleted rows returns `Deleted`; none returns `NotRecorded`.
    - Cache per full ARN. Call `Test-CHARAWSCmdlet` for `Get-CFGConfigurationRecorder` before the first AWS call. Build `$awsParams` with `New-AWSParamSplat`.
    - Full comment-based help (all required sections) including the never-recorded gap in `.DESCRIPTION`.
    - _Requirements: 3.1-3.9, 4.2_
  - [ ] 2.2 Write `tests/src/Private/Test-CHARConfigRecordedPrincipal.Tests.ps1`
    - Cases: Active; Deleted; NotRecorded; deleted-and-recreated name is Active; user and role type mapping; ARN with a path; cache hit makes one Config call; recorder off warns once across many principals and returns `NotRecorded`; unsupported principal type throws.
    - _Requirements: 3.2-3.7_

- [ ] 3. Checkpoint: run `Invoke-Pester -Path ./tests/src/Private/Test-CHARConfigRecordedPrincipal.Tests.ps1` and `./Scripts/Test-CodeQuality.ps1`. Fix findings. Commit.

- [ ] 4. Implement `Find-CHARKMSKeyResource`
  - [ ] 4.1 Add the private service scanners to `KMS-Customizations.psm1`
    - One function per service from the design table: S3, EBS, RDS, DynamoDB, SQS, SNS, SecretsManager, Lambda, CloudWatchLogs, EFS. Each takes `$awsParams` and returns rows `(ResourceId, ResourceArn, ResourceType, KeyReference)`.
    - Read resource-level configuration only. Never call object, item, message or log-event cmdlets.
    - S3: skip buckets outside the key's Region; treat `ServerSideEncryptionConfigurationNotFoundError` as no key; ignore AES256.
    - Build ARNs for S3 and SQS from the key ARN parts.
    - _Requirements: 1.3-1.5_
  - [ ] 4.2 Add the exported function
    - Parameters: `KeyArn` (mandatory, `ValidatePattern` accepting standard and `mrk-` key ARNs), `ServiceFilter` (`ValidateSet` of the ten names), the eight AWS common parameters. `[CmdletBinding()]`, `[OutputType([PSCustomObject])]`.
    - `begin`: parse the ARN; throw on `-Region` mismatch naming both Regions; set the key Region for `New-AWSParamSplat`; `Test-CHARAWSCmdlet` once per service module used by the selected services; build `$awsParams`.
    - `process`: `Get-KMSAliasList -KeyId` to build the match set (key ARN, key ID, alias names, alias ARNs); run each scanner in `try/catch`; warn and record skipped services; emit `AWS.KMS.KeyResource` objects with `KeyArn`, `Service`, `ResourceType`, `ResourceId`, `ResourceArn`, `Region`.
    - `end`: one summary warning listing skipped services.
    - Full comment-based help (all required sections, Kiro attribution, last-updated month and year, `.LINK`).
    - _Requirements: 1.1-1.13, 6.4, 6.9_
  - [ ] 4.3 Write `tests/src/Public/AWS/KMS/KMS-Customizations/Find-CHARKMSKeyResource.Tests.ps1`
    - Cases: each scanner matches by ARN, key ID and alias; non-matching and SSE-S3 rows dropped; S3 not-found-config handled; one failing service warns and others continue; `-ServiceFilter` limits calls and rejects bad names; Region mismatch error; bad ARN rejected before any AWS call; empty result emits nothing and no error; `Should -Invoke -Times 0` for `Get-S3Object`, `Receive-SQSMessage`, `Get-DDBItem`.
    - _Requirements: 1.1-1.13_
  - Update the `Export-ModuleMember` list and add `'Find-CHARKMSKeyResource'` to `FunctionsToExport` in the manifest (sorted).

- [ ] 5. Implement `Find-CHARKMSKeyPolicyDeletedPrincipal`
  - [ ] 5.1 Add the exported function to `KMS-Customizations.psm1`
    - Parameters: `KeyArn` (optional), `ConfigRegion` (default: effective `Region`), the eight AWS common parameters.
    - `begin`: `Test-CHARAWSCmdlet` for `Get-KMSKeyList`, `Get-CFGConfigurationRecorder`, `Get-STSCallerIdentity`; build `$awsParams`; build the config-Region splat for helper calls; create the per-invocation `$cache`; resolve the caller account.
    - `process`: choose keys (one key, or all `CUSTOMER` keys not `PendingDeletion`); group aliases from one `Get-KMSAliasList`; read each key policy (`default`), warn and continue on failure; parse `Principal.AWS` string or array.
    - Classify each value per the design table: ignore `*`, root, 12-digit IDs, service and federated; unique IDs are `Deleted` and `Confirmed` with no helper call; other-account principals skipped with `Write-Verbose`; same-account user and role ARNs go to the helper; anything else ignored with `Write-Verbose`.
    - Emit `Deleted` (`Confirmed`) and `NotRecorded` (`Unconfirmed`) as `AWS.KMS.KeyPolicyDeletedPrincipal` with `KeyArn`, `KeyAlias`, `Statement`, `Principal`, `RecorderStatus`, `Confidence`. Drop `Active`.
    - Help states the never-recorded gap in `.DESCRIPTION` and `.NOTES`, and meaning of `NotRecorded` and `Confirmed`.
    - _Requirements: 2.1-2.13, 4.1, 4.3, 6.4, 6.9_
  - [ ] 5.2 Write `tests/src/Public/AWS/KMS/KMS-Customizations/Find-CHARKMSKeyPolicyDeletedPrincipal.Tests.ps1`
    - Cases: string and array principal forms; ignored principal kinds; unique ID is `Confirmed` with the helper not invoked; cross-account skipped; `Deleted` and `NotRecorded` reported, `Active` dropped; unreadable policy warns and continues; all-keys path excludes AWS-managed and pending-deletion keys; `ConfigRegion` reaches the helper; recorder-off warning appears once and results are `Unconfirmed`.
    - _Requirements: 2.1-2.13_
  - Update the `Export-ModuleMember` list and add `'Find-CHARKMSKeyPolicyDeletedPrincipal'` to `FunctionsToExport` (sorted).

- [ ] 6. Write the module-level test
  - Create `tests/src/Public/AWS/KMS/KMS-Customizations/KMS-Customizations.Module.Tests.ps1`: exactly two exports, helper not exported, each function has the eight AWS parameters, no last-used or CloudTrail command exists, help sections present.
  - Create `tests/src/Public/AWS/KMS/README.md`.
  - _Requirements: 5.1, 5.2, 6.1, 6.4, 6.5_

- [ ] 7. Checkpoint: run `./Scripts/Test-ManifestCompliance.ps1`, `./Scripts/Test-CodeQuality.ps1` and `Invoke-Pester -Path ./tests`. Fix findings. Commit.

- [ ] 8. Documentation and release prep
  - Create `docs/KMS-Customizations.md`: usage examples, read-only IAM permission list from the design, the never-recorded gap with the mitigation (enable Config recording for IAM users and roles and global resource types), the recreated-name false negative, S3 scan cost, and the deferred "key last used" item.
  - Update `docs/QUICK-REFERENCE.md`, `docs/TEST-PLAN.md`, `docs/CHANGELOG.md`.
  - Update the README in `src/CharlandCustomizations/Private/` if one exists; otherwise note the new helper in `docs/STRUCTURE.md`.
  - Bump the manifest version with `./Scripts/Build-Module.ps1 -BumpVersion Minor`.
  - _Requirements: 4.4, 5.3, 6.7, 6.8_

- [ ] 9. Final verification
  - Import the module from source: `Import-Module ./src/CharlandCustomizations/CharlandCustomizations.psd1 -Force`, then `Get-Command -Module CharlandCustomizations -Name *KMS*` shows exactly the two functions.
  - Re-run the three checks from task 7. Report any check that could not run.
  - Push the feature branch by name. Open no pull request unless asked. Reference issue ccharland/CharlandCustomizations#85 in the final commit message.
