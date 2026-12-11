# Requirements Document

## Introduction

This feature adds a KMS audit nested module, `Public/AWS/KMS/KMS-Customizations.psm1`, to
CharlandCustomizations. Source issue: ccharland/CharlandCustomizations#85.

The module gives an operator two read-only audit commands:

1. Find the resources that use a given KMS key.
2. Find KMS key policies that reference IAM principals that no longer exist.

A third capability, "when was this key last used", is out of scope for v1 because its
data source is undecided. It is recorded here as a deferred item so it is not lost.

The deleted-principal check depends on an AWS Config recorder. It is built as a shared
private helper so other audit functions can reuse it. Because Config can only say what it
recorded, a principal that was never recorded cannot be told apart from a deleted one.
This gap is part of the contract and is reported to the caller, not hidden.

All commands are read-only. None of them changes AWS state.

## Glossary

- **Module**: The `KMS-Customizations.psm1` nested module.
- **Key_ARN**: The full Amazon Resource Name of a KMS key, for example
  `arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab`.
- **Resource_Reference**: A `[PSCustomObject]` naming one resource that uses a key
  (service, resource type, resource ID, ARN, Region).
- **Key_Policy**: The resource policy attached to a KMS key (policy name `default`).
- **Principal_ARN**: An IAM user or role ARN found in the `Principal` element of a Key_Policy statement.
- **Config_Recorder_Check**: The private helper that asks AWS Config whether an IAM
  principal was recorded and, if so, whether it is marked deleted.
- **Recorder_Status**: The helper's verdict for one principal: `Active`, `Deleted`, or `NotRecorded`.
- **Never_Recorded_Gap**: The limit that `NotRecorded` covers both a principal that was
  never recorded and a principal that was deleted before recording began.
- **AWS_Common_Parameter**: One of `Region`, `ProfileName`, `AccessKey`, `SecretKey`,
  `SessionToken`, `Credential`, `ProfileLocation`, `EndpointUrl`, supplied to AWS calls
  through `New-AWSParamSplat` (ADR-005).
- **Supported_Service_Set**: The fixed list of services scanned by the usage function (see Requirement 1).

## Requirements

### Requirement 1: Find resources that use a KMS key

**User Story:** As an AWS operator, I want to list the resources that use a given KMS key,
so that I know what depends on the key before I disable, rotate, or schedule it for deletion.

#### Acceptance Criteria

1. THE Module SHALL export `Find-CHARKMSKeyResource`, which accepts a mandatory `-KeyArn` parameter.
2. WHEN `-KeyArn` is not a well-formed KMS key ARN (`arn:<partition>:kms:<region>:<account>:key/<id>`), THE function SHALL fail with a parameter-validation error before any AWS call.
3. WHEN `-KeyArn` is valid, THE function SHALL scan each service in the Supported_Service_Set in the Region and account named by the Key_ARN and return one Resource_Reference per resource whose encryption setting names that key.
4. THE Supported_Service_Set for v1 SHALL be: S3 buckets (default encryption), EBS volumes, RDS DB instances and clusters, DynamoDB tables, SQS queues, SNS topics, Secrets Manager secrets, Lambda functions (environment variable key), CloudWatch Logs log groups, and EFS file systems.
5. THE function SHALL inspect only resource-level configuration. It SHALL NOT list or read individual objects, items, messages, or log events inside a resource.
6. WHEN the key is referenced by its alias or key ID instead of its ARN in a resource setting, THE function SHALL still match it by resolving the key ID from the Key_ARN and the alias list for that key.
7. WHEN `-Region` is supplied and differs from the Region in the Key_ARN, THE function SHALL fail with an error that names both Regions.
8. WHEN a service call is denied or fails, THE function SHALL emit a warning naming the service and the error, continue with the remaining services, and report the skipped service in the output summary.
9. WHEN no resources match, THE function SHALL return no Resource_Reference objects and SHALL NOT raise an error.
10. THE function SHALL accept `-ServiceFilter` to limit the scan to named members of the Supported_Service_Set, and SHALL reject names outside the set.
11. THE function SHALL include all eight AWS_Common_Parameter parameters, build `$awsParams` with `New-AWSParamSplat` in its `begin` block, and splat it into every AWS cmdlet call.
12. THE function SHALL call `Test-CHARAWSCmdlet` once per distinct AWS Tools service module it uses, before the first AWS call.
13. THE function SHALL write results to the pipeline as `[PSCustomObject]` with `PSTypeName` `AWS.KMS.KeyResource` and properties `KeyArn`, `Service`, `ResourceType`, `ResourceId`, `ResourceArn`, `Region`.

### Requirement 2: Find key policies that reference deleted principals

**User Story:** As an AWS operator, I want to find KMS key policies that name IAM principals that no longer exist,
so that I can clean up stale grants of key access.

#### Acceptance Criteria

1. THE Module SHALL export `Find-CHARKMSKeyPolicyDeletedPrincipal`.
2. WHEN `-KeyArn` is supplied, THE function SHALL check only that key. WHEN it is omitted, THE function SHALL check every customer-managed key in the Region.
3. THE function SHALL read each key's `default` Key_Policy and extract every IAM user and role Principal_ARN from the `Principal` element of every statement, including the `AWS` value when it is a string or an array.
4. THE function SHALL ignore principals that are not IAM users or roles: `*`, account root ARNs, AWS service principals, federated principals, and bare 12-digit account IDs. WHEN a Principal_ARN belongs to a different account than the caller, THE function SHALL skip it and emit a verbose message, because Config in this account cannot answer for another account.
5. THE function SHALL pass each Principal_ARN to the Config_Recorder_Check and SHALL NOT call IAM to decide whether the principal exists.
6. THE function SHALL report a principal when its Recorder_Status is `Deleted` or `NotRecorded`, and SHALL NOT report `Active` principals.
7. WHEN the Recorder_Status is `NotRecorded`, THE output object SHALL carry `Confidence = 'Unconfirmed'`. WHEN it is `Deleted`, THE output object SHALL carry `Confidence = 'Confirmed'`.
8. WHEN a Key_Policy statement contains an IAM unique ID (prefix `AIDA`, `AROA`, `AGPA`, `AIPA`, `ASCA`, `APKA`) in place of an ARN, THE function SHALL report it as `Deleted` with `Confidence = 'Confirmed'` without a Config lookup, because IAM only shows a unique ID when the principal is gone.
9. WHEN the AWS Config recorder is not enabled in the Region, or does not record IAM users and roles, THE function SHALL emit one non-terminating warning that says which condition failed and that results are unconfirmed, then continue. Principals checked against Config in that state SHALL be reported as `NotRecorded` with `Confidence = 'Unconfirmed'`. Unique-ID findings (criterion 8) are unaffected and stay `Confirmed`.
10. THE function SHALL write results as `[PSCustomObject]` with `PSTypeName` `AWS.KMS.KeyPolicyDeletedPrincipal` and properties `KeyArn`, `KeyAlias`, `Statement` (Sid or `Statement[i]`), `Principal`, `RecorderStatus`, `Confidence`.
11. THE function SHALL include all eight AWS_Common_Parameter parameters and follow the same `New-AWSParamSplat` and `Test-CHARAWSCmdlet` rules as Requirement 1, criteria 11 and 12.
12. WHEN a key's policy cannot be read, THE function SHALL warn with the key ID and the error, then continue with the next key.
13. THE function SHALL accept `-ConfigRegion` (default: the effective `-Region`) naming the Region whose Config recorder records IAM, because IAM is a global service and Config records it only in the Regions where global resource types are enabled.

### Requirement 3: Shared Config recorder check helper

**User Story:** As a module maintainer, I want the "was this IAM principal recorded by Config" check in one private helper,
so that other audit functions reuse it instead of copying it.

#### Acceptance Criteria

1. THE Module SHALL load a private helper, `Test-CHARConfigRecordedPrincipal`, from `src/CharlandCustomizations/Private/` by dot-sourcing, as the IAM nested module does for `IAMPrivateFunctions.ps1`. THE helper SHALL NOT be exported.
2. THE helper SHALL accept a Principal_ARN and the AWS_Common_Parameter set, and SHALL return `Active`, `Deleted`, or `NotRecorded`.
3. THE helper SHALL map the ARN to the Config resource type `AWS::IAM::User` or `AWS::IAM::Role` and look the principal up in Config by name.
4. WHEN Config lists at least one non-deleted resource with the principal's name and type, THE helper SHALL return `Active`. A name that was deleted and recreated is therefore `Active`.
5. WHEN Config lists the principal only as deleted resources (a deletion time is set), THE helper SHALL return `Deleted`.
6. WHEN Config holds no record for the principal, THE helper SHALL return `NotRecorded`.
6a. WHEN the Config recorder is off or does not record IAM users and roles, THE helper SHALL write one warning per invocation (not per principal), return `NotRecorded`, and SHALL NOT throw.
7. THE helper SHALL cache results per principal ARN for the duration of one caller invocation, so a principal named in many policies is looked up once.
8. THE helper SHALL be callable by functions outside the KMS module without changes to its signature.
9. THE helper SHALL include the AWS_Common_Parameter set and use `New-AWSParamSplat`.

### Requirement 4: Document the never-recorded gap

**User Story:** As an operator reading results, I want to know what "unconfirmed" means,
so that I do not delete access that is still valid.

#### Acceptance Criteria

1. THE comment-based help of `Find-CHARKMSKeyPolicyDeletedPrincipal` SHALL state the Never_Recorded_Gap in `.DESCRIPTION` and `.NOTES`.
2. THE comment-based help of `Test-CHARConfigRecordedPrincipal` SHALL state the same gap.
3. THE statement SHALL say that `NotRecorded` means "deleted, or never recorded by Config", and that only `Deleted` is confirmed.
4. THE module documentation under `docs/` SHALL repeat the gap and explain how to reduce it (enable recording for IAM users and roles before relying on the result).

### Requirement 5: Last-used report is deferred

**User Story:** As a maintainer, I want the last-used report kept out of v1,
so that no unreviewed data source ships.

#### Acceptance Criteria

1. THE Module SHALL NOT export a last-used function in v1.
2. THE Module SHALL NOT call CloudTrail.
3. THE module documentation SHALL list "key last used" as a deferred item and note that its method is undecided.

### Requirement 6: Repository standards

**User Story:** As a maintainer, I want the new module to follow the repository rules,
so that it passes the existing quality gates.

#### Acceptance Criteria

1. EVERY exported function SHALL carry the `CHAR` prefix in its source name (ADR-001) and SHALL NOT rely on `DefaultCommandPrefix`.
2. THE Module SHALL be listed in `NestedModules`, and each exported function in `FunctionsToExport`, in `src/CharlandCustomizations/CharlandCustomizations.psd1`, with arrays sorted alphabetically, one element per line.
3. THE Module SHALL end with `Export-ModuleMember -Function @(...)` listing its exports in sorted order.
4. EVERY exported function SHALL have comment-based help with `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER` for each parameter, `.INPUTS`, `.OUTPUTS`, `.EXAMPLE`, `.NOTES` (with the Kiro attribution line and a last-updated month and year), and `.LINK`. THE file SHALL have a file-level help block with a `.SYNOPSIS`.
5. THE Module SHALL have Pester v5 tests under `tests/src/Public/AWS/KMS/KMS-Customizations/` and for the helper under `tests/src/Private/`, with all AWS cmdlets mocked. THE tests SHALL cover success, failure, empty-result, and parameter-validation paths.
6. `./Scripts/Test-ManifestCompliance.ps1` and `./Scripts/Test-CodeQuality.ps1` SHALL pass.
7. THE change SHALL update `docs/QUICK-REFERENCE.md`, `docs/TEST-PLAN.md`, `docs/CHANGELOG.md`, and the READMEs of the affected directories.
8. THE manifest version SHALL be bumped using the repository's build script.
9. WHERE a function does not change AWS state, THE function SHALL NOT declare `SupportsShouldProcess`.

## Out of Scope

- Any CloudTrail lookup or other "last used" method.
- Inspecting objects, items, or messages inside a resource.
- Cross-Region or cross-account scanning in one call.
- Changing key policies, grants, or resources.
- Services outside the Supported_Service_Set.
