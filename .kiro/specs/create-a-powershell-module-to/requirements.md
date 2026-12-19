# Requirements Document

## Introduction

This document specifies a new nested module, `AccountGuard-Operations.psm1`, for CharlandCustomizations. It stops an operator's script from running destructive operations in an AWS account and region that is not classified as development.

The module has two parts:

1. A user-maintained registry. Each entry holds an account ID, a region, and an environment type (`Production`, `Development`, or `Sandbox`). The registry is stored in a JSON file in the operator's home directory.
2. A guard function. A script calls it before a destructive operation. It resolves the current account and region, looks them up in the registry, and blocks the operation unless the match is `Development` or `Sandbox`. It acts as a confirm-impact check that cannot be skipped by accident.

The module follows the project patterns: `Verb-CHARNoun` singular names, `New-AWSParamSplat` for AWS common parameters, `Test-CHARAWSCmdlet` for cmdlet validation, `SupportsShouldProcess` on state-changing functions, explicit manifest exports, and PSCustomObject output.

## Glossary

- **Guard_Module**: The nested module `AccountGuard-Operations.psm1` at `src/CharlandCustomizations/Public/AWS/AccountGuard/`.
- **Registry**: The JSON file that stores the list of Registry_Entry records. Default path: `~/.charlandcustomizations/account-guard.json`.
- **Registry_Cache**: The in-memory copy of the Registry held in module scope while CharlandCustomizations is loaded.
- **Registry_Entry**: One record with three fields: `AccountId` (12-digit string), `Region` (AWS region name or `*`), and `Type` (`Production`, `Development`, or `Sandbox`).
- **Wildcard_Region**: The value `*` in the `Region` field. It matches every region for that account.
- **Current_Context**: The account ID and region that an AWS call would run against, resolved from the AWS common parameters or the session defaults.
- **Destructive_Operation**: Any action the caller labels as destructive by placing the guard call in front of it, such as deleting a stack, removing S3 objects, or changing IAM credentials.
- **Guard_Function**: `Assert-CHARDestructiveOperationAllowed`. It checks the Current_Context against the Registry.
- **Allowed_Type**: A type that permits destructive operations. `Development` and `Sandbox` are Allowed_Types. `Production` is not.
- **Override**: A temporary, in-memory permission to pass a block for one `AccountId` and `Region` for a set number of guard invocations. It is never written to the Registry.
- **Unclassified**: A Current_Context that matches no Registry_Entry.
- **AWSParamSplat**: The hashtable from `New-AWSParamSplat` that holds only the AWS common parameters the caller bound.
- **Operator**: A PowerShell user running CharlandCustomizations functions against AWS accounts.

## Requirements

### Requirement 1: Registry Data Structure

**User Story:** As an operator, I want a list of account, region, and type records, so that I can state which environments are production and which are development.

#### Acceptance Criteria

1. THE Guard_Module SHALL store each Registry_Entry with the fields `AccountId`, `Region`, and `Type`.
2. THE Guard_Module SHALL accept only a 12-digit numeric string for `AccountId`.
3. THE Guard_Module SHALL accept only `Production`, `Development`, or `Sandbox` for `Type`, without regard to letter case, and SHALL store the canonical casing.
4. THE Guard_Module SHALL accept for `Region` either a valid AWS region name pattern (for example `us-east-1`) or the Wildcard_Region.
5. THE Guard_Module SHALL keep at most one Registry_Entry per `AccountId` and `Region` pair.
6. THE Guard_Module SHALL persist the Registry as UTF-8 JSON at the default path, and SHALL create the parent directory when it does not exist.
7. WHERE the environment variable `CHAR_ACCOUNTGUARD_PATH` is set, THE Guard_Module SHALL use that path instead of the default path.
8. IF the Registry file does not exist, THEN THE Guard_Module SHALL treat the Registry as empty and SHALL NOT create the file until an entry is added.
9. IF the Registry file exists but is not valid JSON or contains an invalid entry when a function reloads it (not at import, see criterion 14), THEN THE Guard_Module SHALL raise a terminating error that names the file path and SHALL NOT overwrite the file.
10. WHEN CharlandCustomizations is imported, THE Guard_Module SHALL read the Registry file once and SHALL hold the entries in the Registry_Cache.
11. THE Guard_Function and `Get-CHARAccountGuardEntry` SHALL read from the Registry_Cache and SHALL NOT read the Registry file on each call.
12. WHEN `Set-CHARAccountGuardEntry` or `Remove-CHARAccountGuardEntry` changes the Registry, THE Guard_Module SHALL write the file first, and SHALL update the Registry_Cache only after the write succeeds.
13. THE `Get-CHARAccountGuardEntry` function SHALL accept a `-Reload` switch that re-reads the Registry file into the Registry_Cache before it returns entries, so that an edit made outside the session can be picked up without re-importing the module.
14. IF the Registry file is missing, invalid, or unreadable at import, THEN THE Guard_Module SHALL write a warning that names the file path, SHALL complete the module import, and SHALL mark the Registry_Cache as failed.
15. WHILE the Registry_Cache is marked failed, THE Guard_Function SHALL block the operation with the `CHARAccountGuard.Blocked` error and SHALL state that the Registry could not be loaded, until a successful `-Reload` or a successful `Set-CHARAccountGuardEntry` clears the failure. (A missing file is not a failure: the Registry is empty.)
16. THE Registry_Cache SHALL be held in module scope and SHALL NOT be exposed as a global variable.

### Requirement 2: Maintain the Registry

**User Story:** As an operator, I want functions to list, add, change, and remove entries, so that I can keep the list current without editing JSON by hand.

#### Acceptance Criteria

1. THE Guard_Module SHALL export `Get-CHARAccountGuardEntry`, `Set-CHARAccountGuardEntry`, and `Remove-CHARAccountGuardEntry`.
2. WHEN `Get-CHARAccountGuardEntry` is called with no parameters, THE Guard_Module SHALL return every Registry_Entry as a PSCustomObject with the fields `AccountId`, `Region`, and `Type`.
3. WHEN `Get-CHARAccountGuardEntry` is called with `-AccountId`, `-Region`, or `-Type`, THE Guard_Module SHALL return only entries that match every supplied filter.
4. WHEN `Set-CHARAccountGuardEntry` is called with an `AccountId`, `Region`, and `Type` that is not in the Registry, THE Guard_Module SHALL add the entry.
5. WHEN `Set-CHARAccountGuardEntry` is called for an `AccountId` and `Region` pair that is already in the Registry, THE Guard_Module SHALL replace the `Type` of that entry.
6. WHEN `Set-CHARAccountGuardEntry` is called with `-PassThru`, THE Guard_Module SHALL return the resulting entry.
7. WHEN `Remove-CHARAccountGuardEntry` is called for an entry in the Registry, THE Guard_Module SHALL delete that entry.
8. IF `Remove-CHARAccountGuardEntry` is called for an entry that is not in the Registry, THEN THE Guard_Module SHALL write a non-terminating error and SHALL leave the Registry unchanged.
9. THE `Set-CHARAccountGuardEntry` and `Remove-CHARAccountGuardEntry` functions SHALL declare `SupportsShouldProcess` with `ConfirmImpact = 'Medium'`, and SHALL NOT modify the Registry when `-WhatIf` is specified.
10. THE `Set-CHARAccountGuardEntry` and `Remove-CHARAccountGuardEntry` functions SHALL accept `AccountId`, `Region`, and `Type` (Set only) from the pipeline by property name.
11. WHEN the Registry is written, THE Guard_Module SHALL write to a temporary file in the same directory and then replace the Registry file, so that a failed write leaves the previous file intact.
12. THE `Get-CHARAccountGuardEntry` function SHALL return entries sorted by `AccountId`, then `Region`.

### Requirement 3: Resolve the Current Context

**User Story:** As an operator, I want the guard to determine the account and region from the same credentials my script uses, so that the check matches where the operation will run.

#### Acceptance Criteria

1. THE Guard_Function SHALL accept the AWS common parameters `Region`, `ProfileName`, `AccessKey`, `SecretKey`, `SessionToken`, `Credential`, `ProfileLocation`, and `EndpointUrl`.
2. THE Guard_Function SHALL build the AWSParamSplat from `$PSBoundParameters` in the `begin` block and SHALL apply it to every AWS cmdlet call.
3. THE Guard_Function SHALL call `Test-CHARAWSCmdlet` in the `begin` block for the first cmdlet it uses from each AWS Tools service module.
4. THE Guard_Function SHALL resolve the account ID by calling the AWS Security Token Service caller identity API with the AWSParamSplat.
5. WHEN `-Region` is supplied, THE Guard_Function SHALL use it as the region of the Current_Context.
6. WHEN `-Region` is not supplied, THE Guard_Function SHALL use the region of the AWS session default for the supplied profile or credentials.
7. IF the region cannot be resolved, THEN THE Guard_Function SHALL treat the Current_Context as Unclassified and SHALL follow Requirement 4 criterion 4.
8. IF the account ID cannot be resolved (for example, credentials are missing or expired), THEN THE Guard_Function SHALL raise a terminating error and SHALL block the operation.

### Requirement 4: Classify and Block

**User Story:** As an operator, I want the guard to block any destructive operation unless the account and region are explicitly development, so that a wrong profile cannot delete production resources.

#### Acceptance Criteria

1. WHEN the Current_Context matches a Registry_Entry of an Allowed_Type, THE Guard_Function SHALL allow the operation and SHALL return a result object.
2. WHEN the Current_Context matches a Registry_Entry of type `Production`, THE Guard_Function SHALL raise a terminating error that names the account ID, the region, and the matched type, and SHALL block the operation.
3. WHEN more than one Registry_Entry matches the Current_Context, THE Guard_Function MUST prefer the entry with the exact region over the Wildcard_Region entry, and MUST apply that entry's type whatever the type of the Wildcard_Region entry is (an exact `Production` entry blocks even when the wildcard entry is `Development`, and an exact `Development` entry allows even when the wildcard entry is `Production`).
4. WHEN the Current_Context is Unclassified, THE Guard_Function SHALL block the operation with a terminating error that states the account is not in the Registry and names `Set-CHARAccountGuardEntry` as the fix (fail closed).
5. THE Guard_Function SHALL declare `[CmdletBinding()]` and SHALL support `-ErrorAction`, so that a calling script's `try`/`catch` and `$ErrorActionPreference` settings control how the block is handled.
6. THE terminating error raised on a block SHALL use a dedicated error ID, `CHARAccountGuard.Blocked`, so that a caller can catch it separately from other errors.
7. WHERE the `-PassThru` switch is not supplied, THE Guard_Function SHALL write nothing to the output stream when it allows the operation.
8. WHERE the `-PassThru` switch is supplied, THE Guard_Function SHALL return a PSCustomObject with `AccountId`, `Region`, `Type`, `Matched` (the Registry_Entry used, or `$null`), and `Allowed` (`$true`).
9. THE Guard_Function SHALL accept an optional `-Operation` string, and SHALL include it in the block message and in verbose output.

### Requirement 5: Confirm-Impact Behavior

**User Story:** As an operator, I want an optional prompt for Unclassified contexts rather than a hard stop, so that I can approve a one-off operation without editing the Registry.

#### Acceptance Criteria

1. WHERE the `-AllowUnclassified` switch is supplied and the Current_Context is Unclassified, THE Guard_Function SHALL prompt the Operator for confirmation through `ShouldContinue` instead of blocking at once.
2. IF the Operator declines the prompt, THEN THE Guard_Function SHALL block the operation with the `CHARAccountGuard.Blocked` error.
3. WHEN the session is non-interactive and a prompt would be required, THE Guard_Function SHALL block the operation without waiting for input.
4. THE `-AllowUnclassified` switch SHALL have no effect on a `Production` match, so a `Production` match is blocked unless an Override applies (Requirement 7).
5. THE Guard_Function SHALL NOT provide a switch or parameter that overrides a `Production` block. The only way to pass a `Production` block is an Override created by `Grant-CHARAccountGuardOverride`.

### Requirement 6: Identify Unclassified Accounts

**User Story:** As an operator, I want the guard to show what it can learn about an unknown account, so that I can decide whether to classify it as Production, Development, or Sandbox.

#### Acceptance Criteria

1. WHEN the Current_Context is Unclassified, THE Guard_Function SHALL attempt to gather an Identity record before it blocks or prompts.
2. THE Identity record SHALL contain these fields: `AccountId`, `Region`, `ProfileName` (when supplied), `CallerArn` and `CallerUserId` (from the caller identity call), `AccountAlias` (from the IAM account alias list), `AccountName` (from the AWS Organizations account description), and `OrganizationId` (from the same Organizations call).
3. THE Guard_Function SHALL leave a field `$null` when its value cannot be found, and SHALL NOT fail because of a missing field.
4. IF an identifier lookup fails (for example, access denied, the account is not in an organization, or the lookup is not permitted from a member account), THEN THE Guard_Function SHALL write the reason to the verbose stream and SHALL continue with the remaining lookups.
5. THE identifier lookups SHALL be read-only, SHALL use the AWSParamSplat, and SHALL NOT change the block or allow decision.
6. WHEN the AWS Tools module for an optional lookup (IAM or Organizations) is not installed, THE Guard_Function SHALL skip that lookup silently, and SHALL NOT prompt the Operator to install it.
7. THE Guard_Function SHALL NOT perform identifier lookups when the Current_Context matches a Registry_Entry, so a classified context adds no extra API calls.
8. THE block message for an Unclassified context SHALL list every non-null Identity field.
9. THE block message SHALL include a ready-to-run example command, `Set-CHARAccountGuardEntry -AccountId <id> -Region <region> -Type <Production|Development|Sandbox>`, filled in with the resolved account ID and region.
10. THE `-AllowUnclassified` confirmation prompt SHALL show the same Identity fields as the block message.
11. THE terminating error raised for an Unclassified context SHALL carry the Identity record as its `TargetObject`, so that a calling script can read it in a `catch` block.
12. THE Guard_Function SHALL NOT return the account email address or any other contact detail in the Identity record.

### Requirement 7: Temporary Override

**User Story:** As an operator, I want to allow a blocked operation a fixed number of times without changing the Registry, so that I can do one-off work in a production account and the protection stays in place afterward.

#### Acceptance Criteria

1. THE Guard_Module SHALL export `Grant-CHARAccountGuardOverride`, `Get-CHARAccountGuardOverride`, `Revoke-CHARAccountGuardOverride`, and `Clear-CHARAccountGuardOverride`.
2. WHEN `Grant-CHARAccountGuardOverride` is called with `-AccountId`, `-Region`, and `-Count`, THE Guard_Module SHALL create an Override for that account and region with that remaining count.
3. THE `-Count` parameter SHALL accept whole numbers from 1 to 100, and SHALL default to 1.
4. THE `-AccountId` and `-Region` parameters of `Grant-CHARAccountGuardOverride` SHALL be mandatory, SHALL have no default value, and SHALL NOT be filled from the session or credentials. The Wildcard_Region SHALL be accepted only when the caller types `*`.
5. THE `-AccountId` and `-Region` parameters of `Revoke-CHARAccountGuardOverride` SHALL be mandatory.
6. THE Guard_Module SHALL hold Overrides only in module memory. It SHALL NOT write an Override to the Registry file, SHALL NOT change any Registry_Entry, and SHALL NOT share an Override with another PowerShell session.
7. WHEN the PowerShell session ends or the module is removed, THE Guard_Module SHALL discard every Override.
8. WHEN the Guard_Function would block because of a `Production` match or because the context is Unclassified, AND an Override matches the Current_Context, THE Guard_Function SHALL allow the operation and SHALL reduce the remaining count of that Override by one.
9. THE Guard_Function SHALL match an Override with the same precedence as Requirement 4 criterion 3: an Override with the exact region before an Override with the Wildcard_Region.
10. WHEN the remaining count of an Override reaches zero, THE Guard_Module SHALL remove the Override, and the next guard call for that context SHALL block as usual.
11. WHEN the Guard_Function allows an operation through an Override, THE Guard_Function SHALL write a warning that names the account, the region, the type or "Unclassified", the remaining count, and the Override reason, and SHALL report `OverrideUsed` (`$true`) and `OverrideRemaining` in the `-PassThru` result.
12. THE Guard_Function SHALL count one use per call to the Guard_Function, not per destructive command that follows it.
13. THE Guard_Function SHALL NOT use an Override when the Registry_Cache is marked failed, or when the account cannot be resolved, so those blocks stay in place.
14. THE Guard_Function SHALL NOT use or consume an Override when the Current_Context matches an Allowed_Type.
15. THE `Grant-CHARAccountGuardOverride` function SHALL declare `SupportsShouldProcess` with `ConfirmImpact = 'High'`, so that it asks for confirmation by default and honors `-WhatIf`.
16. IF the session is non-interactive, THEN `Grant-CHARAccountGuardOverride` SHALL raise a terminating error with the error ID `CHARAccountGuard.OverrideRequiresInteractive`, so that an unattended script cannot give itself an Override.
17. WHEN `Get-CHARAccountGuardOverride` is called, THE Guard_Module SHALL return each active Override with `AccountId`, `Region`, `Remaining`, `Granted` (timestamp), and `Reason`.
18. WHEN `Revoke-CHARAccountGuardOverride` is called with `-AccountId` and `-Region`, THE Guard_Module SHALL remove that one Override immediately. IF no such Override exists, THEN THE Guard_Module SHALL write a non-terminating error. It SHALL declare `SupportsShouldProcess` with `ConfirmImpact = 'Medium'`.
18a. WHEN `Clear-CHARAccountGuardOverride` is called with no parameters, THE Guard_Module SHALL remove every Override immediately. WHEN it is called with `-AccountId`, THE Guard_Module SHALL remove only the Overrides of that account.
18b. THE `Clear-CHARAccountGuardOverride` function SHALL declare `SupportsShouldProcess` with `ConfirmImpact = 'Medium'`, SHALL work in a non-interactive session, SHALL raise no error when there is nothing to clear, and SHALL NOT change the Registry or the Registry_Cache.
19. THE `Grant-CHARAccountGuardOverride` function SHALL accept an optional `-Reason` string, and THE Guard_Module SHALL store it with the Override.
20. THE `Assert-CHARDestructiveOperationAllowed` function SHALL NOT create, extend, or accept an Override through any of its own parameters.
21. THE `Grant-CHARAccountGuardOverride` function SHALL accept an optional `-ExpiresInMinutes` parameter, a whole number from 1 to 1440.
22. WHEN `-ExpiresInMinutes` is supplied, THE Guard_Module SHALL give the Override an expiry time of the grant time plus that many minutes, and SHALL treat the Override as ended at that time even when its count is not used up.
23. WHEN `-ExpiresInMinutes` is not supplied, THE Override SHALL last until its count is used up, it is revoked, or the session ends.
24. THE Guard_Function SHALL NOT use an expired Override, and `Get-CHARAccountGuardOverride` SHALL NOT list one.
25. WHEN an Override is granted again for the same `AccountId` and `Region`, THE Guard_Module SHALL replace the earlier one, including its count and expiry time.
26. THE `Get-CHARAccountGuardOverride` output and the warning in criterion 11 SHALL include the expiry time when one is set.
27. THE `Grant-CHARAccountGuardOverride` function SHALL make no AWS API call.

### Requirement 8: Script Integration

**User Story:** As an operator, I want to put one line at the top of a destructive script or function, so that the script stops before it changes anything.

#### Acceptance Criteria

1. THE Guard_Function SHALL make its decision before returning, so that a call placed ahead of a destructive cmdlet prevents that cmdlet from running when the call raises a terminating error.
2. THE Guard_Function SHALL be safe to call from inside a function that declares `SupportsShouldProcess`, and SHALL still run its check when the caller uses `-WhatIf`.
3. THE Guard_Function SHALL make no change to any AWS resource and no change to the Registry.
4. THE documentation for the Guard_Function SHALL include an example that calls the guard in a script before a delete operation, and an example that catches the `CHARAccountGuard.Blocked` error.

### Requirement 9: Module Integration and Quality

**User Story:** As a maintainer, I want the new module to follow repository rules, so that it passes the existing quality gates.

#### Acceptance Criteria

1. THE Guard_Module SHALL exist as a single `.psm1` file at `src/CharlandCustomizations/Public/AWS/AccountGuard/AccountGuard-Operations.psm1`, with a `README.md` in the same directory.
2. THE Guard_Module SHALL be added to `NestedModules` in the module manifest, and each exported function SHALL be added to `FunctionsToExport`, in sorted order with one element per line.
3. THE Guard_Module SHALL declare its exports with an explicit, sorted `Export-ModuleMember -Function` list.
4. THE Guard_Module SHALL name every function with the `Verb-CHARNoun` pattern and a singular noun.
5. EACH exported function SHALL have comment-based help with `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`, `.INPUTS`, `.OUTPUTS`, `.EXAMPLE`, `.NOTES`, and `.LINK`, and the `.NOTES` section SHALL carry the Kiro attribution and the month and year.
6. THE Guard_Module SHALL NOT use `Write-Host`.
7. THE Guard_Module SHALL pass `./Scripts/Test-CodeQuality.ps1` and `./Scripts/Test-ManifestCompliance.ps1` with no new findings.
8. THE project SHALL include Pester v5 tests at `tests/Unit/AWS/AccountGuard-Operations.Tests.ps1` that mock the AWS cmdlets and use a temporary Registry path, and that cover each acceptance criterion in Requirements 1 through 8.
9. THE project SHALL update `docs/QUICK-REFERENCE.md`, `docs/CHANGELOG.md`, and the affected directory README files for the new functions.

## Assumptions

- Account IDs are never secrets for this purpose, so the Registry is plain JSON with no encryption.
- The alias and Organizations lookups need optional read permissions (`iam:ListAccountAliases` and `organizations:DescribeAccount`). Without them the guard still blocks and shows what it has.
- An Override is session memory only. It cannot be left behind in the Registry by mistake, and it is lost when the session closes. A new session starts with full protection.
- The Registry_Cache is per PowerShell session. A second session that edits the file is not seen until `Get-CHARAccountGuardEntry -Reload` runs. The guard trusts the cache, so a change from another session can be missed.
- The Registry is per user, not shared. Sharing across a team is out of scope.
- The module cannot stop an operator from running a destructive command directly in the console. It stops only scripts and functions that call the guard.
- Auto-detecting destructive cmdlets, or wrapping AWS cmdlets so that they are blocked without an explicit call, is out of scope.
