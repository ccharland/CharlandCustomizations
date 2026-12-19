# Design Document

## Overview

`AccountGuard-Operations.psm1` is a new nested module under `src/CharlandCustomizations/Public/AWS/AccountGuard/`. It holds a per-user registry of `AccountId` + `Region` + `Type` records and a guard function that blocks destructive operations unless the current account and region are classified `Development` or `Sandbox`.

It follows the pattern of `Public/AWS/Config/Config-Operations.psm1`: dot-source `New-AWSParamSplat.ps1` and `Test-CHARAWSCmdlet.ps1`, keep state in `$script:` variables, export an explicit sorted list.

Key decisions:

| Decision | Choice | Reason |
|---|---|---|
| Unclassified account | Block (fail closed); opt-in prompt with `-AllowUnclassified` | Confirmed by the user |
| Types | `Production`, `Development`, `Sandbox`. `Development` and `Sandbox` allow. | Confirmed by the user |
| Storage | JSON at `~/.charlandcustomizations/account-guard.json`; `CHAR_ACCOUNTGUARD_PATH` overrides | Confirmed by the user |
| Load | Read the file once at module import into `$script:AccountGuardCache` | Confirmed by the user |
| Block signal | Terminating error, ID `CHARAccountGuard.Blocked` | Scripts can `try/catch` it |
| Override | Temporary, counted, in-memory only, created by `Grant-CHARAccountGuardOverride`. No parameter on the guard itself. | Confirmed by the user. The Registry stays unchanged. |

## Architecture

```
Script / function
      |
      v
Assert-CHARDestructiveOperationAllowed
      |  1 resolve context (STS + region)
      |  2 look up in $script:AccountGuardCache
      |  3 Allowed type  -> return (optional PassThru object)
      |    Production    -> throw CHARAccountGuard.Blocked
      |    Unclassified  -> gather Identity (IAM alias, Org name) -> block or prompt
      v
Set-/Remove-CHARAccountGuardEntry -> write temp file -> replace file -> update cache
Get-CHARAccountGuardEntry         -> read cache (or -Reload from file)
```

### Files

| Path | Purpose |
|---|---|
| `src/CharlandCustomizations/Public/AWS/AccountGuard/AccountGuard-Operations.psm1` | Four public functions, private helpers, cache |
| `src/CharlandCustomizations/Public/AWS/AccountGuard/README.md` | Directory README |
| `src/CharlandCustomizations/CharlandCustomizations.psd1` | Add nested module and four functions to `FunctionsToExport` (sorted) |
| `tests/Unit/AWS/AccountGuard-Operations.Tests.ps1` | Pester v5 tests |
| `docs/QUICK-REFERENCE.md`, `docs/CHANGELOG.md`, `docs/TEST-PLAN.md`, `docs/STRUCTURE.md` | Updated for the new functions and files |

Version bump: minor (0.9.0 to 0.10.0) in the manifest, as the module adds new exported functions.

## Components and Interfaces

All functions use the `CHAR` prefix and singular nouns. All four have full comment-based help (Requirement 8.5).

### Data model

A registry entry is a `[PSCustomObject]` with `PSTypeName = 'CHAR.AccountGuardEntry'`:

```
AccountId : '123456789012'   # string, ^\d{12}$
Region    : 'us-east-1'      # ^[a-z]{2}(-[a-z]+)+-\d$ or '*'
Type      : 'Production'     # Production | Development | Sandbox
```

File format (a JSON object with a version, so the shape can grow):

```json
{
  "Version": 1,
  "Entries": [
    { "AccountId": "123456789012", "Region": "us-east-1", "Type": "Production" }
  ]
}
```

### Module state

```powershell
$script:AccountGuardCache = @{
    Entries = [System.Collections.Generic.List[object]]::new()
    Failed  = $false
    Error   = $null
    Path    = $null
}
```

It is a script-scope variable, never global (Requirement 1.16).

### Override state

```powershell
$script:AccountGuardOverrides = [System.Collections.Generic.List[object]]::new()
# each: [pscustomobject]@{ PSTypeName='CHAR.AccountGuardOverride'; AccountId; Region; Remaining; Granted; Expires; Reason }
```

It is never serialized. `Initialize-AccountGuardCache` and `-Reload` do not touch it.

### Private helpers (inside the `.psm1`, not exported)

| Function | Job |
|---|---|
| `Get-AccountGuardPath` | Return `$env:CHAR_ACCOUNTGUARD_PATH`, else `Join-Path $HOME '.charlandcustomizations' 'account-guard.json'`. |
| `Read-AccountGuardFile` | Read and validate the file. Return the entry list. Missing file returns an empty list. Invalid JSON or an invalid entry throws with the path in the message. |
| `Write-AccountGuardFile` | Write to `<path>.<guid>.tmp` in the same directory, then `Move-Item -Force` over the target. Delete the temp file in `finally`. |
| `Test-AccountGuardEntryValue` | Validate and canonicalize `AccountId`, `Region`, and `Type` (case-insensitive type, stored in canonical casing). |
| `Initialize-AccountGuardCache` | Called at import and by `-Reload`. Fill the cache or set `Failed`. |
| `Resolve-AccountGuardContext` | Resolve account ID and region. |
| `Find-AccountGuardOverride` | Remove expired Overrides, then return the Override for the context, exact region before `*`. |
| `Get-AccountGuardUtcNow` | Return `[datetime]::UtcNow`. Exists so tests can mock the clock. |
| `Get-AccountGuardIdentity` | Best-effort identifier lookups for Unclassified contexts. |
| `Find-AccountGuardEntry` | Match a context against the cache. Exact region wins over `*`. |

### Public functions

#### `Get-CHARAccountGuardEntry`

```powershell
[CmdletBinding()]
[OutputType('CHAR.AccountGuardEntry')]
param(
    [string]$AccountId,
    [string]$Region,
    [ValidateSet('Production','Development','Sandbox')][string]$Type,
    [switch]$Reload
)
```

With `-Reload`, call `Initialize-AccountGuardCache` first, and raise a terminating error if the file is invalid (Requirement 1.9). Filter the cache by every supplied parameter. Sort by `AccountId`, then `Region`. No AWS calls, so it has no AWS common parameters.

#### `Set-CHARAccountGuardEntry`

```powershell
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
[OutputType('CHAR.AccountGuardEntry')]
param(
    [Parameter(Mandatory, ValueFromPipelineByPropertyName)][string]$AccountId,
    [Parameter(Mandatory, ValueFromPipelineByPropertyName)][string]$Region,
    [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
    [ValidateSet('Production','Development','Sandbox')][string]$Type,
    [switch]$PassThru
)
```

Flow in `process`:

1. Validate and canonicalize values.
2. Build the new list: copy the cache, replace the entry with the same `AccountId` and `Region`, or add.
3. `ShouldProcess("$AccountId/$Region", "Set type to $Type")`. On false, return without changes (`-WhatIf`).
4. `Write-AccountGuardFile` with the new list. If it throws, the cache is unchanged.
5. Replace the cache entries with the new list and clear `Failed`.
6. Return the entry when `-PassThru`.

If the cache is `Failed`, a Set first tries to re-read the file. If that read still fails, the Set writes only the new list when the user passes `-Force`; otherwise it throws, to avoid overwriting a file the module could not parse (Requirement 1.9). A missing file is never a failure.

`-Force` is an added parameter that exists only for this recovery case, and it is documented as such.

#### `Remove-CHARAccountGuardEntry`

Same shape as Set: `AccountId` and `Region` mandatory, from the pipeline by property name, `SupportsShouldProcess`. If no matching entry exists, write a non-terminating error (`Write-Error -ErrorId CHARAccountGuard.EntryNotFound`) and change nothing.

#### `Grant-CHARAccountGuardOverride`

```powershell
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
[OutputType('CHAR.AccountGuardOverride')]
param(
    [Parameter(Mandatory)][string]$AccountId,
    [Parameter(Mandatory)][string]$Region,
    [ValidateRange(1,100)][int]$Count = 1,
    [ValidateRange(1,1440)][int]$ExpiresInMinutes,
    [string]$Reason
)
```

`AccountId` and `Region` have no default and are never taken from the session. The caller must type both, so an override cannot be granted by accident for the account the session happens to point at. `*` is accepted for `Region` only when typed. The function makes no AWS calls, so it has no AWS common parameters and no cmdlet check.

`-ExpiresInMinutes` is optional. When omitted, the Override lasts until its count is used up or the session ends.

Flow:

1. If the host is not interactive (`-not [Environment]::UserInteractive`, or no host UI), throw `CHARAccountGuard.OverrideRequiresInteractive`.
2. Validate `AccountId` and `Region` with `Test-AccountGuardEntryValue`.
3. `ShouldProcess("$AccountId/$Region", "Allow $Count blocked operation(s) without changing the registry")`, with the expiry in the text when set. The default `High` impact asks for confirmation. `-Confirm:$false` works in an interactive session; the step 1 check still applies.
4. Replace any existing Override for the same `AccountId` and `Region`, so a second grant resets the count and the expiry. Store `Granted = [datetime]::UtcNow`, `Expires = Granted + ExpiresInMinutes` (or `$null`), and `Reason`.
5. Return the Override object.

An Override is expired when `Expires` is set and `[datetime]::UtcNow -ge Expires`. `Find-AccountGuardOverride`, `Get-CHARAccountGuardOverride`, and the guard each remove expired Overrides before they look, so an expired Override never allows anything and never shows as active. The check uses the UTC clock of the machine.

#### `Get-CHARAccountGuardOverride`

Optional `-AccountId` and `-Region` filters. Returns active Overrides (expired ones are removed first) sorted by `AccountId`, then `Region`, with `AccountId`, `Region`, `Remaining`, `Granted`, `Expires`, `ExpiresInMinutes` (minutes left, or `$null`), and `Reason`. Reads memory only.

#### `Revoke-CHARAccountGuardOverride`

```powershell
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory)][string]$AccountId,
    [Parameter(Mandatory)][string]$Region
)
```

Removes the one Override for that account and region from `$script:AccountGuardOverrides`. A missing Override is a non-terminating error `CHARAccountGuard.OverrideNotFound`.

#### `Clear-CHARAccountGuardOverride`

```powershell
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
[OutputType([void])]
param(
    [string]$AccountId   # optional: clear only this account's Overrides
)
```

Removes every Override from `$script:AccountGuardOverrides`, or only those of `-AccountId` when it is given. It takes no `-Region`, because clearing one region is what `Revoke-CHARAccountGuardOverride` does. It needs no AWS call and is allowed in a non-interactive session, because it only restores protection. When no Override exists, it does nothing and raises no error. With `-Verbose` it reports how many were removed. It does not touch the Registry or the Registry_Cache.

#### `Assert-CHARDestructiveOperationAllowed`

```powershell
[CmdletBinding()]
[OutputType('CHAR.AccountGuardResult')]
param(
    [string]$Operation,
    [switch]$AllowUnclassified,
    [switch]$PassThru,
    # AWS common parameters
    [string]$Region, [string]$ProfileName, [string]$AccessKey, [string]$SecretKey,
    [string]$SessionToken, $Credential, [string]$ProfileLocation, [string]$EndpointUrl
)
```

`$Credential` is untyped because it takes `Amazon.Runtime.AWSCredentials`. This needs the `PSUsePSCredentialType` suppression with a justification, as the steering file describes.

`begin`:

```powershell
'Get-STSCallerIdentity' | Test-CHARAWSCmdlet | Out-Null
$awsParams = New-AWSParamSplat -BoundParameters $PSBoundParameters
```

Only the STS module is required. IAM and Organizations modules are optional and checked with `Get-Command`, not `Test-CHARAWSCmdlet`, so a missing module never prompts to install (Requirement 6.6).

`end` (or `process` with a single pass; the function takes no pipeline input):

1. **Cache failure.** If `$script:AccountGuardCache.Failed`, call `Block` with the message "The Account Guard registry could not be loaded from `<path>`: `<error>`".
2. **Resolve context** (`Resolve-AccountGuardContext`):
   - Account ID: `(Get-STSCallerIdentity @awsParams).Account`. On failure, throw a terminating error and block (Requirement 3.8). Keep the caller ARN and user ID from the same response.
   - Region, in order: the `-Region` value; the region of the named profile via `[Amazon.Runtime.CredentialManagement.CredentialProfileStoreChain]::TryGetProfile` when `-ProfileName` is set (using `-ProfileLocation` when given); `$env:AWS_REGION`, then `$env:AWS_DEFAULT_REGION`; then `Get-DefaultAWSRegion`. If none gives a region, the region is `$null` and the context is Unclassified (Requirement 3.7).
3. **Match.** `Find-AccountGuardEntry` MUST apply this precedence (Requirement 4.3):
   1. The entry whose `Region` equals the context region (case-insensitive). If it exists, it is the match, and the `*` entry is ignored.
   2. Otherwise the entry whose `Region` is `*`.
   3. Otherwise `$null` (Unclassified).

   Precedence is by region specificity only, never by type. An exact `Production` entry blocks over a `*` `Development` entry. An exact `Development` entry allows over a `*` `Production` entry, which lets you carve a development region out of a production account. If the context region is `$null`, only the `*` entry can match. The registry holds at most one entry per `AccountId` and `Region` pair (Requirement 1.5), so each step yields zero or one entry and no tie can occur.
4. **Decide:**

| Match | Result |
|---|---|
| `Development` or `Sandbox` | Allow. Emit a `CHAR.AccountGuardResult` only with `-PassThru`. |
| `Production` | Block, unless an Override applies. `-AllowUnclassified` has no effect (Requirement 5.4). |
| none | If an Override applies, allow. Otherwise gather Identity, then block, or prompt when `-AllowUnclassified`. |

5. **Override path.** For a `Production` match or an Unclassified context, `Find-AccountGuardOverride` returns the Override with the exact region, else the `*` Override, else `$null` (same precedence as the registry). If one is found:
   - Decrement `Remaining`. Remove the Override when it reaches 0.
   - `Write-Warning` with account, region, type or "Unclassified", remaining count, expiry time (when set), and the Override reason.
   - Allow. With `-PassThru`, the result has `OverrideUsed = $true` and `OverrideRemaining`.

   This check runs after the cache-failure check and after STS resolution, so neither of those blocks can be overridden (Requirement 7.13). It does not run, and consumes nothing, when the match is `Development` or `Sandbox` (Requirement 7.14). It runs before the Identity lookups and before the `-AllowUnclassified` prompt, so an Override skips both.
6. **Prompt path.** `$PSCmdlet.ShouldContinue(query, caption)`, wrapped so it never waits when the host is non-interactive: if `-not [Environment]::UserInteractive` or the host reports no UI, treat as declined (Requirement 5.3). If the user accepts, the guard allows the operation. The result object has `Type = $null`, `Matched = $null`, `Allowed = $true`. Accepting does not write to the registry.
7. **Block.** `$PSCmdlet.ThrowTerminatingError` with an `ErrorRecord`:
   - Exception: `[System.InvalidOperationException]` with the message.
   - ErrorId: `CHARAccountGuard.Blocked`.
   - Category: `PermissionDenied`.
   - TargetObject: the Identity record for Unclassified blocks, otherwise the context record (`AccountId`, `Region`, `Type`).

`ThrowTerminatingError` is a terminating error for the cmdlet, so a caller's `try/catch` works and `-ErrorAction` on the call does not turn it into a continuable error. The guard does not honor `-WhatIf`, because it changes nothing (Requirement 7.2). The `.DESCRIPTION` says that `-ErrorAction SilentlyContinue` will not let the script go on, because the throw is a statement-terminating error in the caller.

> Check during implementation: a statement-terminating error in an advanced function can still let the caller's script continue at the next line when `$ErrorActionPreference` is `Continue` and the call is not in a `try`. Test this case in Pester and, if it is true, document that scripts must use `$ErrorActionPreference = 'Stop'` or `try/catch` around the guard (the examples do). Requirement 4.5 says that caller settings control handling, so this is accepted behavior.

### Block message

```
Blocked: <Operation | 'destructive operation'> in account 123456789012 (us-east-1).
Reason : Account/region is not in the Account Guard registry.
Identity:
  AccountAlias : my-team-dev
  AccountName  : Team Dev
  OrganizationId: o-abc123
  CallerArn    : arn:aws:sts::123456789012:assumed-role/Admin/me
  ProfileName  : team-dev
To classify it: Set-CHARAccountGuardEntry -AccountId 123456789012 -Region us-east-1 -Type <Production|Development|Sandbox>
```

Only non-null Identity fields are listed (Requirement 6.8). For a Production block the message names the matched type and the account and region. Account email is never read or shown (Requirement 6.12).

### Identity lookups (`Get-AccountGuardIdentity`)

Called only for Unclassified contexts. Each lookup sits in its own `try/catch`. Errors go to `Write-Verbose` and the field stays `$null`.

| Field | Source | Module |
|---|---|---|
| `AccountId`, `CallerArn`, `CallerUserId` | The STS response already fetched | `AWS.Tools.SecurityToken` |
| `AccountAlias` | `Get-IAMAccountAlias @awsParams` (first alias) | `AWS.Tools.IdentityManagement` |
| `AccountName`, `OrganizationId` | `Get-ORGAccount -AccountId $id @awsParams`, name from `.Name`, org ID parsed from `.Arn` (`arn:aws:organizations::<mgmt>:account/<org-id>/<acct>`) | `AWS.Tools.Organizations` |
| `ProfileName` | The parameter, if supplied | none |

`Get-ORGAccount` only works from the management account or a delegated administrator. From a member account it fails with access denied, which is handled as a skipped lookup. The call selects only `Name` and `Arn`; the email field is not copied into the Identity record.

## Data Models

### `CHAR.AccountGuardEntry`

`AccountId`, `Region`, `Type` (see Data model).

### `CHAR.AccountGuardResult` (only with `-PassThru`)

| Field | Type | Notes |
|---|---|---|
| `AccountId` | string | |
| `Region` | string or `$null` | |
| `Type` | string or `$null` | `$null` when the user confirmed an Unclassified context |
| `Matched` | entry or `$null` | The registry entry used |
| `Allowed` | bool | Always `$true` (a block throws) |
| `OverrideUsed` | bool | `$true` when an Override allowed the operation |
| `OverrideRemaining` | int or `$null` | Count left after this use |

### `CHAR.AccountGuardIdentity` (error `TargetObject` for Unclassified blocks)

`AccountId`, `Region`, `ProfileName`, `CallerArn`, `CallerUserId`, `AccountAlias`, `AccountName`, `OrganizationId`.

## Import-time load

At the bottom of the `.psm1`, before `Export-ModuleMember`:

```powershell
Initialize-AccountGuardCache
```

`Initialize-AccountGuardCache` catches every exception. On failure it calls `Write-Warning` with the file path and message, sets `Failed = $true`, and returns, so the import never throws (Requirement 1.14). The module import cost is one small file read.

The cache stores the entries only. It never stores AWS identity results, so a profile switch within a session is always seen by the guard, because the guard calls STS on every run.

## Error Handling

| Situation | Behavior |
|---|---|
| Registry file missing | Empty registry, no warning, no file created |
| Registry file invalid at import | Warning, cache `Failed`, guard blocks until fixed |
| Registry file invalid on `-Reload` or Set | Terminating error naming the path, file untouched |
| Write fails | Terminating error, temp file removed, cache unchanged |
| STS call fails | Terminating error, operation blocked |
| Optional lookup fails | Verbose message, field `$null`, decision unchanged |
| Non-interactive session needs a prompt | Block, no wait |
| Remove of a missing entry | Non-terminating error `CHARAccountGuard.EntryNotFound` |

## Security Considerations

- **Fail closed.** Every path that cannot prove a Development or Sandbox classification blocks.
- **Overrides are explicit and bounded.** The guard has no override switch. A Production match passes only through an Override made by a separate, confirmed command. Overrides are counted, memory-only, and cannot be created from a non-interactive session. A user who can run `Grant-CHARAccountGuardOverride` interactively can always pass the guard; the control is a deliberate step, not a barrier against the operator.
- **Read-only AWS calls.** The guard calls `sts:GetCallerIdentity`, and optionally `iam:ListAccountAliases` and `organizations:DescribeAccount`. It changes nothing in AWS.
- **No secrets.** Account IDs are not secrets; the file holds no credentials. The module never logs `AccessKey`, `SecretKey`, or `SessionToken`.
- **File safety.** Atomic replace via a temp file in the same directory. The parent directory is created with default permissions; on Linux and macOS the file is set to mode `0600` with `chmod` (via `[System.IO.File]::SetUnixFileMode`) so other users cannot edit the list.
- **Trust limit.** Anyone who can write the registry file can reclassify an account. The guard protects against mistakes, not against a hostile local user.
- **Stale cache.** The guard trusts the in-memory copy. An edit from another session is not seen until `-Reload`. This is documented in the help and README.

## Testing Strategy

File: `tests/Unit/AWS/AccountGuard-Operations.Tests.ps1`, Pester v5. Each test sets `$env:CHAR_ACCOUNTGUARD_PATH` to a path under `$TestDrive` and re-runs `Initialize-AccountGuardCache` (through `InModuleScope`) so tests never touch the real home directory. AWS cmdlets (`Get-STSCallerIdentity`, `Get-IAMAccountAlias`, `Get-ORGAccount`, `Get-DefaultAWSRegion`) are mocked; because AWS.Tools may not be installed in CI, the tests define stub functions for them first, as the KMS audit tests did.

| Area | Cases |
|---|---|
| Validation (Req 1) | Bad account ID; bad region; bad type; type casing canonicalized; `*` region accepted; duplicates replaced |
| Storage (Req 1) | Default path; env override; missing file is empty and not created; invalid JSON blocks the cache and names the path; file not overwritten on a bad read |
| Cache (Req 1.10-1.16) | Loaded at import; Get does not read the file (mock `Get-Content` and assert it is not called); write-then-cache order; failed write leaves cache unchanged; `-Reload` picks up an external edit; failed cache blocks the guard; Set clears failure; no global variable exists |
| Maintain (Req 2) | List, filter, sort; add; replace; remove; remove missing gives a non-terminating error; `-WhatIf` changes nothing; pipeline by property name; `-PassThru` |
| Context (Req 3) | `-Region` used; profile region; env region; no region gives Unclassified; STS failure throws and blocks; AWS common parameters reach the STS call |
| Classify (Req 4) | Development allows; Sandbox allows; Production blocks; exact `Production` beats `*` `Development` (blocks); exact `Development` beats `*` `Production` (allows); `*` entry used when no exact entry; `*` only match when region is `$null`; exact region match is case-insensitive; Unclassified blocks; error ID and category; nothing in output without `-PassThru`; result fields with `-PassThru`; `-Operation` in the message |
| Confirm (Req 5) | `-AllowUnclassified` prompts (mock `ShouldContinue` through a host test double); decline blocks; non-interactive blocks; Production still blocks with the switch |
| Identity (Req 6) | Alias and org name shown; each lookup failing in turn; lookup module missing is skipped with no install prompt; no lookups on a classified match (assert mocks not called); `TargetObject` carries Identity; no email field; Set command in the message |
| Override (Req 7) | Grant leaves the registry file byte-for-byte unchanged; default count 1; count range 1-100; `-AccountId` and `-Region` are mandatory (no default, no session lookup; `*` accepted when typed); `-ExpiresInMinutes` range 1-1440 and optional; no expiry when omitted; an Override works before its expiry and is ignored and removed after it (mock the clock through a private `Get-AccountGuardUtcNow` helper); an expired Override is not listed by Get; expiry shown in the warning; re-grant resets the expiry; passes a Production block; passes an Unclassified block; count drops once per guard call; removed at 0 and the next call blocks; exact-region Override beats `*` Override; not used or consumed on a Development or Sandbox match; not used when the cache has failed; not used when STS fails; non-interactive grant throws `CHARAccountGuard.OverrideRequiresInteractive`; `-WhatIf` grants nothing; warning shows remaining count and reason; `-PassThru` shows `OverrideUsed` and `OverrideRemaining`; Get lists Overrides; Revoke removes one entry; revoking a missing Override is a non-terminating error; Clear removes all; Clear with `-AccountId` removes only that account; Clear with nothing to clear raises no error; Clear works in a non-interactive session; Clear with `-WhatIf` removes nothing; Clear leaves the registry file and cache unchanged; after Clear a previously overridden Production context blocks again; re-grant resets the count; Overrides are gone after module re-import; the guard has no override parameter |
| Integration (Req 8) | A script block calling the guard before a mocked delete cmdlet: the delete is not called on block; guard runs under `-WhatIf` of a caller |
| Quality (Req 9) | `Test-ManifestCompliance.ps1`; PSScriptAnalyzer; help sections present (existing `HelpDiscoverability` test) |

Not tested here: real AWS calls, and a second PowerShell session editing the file.

## Open Technical Risks

1. **Profile region lookup.** `CredentialProfileStoreChain.TryGetProfile` is part of the AWS SDK that AWS.Tools.Common loads. Verify it is loadable in the target PowerShell 7 environment during the first implementation task. Fallback: parse the `region` key from `~/.aws/config` for the named profile.
2. **Statement-terminating behavior** described above.
3. **Signed manifest.** `CharlandCustomizations.psd1` may carry a signature block. Strip it with `./.vscode/Remove-SignatureBlock.ps1` before editing, as the steering file requires. The user re-signs it.
