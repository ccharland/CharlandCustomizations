# Design Document

## Overview

`Copy-CHARSSMDocument` copies AWS Systems Manager documents between accounts and regions. It lives in a new nested module, `src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1`, loaded through `NestedModules` like the Config, Lambda and S3 modules. It reads from a source profile/region and writes to a destination profile/region. All write calls pass through `ShouldProcess`.

The design keeps the function small by splitting it into private helpers inside the nested module. The public function resolves inputs and loops. The helpers read one source version, write one destination version, and copy tags and permissions.

## Architecture

```
Copy-CHARSSMDocument (public, exported)
  begin
    Test-CHARAWSCmdlet  (Get-SSMDocument, Get-STSCallerIdentity)
    build $sourceParam / $destinationParam  (plain hashtables)
    resolve account IDs  (Get-STSCallerIdentity x2)
    validate same account+region+name
  process  (per DocumentName from the pipeline)
    Resolve-SSMDocumentSelection   -> list of source document names
    foreach name
      Get-SSMSourceVersion         -> list of version objects (content + metadata)
      foreach version
        Write-SSMDestinationVersion  -> result object
      Copy-SSMDocumentTag          (if -IncludeTag)
      Copy-SSMDocumentPermission   (if -IncludePermission)
```

### Files

| File | Change |
|------|--------|
| `src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1` | New. Public function and private helpers. |
| `src/CharlandCustomizations/Public/AWS/SSM/README.md` | New. Describes the files. |
| `src/CharlandCustomizations/CharlandCustomizations.psd1` | Add nested module (after `S3Customizations.psm1`, keeping sort order: `Public/AWS/S3/...`, then `Public/AWS/SSM/...`), add `Copy-CHARSSMDocument` to `FunctionsToExport` in sorted position, bump minor version. |
| `tests/src/Public/AWS/SSM/SSM-Customizations/Copy-CHARSSMDocument.Tests.ps1` | New. Pester v5, follows the Config-Operations test layout. |
| `tests/src/CharlandCustomizations.psd1.Tests.ps1` | Assert the new nested module and export. |
| `docs/QUICK-REFERENCE.md`, `docs/TEST-PLAN.md`, `docs/CHANGELOG.md` | Update. |

The requirements name the test path `tests/Copy-CHARSSMDocument.Tests.ps1`. The repository keeps unit tests under `tests/src/Public/...` mirroring the source tree, so this design places the test there. Requirement 10.3 is read as "a test file named `Copy-CHARSSMDocument.Tests.ps1` exists".

### Nested module conventions

The module is new and unsigned. Private helpers live in `Private/SSMPrivateFunctions.ps1` (like `IAMPrivateFunctions.ps1`), because `Test-ManifestCompliance.ps1` requires every function defined in a `Public/` file to be exported. The module dot-sources:

```powershell
. "$PSScriptRoot/../../Test-CHARAWSCmdlet.ps1"
. "$PSScriptRoot/../../../Private/SSMPrivateFunctions.ps1"
```

It ends with `Export-ModuleMember -Function 'Copy-CHARSSMDocument'`. Helpers are not exported.

## Components and Interfaces

### Copy-CHARSSMDocument

```powershell
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
[OutputType([PSCustomObject])]
param(
    [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
    [ValidateNotNullOrEmpty()]
    [string[]]$DocumentName,

    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string]$SourceProfile,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string]$SourceRegion,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string]$DestinationProfile,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string]$DestinationRegion,

    [Parameter()] [ValidatePattern('^(\$DEFAULT|\$LATEST|All|[1-9][0-9]*)$')]
    [string]$DocumentVersion = '$DEFAULT',

    [Parameter()] [ValidateNotNullOrEmpty()] [string]$NewDocumentName,

    [Parameter()] [switch]$Force,
    [Parameter()] [switch]$IncludeTag,
    [Parameter()] [switch]$IncludePermission
)
```

`DocumentName` is `[string[]]` so both `-DocumentName a,b` and pipeline input work. The pattern is case-sensitive in PowerShell parameter validation only when `(?-i)` is used, so the regex uses `(?-i)` to keep `All`, `$DEFAULT` and `$LATEST` exact.

The function takes no `ProfileName`/`Region` parameters. A source and a destination each need their own credential context, so the generic AWS common parameters do not apply (Requirement 2.6). A short note in the help states this deviation from the standard 8-parameter block.

### begin block

1. Call `Test-CHARAWSCmdlet` with `Get-SSMDocument` and `Get-STSCallerIdentity` (one cmdlet per AWS Tools service module, per the repository rule). Pipe to `Out-Null`.
2. Build the splats as plain hashtables. `New-AWSParamSplat` takes only a `$PSBoundParameters` dictionary, so it does not fit two credential contexts:

   ```powershell
   $sourceParam = @{ ProfileName = $SourceProfile; Region = $SourceRegion }
   $destinationParam = @{ ProfileName = $DestinationProfile; Region = $DestinationRegion }
   ```

3. Resolve account IDs: `(Get-STSCallerIdentity @sourceParams).Account` and the same for the destination. A failure here is a terminating error, because credentials are wrong for every document.
4. If the account IDs and regions match and `NewDocumentName` is empty, throw (Requirement 2.9). The same check runs per document when `NewDocumentName` is set and equals the source name.

### process block

For each value in `$DocumentName`:

1. `Resolve-SSMDocumentSelection` returns the source document names.
2. If `NewDocumentName` is set and the selection holds more than one name, throw before any write (Requirement 2.8). If the original value contained a wildcard, the check still applies when it matched exactly one document.
3. For each name, call `Get-SSMSourceVersion`, then loop its versions through `Write-SSMDestinationVersion`.
4. A `try/catch` wraps each document. A failure emits a `Failed` result and `Write-Error`, then the loop continues (Requirements 3.7, 5.10).
5. After the last version of a document is written, copy tags and permissions when requested.

### Helpers (private to the nested module)

| Helper | Purpose |
|--------|---------|
| `Resolve-SSMDocumentSelection` | Takes a name or pattern and the source splat. Returns sorted document names. |
| `Get-SSMSourceVersion` | Takes a document name, `DocumentVersion` and the source splat. Returns version objects. |
| `Write-SSMDestinationVersion` | Creates or updates one destination version. Returns a result object. |
| `Copy-SSMDocumentTag` | Copies non-`aws:` tags. |
| `Copy-SSMDocumentPermission` | Copies the sharing list. |
| `New-SSMCopyResult` | Builds the output `[PSCustomObject]` so every code path emits the same shape. |

`ShouldProcess` is called inside the helpers that write, so the function must pass `$PSCmdlet` to them. Helpers accept `-Cmdlet [System.Management.Automation.PSCmdlet]` and call `$Cmdlet.ShouldProcess(...)`. This keeps `-WhatIf` and `-Confirm` bound to the one public function. The .NET type is the API contract for `ShouldProcess` and has no PowerShell equivalent, so the usage is localized to those helpers (ADR-010).

### Resolve-SSMDocumentSelection

- No `*` or `?` in the value: return the value as one exact name. Existence is checked in the next step, so a missing name produces the "not found" error from Requirement 4.5.
- Otherwise: `Get-SSMDocumentList -Filter @{Key='Owner'; Values='Self'} @sourceParams`, then `Where-Object { $_.Name -clike $pattern }`, then `Sort-Object Name`.

`Get-SSMDocumentList` paginates automatically in AWS Tools for PowerShell, so no manual `NextToken` loop is needed. The `Filter` parameter takes `DocumentFilter` objects, which the cmdlet builds from a hashtable array on AWS Tools version 4; the implementation uses `Get-SSMDocumentList -Filter @(@{Key='Owner';Value='Self'})`, with the exact form confirmed against the installed AWS Tools version during implementation.

If the result is empty, write the non-terminating error from Requirement 3.4 and emit a `Failed` result.

### Get-SSMSourceVersion

For a single selector (number, `$DEFAULT`, `$LATEST`):

```powershell
$doc  = Get-SSMDocument -Name $Name -DocumentVersion $DocumentVersion @sourceParams
$meta = Get-SSMDocumentDescription -Name $Name -DocumentVersion $DocumentVersion @sourceParams
```

For `All`:

```powershell
$list = Get-SSMDocumentVersionList -Name $Name @sourceParams | Sort-Object DocumentVersion
```

Then read each version with `Get-SSMDocument` and `Get-SSMDocumentDescription`. Version numbers sort numerically because `DocumentVersion` is a string, so the sort uses `{ [int]$_.DocumentVersion }`.

Each returned object is a `[PSCustomObject]` with `Name`, `Version`, `VersionName`, `Content`, `DocumentType`, `DocumentFormat`, `TargetType`, `Requires`, `Status`, `Owner`, `HasAttachment`, `IsDefault`.

Checks, in order, each yielding a result with an error or a `Skipped` action:

1. Not found: `Get-SSMDocument` throws `InvalidDocumentException` or `InvalidDocumentVersionException`. Catch and map to Requirement 4.5.
2. Owner: compare `Owner` from the description to the source account ID. `Owner` of `Amazon` or a different account fails Requirement 4.6.
3. Status other than `Active`: `Skipped` (Requirement 4.7).
4. Attachments: `AttachmentsContent` or `AttachmentsSource` non-empty fails Requirement 5.11.

`IsDefault` is true when the version equals `DefaultVersion` from `Get-SSMDocumentDescription`.

### Write-SSMDestinationVersion

Input: a source version object, destination name, destination splat, `Force`, `Cmdlet`, and a state object for the document. The state object remembers whether the destination document exists, the destination content hash of its default version, and the map from source version to destination version.

Steps:

1. First call for a document: look up the destination with `Get-SSMDocumentDescription -Name $destName @destParams`. A `InvalidDocumentException` means it does not exist. Save the result in the state.
2. **Does not exist:** `ShouldProcess` then `New-SSMDocument` with `Content`, `Name`, `DocumentType`, `DocumentFormat`, `TargetType`, `VersionName` and `Requires` where set. Mark the state as existing. Action `Created`. Later versions of the same document go through the update path below without needing `Force`, because the function created the document in this call.
3. **Exists and `Force` is not set (and not created in this call):** error and `Failed`. No write.
4. **Exists with a different `DocumentType`:** error and `Failed` (Requirement 5.9).
5. **Exists and `Force` is set, or created in this call:** compare `Content` with the destination content of the latest version, read once and cached in the state. Equal content gives `Unchanged` with no write. Otherwise `ShouldProcess` then `Update-SSMDocument -DocumentVersion '$LATEST'`, action `Updated`. If `VersionName` already exists on the destination (list from `Get-SSMDocumentVersionList` cached in the state), omit `VersionName` and say so in `Message`.
6. Record the destination version number returned by the create or update call in the state map.

Content comparison uses trimmed text equality. Content that differs only in whitespace is treated as a change; this avoids parsing JSON or YAML (YAGNI).

### Choosing the destination default version

After the last version of a document:

- Single version selector: the one written (or matched as `Unchanged`) version becomes default.
- `All`: the destination version mapped from the source `IsDefault` version becomes default.

`ShouldProcess` then `Update-SSMDocumentDefaultVersion -Name $destName -DocumentVersion $destVersion @destParams`. A newly created document already has version 1 as default, so the call is skipped when the target is already the default.

### Tags and permissions

- `Copy-SSMDocumentTag`: `Get-SSMResourceTag -ResourceType Document -ResourceId $Name @sourceParams`, drop keys starting `aws:`, then `Add-SSMResourceTag -ResourceType Document -ResourceId $destName -Tag $tags @destParams` behind `ShouldProcess`. Add-only, so existing destination tags are never removed (Requirement 6.3).
- `Copy-SSMDocumentPermission`: `Get-SSMDocumentPermission -Name $Name -PermissionType Share @sourceParams` returns account IDs. Remove the destination account ID with a warning (Requirement 7.3), then `Edit-SSMDocumentPermission -Name $destName -PermissionType Share -AccountIdsToAdd $ids @destParams` behind `ShouldProcess`. Add-only.

## Data Models

### Result object

```powershell
[PSCustomObject]@{
    DocumentName         = 'MyDoc'
    NewDocumentName      = 'MyDoc'
    SourceAccountId      = '111111111111'
    SourceRegion         = 'us-east-1'
    SourceVersion        = '3'
    DestinationAccountId = '222222222222'
    DestinationRegion    = 'us-west-2'
    DestinationVersion   = '1'
    DocumentType         = 'Command'
    Action               = 'Created'
    Message              = ''
}
```

`Action` values: `Created`, `Updated`, `Unchanged`, `Skipped`, `WhatIf`, `Failed`. Under `-WhatIf`, `ShouldProcess` returns false, so the helper emits `WhatIf` with `DestinationVersion` empty.

### Per-document state

A hashtable local to the process loop: `Exists`, `DestinationType`, `DestinationLatestContent`, `ExistingVersionName` (an array), `VersionMap` (source version to destination version), `DefaultSourceVersion`. It is created per document and discarded after the document's results are emitted.

## Error Handling

| Condition | Behavior |
|-----------|----------|
| Credentials or STS failure in `begin` | Terminating error. |
| Same account, region and name | Terminating error before any write. |
| `NewDocumentName` with several matches | Terminating error before any write. |
| Wildcard matches nothing | `Write-Error` plus `Failed` result. |
| Document or version not found | `Write-Error` plus `Failed` result. |
| Not a customer document, S3 attachment, type conflict, exists without `Force` | `Write-Error` plus `Failed` result. |
| Inactive version | `Skipped` result with the status in `Message`. |
| AWS call fails on the destination | `Write-Error` with name, profile, region and AWS message, plus `Failed` result, then the next document. |

Errors use `Write-Error` (non-terminating) so a wildcard run reports every document. `-ErrorAction Stop` from the caller turns the first one into a stop. Error text never includes document content.

Partial failure on `-DocumentVersion All`: if version N fails, later versions of that document are skipped with `Skipped` and `Message` explaining the earlier failure, because later versions depend on the order. The destination keeps the versions already written. Re-running with `-Force` skips the unchanged ones, which makes the retry safe.

## Security

- Credentials come only from named profiles. No keys are accepted, stored or logged.
- Document content may hold sensitive values. It is never written to verbose, warning or error streams or to the output object.
- No call deletes or edits the source (Requirement 8.4). The source calls are `Get-*` and `List`.
- IAM needed: source `ssm:GetDocument`, `ssm:DescribeDocument`, `ssm:ListDocuments`, `ssm:ListDocumentVersions`, `ssm:ListTagsForResource`, `ssm:DescribeDocumentPermission`, `sts:GetCallerIdentity`. Destination `ssm:CreateDocument`, `ssm:UpdateDocument`, `ssm:UpdateDocumentDefaultVersion`, `ssm:DescribeDocument`, `ssm:ListDocumentVersions`, `ssm:GetDocument`, `ssm:AddTagsToResource`, `ssm:ModifyDocumentPermission`. These go in the function's `.NOTES`.
- `ConfirmImpact = 'Medium'` prompts only when `$ConfirmPreference` is `Medium` or lower. Wildcard runs prompt per write. Operators can pass `-Confirm:$false` for unattended runs.

## Testing Strategy

Tests live at `tests/src/Public/AWS/SSM/SSM-Customizations/Copy-CHARSSMDocument.Tests.ps1`, Pester v5, `-Tag 'Unit'`. They import the nested module and mock every AWS cmdlet with `-ModuleName 'SSM-Customizations'`, including `Test-CHARAWSCmdlet` and `Get-STSCallerIdentity`. The mocks return `[PSCustomObject]` fixtures.

Mock design: `Get-STSCallerIdentity` returns the account by `ProfileName` using `-ParameterFilter`, so the source and destination return different IDs. Write mocks record their `Name`, `DocumentVersion` and `Content` parameters so tests can assert order.

| Requirement | Test |
|-------------|------|
| 2.9 | Same account, region and name throws; `New-SSMDocument` never called. |
| 2.8 | `NewDocumentName` with `*` matching two documents throws before any write. |
| 3.1 to 3.5 | Exact name; `Get-*` pattern; `*` matches all customer documents; no match gives an error and a `Failed` result; processing order is by name. |
| 4.3, 4.4 | `DocumentVersion` of `3`, `$LATEST`, `$DEFAULT` pass the selector to `Get-SSMDocument`; `All` reads each version ascending. |
| 4.5 to 4.7 | Version not found; owner `Amazon`; status `Deleting` gives `Skipped`. |
| 5.1 to 5.3 | Creates with the right parameters; `All` creates then updates in order; default set to the mapped source default. |
| 5.5 to 5.9, 5.11 | Exists without `Force` fails; `Force` updates; equal content gives `Unchanged`; duplicate `VersionName` omitted; type conflict; S3 attachment rejected. |
| 6, 7 | `IncludeTag` drops `aws:` keys; `IncludePermission` drops the destination ID with a warning; neither flag means no call. |
| 8.3 | `-WhatIf` calls no write mock, results are `WhatIf`. |
| 9 | Result objects have every property, in order. |
| Splats | Source calls receive the source `ProfileName` and `Region`, destination calls the destination values. |
| Pipeline | Two names piped in give results for both. |
| Failure isolation | `New-SSMDocument` throws for the first document; the second still completes. |

Also: the manifest test asserts `Copy-CHARSSMDocument` in `FunctionsToExport` and the nested module path; `./Scripts/Test-ManifestCompliance.ps1` and `./Scripts/Test-CodeQuality.ps1` run clean.

## Design Decisions

| Decision | Reason |
|----------|--------|
| One public function plus private helpers in one `.psm1` | Matches the Config and Lambda nested modules and keeps helpers out of the export list. |
| Plain `@{ ProfileName; Region }` splats | `New-AWSParamSplat` takes one `$PSBoundParameters` dictionary, so it cannot serve two credential contexts. |
| `[string[]]$DocumentName` with `-clike` matching | Native PowerShell wildcard handling is case-sensitive here, matching how SSM treats names. |
| Add-only tags and permissions | Copy never removes anything from the destination. |
| Text equality for `Unchanged` | Avoids JSON/YAML parsing and keeps the check simple. |
| `All` stops later versions after a failure | Versions depend on order, and `-Force` makes a rerun safe. |
| `$PSCmdlet` passed to helpers | Keeps one `ShouldProcess` scope for `-WhatIf` and `-Confirm`. |
