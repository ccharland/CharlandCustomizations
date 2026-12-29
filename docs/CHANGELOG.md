# Changelog

All notable changes to the CharlandCustomizations module will be documented in this file.

## [1.1.0] - 2026-12-27
### Added
- `KMS-Customizations.psm1` — new nested module under `Public/AWS/KMS/` with read-only KMS audit functions (#85)
- `Find-CHARKMSKeyResource` — lists resources that use a KMS key across S3, EBS, RDS, DynamoDB, SQS, SNS, Secrets Manager, Lambda, CloudWatch Logs, and EFS, reading resource-level configuration only (#85)
- `Find-CHARKMSKeyPolicyDeletedPrincipal` — finds KMS key policies that reference deleted IAM principals, using the AWS Config recorder; `NotRecorded` results are marked `Unconfirmed` because a never-recorded principal cannot be told from a deleted one (#85)
- Private helper `Test-CHARConfigRecordedPrincipal` — reusable check of whether Config recorded an IAM user or role and whether it was deleted (#85)
- Private helper file `Private/KMSPrivateFunctions.ps1` with the per-service usage scanners (#85)
- Pester tests for the KMS module, the usage scanners (`tests/src/Private/KMSPrivateFunctions.Tests.ps1`) and the Config helper (#85)
- `docs/KMS-Customizations.md` — documents the KMS audit module (#85)
- `Copy-CHARSSMDocument` — copies AWS Systems Manager documents between accounts and regions in the new `SSM-Customizations.psm1` nested module, backed by private helpers in `Private/SSMPrivateFunctions.ps1`. `DocumentName` accepts wildcards, `-DocumentVersion` accepts a number, `$DEFAULT`, `$LATEST` or `All`, `-Force` adds a version to an existing destination document, and `-IncludeTag` and `-IncludePermission` copy tags and sharing. Supports `-WhatIf`.
- `Copy-CHARSSMDocument` reviews: `-NewDocumentName` is rejected before any write when the whole selection (including pipeline input) covers more than one document, a failure to set the default version marks the result Failed, a null attachment collection no longer counts as attachments, an unshared document reports "No sharing entries to copy", and `-IncludePermission` shares in batches of 20 accounts
- Pester tests for `Copy-CHARSSMDocument` and manifest assertions for the SSM nested module
- Kiro spec documents for the `charlandcustomizations-create-a-powershell-module` feature
- Account Guard nested module, `Public/AWS/AccountGuard/AccountGuard-Operations.psm1`, with private helpers in `Private/AccountGuardPrivateFunctions.ps1`. A per-user registry of account, region, and type (`Production`, `Development`, `Sandbox`) stored in `~/.charlandcustomizations/account-guard.json` (override with `CHAR_ACCOUNTGUARD_PATH`) and loaded once at module import.
- `Get-CHARAccountGuardEntry`, `Set-CHARAccountGuardEntry`, `Remove-CHARAccountGuardEntry` — maintain the registry.
- `Assert-CHARDestructiveOperationAllowed` — call before a destructive operation; blocks (error ID `CHARAccountGuard.Blocked`) unless the current account and region are Development or Sandbox. Unknown accounts are blocked and the message shows the account alias, Organizations name, and caller to help classify them.
- `Grant-CHARAccountGuardOverride`, `Get-CHARAccountGuardOverride`, `Revoke-CHARAccountGuardOverride`, `Clear-CHARAccountGuardOverride` — temporary, counted, optionally time-boxed overrides that live in session memory only and never change the registry.
- Pester tests in `tests/Unit/AWS/AccountGuard-Operations.Tests.ps1`.
- Kiro spec documents for the `create-a-powershell-module-to` feature.
- `ELB-Customizations.psm1` — new nested module under `Public/AWS/ELB/` for Elastic Load Balancing (ALB/NLB) functions
- `Remove-CHARExpiredELBListenerCertificate` — finds expired ACM certificates on ALB/NLB listeners and removes them, with `-LoadBalancerName` wildcard and `-DaysExpired` filters; `-ReplaceDefaultCertificate` swaps an expired default certificate for the unexpired ACM certificate that covers all of its names and expires last; without the switch, expired default certificates are reported and left unchanged
- Module manifest version bumped to `1.1.0`; `NestedModules` now includes `Public/AWS/ELB/ELB-Customizations.psm1`, `Public/AWS/KMS/KMS-Customizations.psm1` and `Public/AWS/SSM/SSM-Customizations.psm1`; `FunctionsToExport` expanded with 4 new functions (64 total exported functions)
### Changed
- Account Guard review fixes: a block now uses a script-terminating `throw`, so it stops the calling script even under `$ErrorActionPreference = 'Continue'`; the interactive check rejects redirected input and hosts without a UI; the registry file must contain an `Entries` array; registry files are restricted with `chmod 600` instead of .NET 7 APIs (PowerShell 7.2 on .NET 6); a failed `-Reload` leaves the guard blocking; `Get-CHARAccountGuardEntry`, `Set-CHARAccountGuardEntry -PassThru` and the `Matched` field of `Assert-CHARDestructiveOperationAllowed -PassThru` return copies; `Set` and `Remove` read the current file before writing and change the in-memory copy only after an approved, successful write; the guard resolves the region in AWS Tools order (`-Region`, session default, named profile, `[default]` profile, `AWS_REGION`/`AWS_DEFAULT_REGION`); a relative `CHAR_ACCOUNTGUARD_PATH` is made absolute; the `eusc-de-east-1` region is accepted; an Override's expiry starts after confirmation.
- Module manifest version bumped to `1.1.0`; `NestedModules` now includes `Public/AWS/ELB/ELB-Customizations.psm1`, `Public/AWS/KMS/KMS-Customizations.psm1`, `Public/AWS/SSM/SSM-Customizations.psm1` and `Public/AWS/AccountGuard/AccountGuard-Operations.psm1`; `FunctionsToExport` expanded with 12 new functions (72 total exported functions)
### Fixed
- `Find-CHARKMSKeyResource` — the SQS scanner reads `KmsMasterKeyId` from the response's `Attributes` dictionary, so encrypted queues are found (#170)
- `Find-CHARKMSKeyResource` — one unreadable S3 bucket now warns and the other buckets are still scanned (#170)
- `Find-CHARKMSKeyResource` — non-terminating scanner errors now mark the service as skipped; credentials from another account than the key ARN are rejected before scanning (#170)
- `Find-CHARKMSKeyPolicyDeletedPrincipal` — a `-Region` that differs from the key ARN's Region is rejected (#170)
- `Test-CHARConfigRecordedPrincipal` — honors `RecordingStrategy` (exclusions override the AllSupported flags), warns about an unusable recorder once per invocation, and returns `NotRecorded` with a warning when the Config lookup fails (#170)
### Deferred
- A "key last used" report. Its data source is undecided, so v1 ships without it.

## [1.0.0] - 2026-12-29
First stable release: the `1.0.0-prerelease1` content plus the fix below.
### Changed
- Module description (manifest and `README.md`) now leads with `Invoke-CHARScriptMultiRegionProfile`. Gallery tags trimmed from 32 to 18 (duplicates and broad tags removed; `MultiRegion` and `PSEdition_Core` added). `assets/psgallery-description.md` is no longer used (the Gallery page shows the manifest `Description`); its content is now `unused`, and the file stays because `publish.yml` checks that it exists. The manifest signature block was removed and must be re-applied
### Fixed
- `publish.yml` — the "Remind to sync PSGallery description" step failed to parse (`$version:` read as a scoped variable), so the publish job reported failure after a successful publish and "Lock release tag" was skipped. Uses `${version}` now (#184)

## [1.0.0-prerelease1] - 2026-12-29
### Breaking Changes
- `Invoke-CHARScriptMultiRegionProfile` — `-SuppressEmptyResult` is now on by default. Profile/region combinations where the ScriptBlock returns no data no longer emit an empty tracking object. Pass `-SuppressEmptyResult:$false` to restore the old behavior. Error results are still emitted.
- `Clear-CHARS3Bucket` — now emits one `[PSCustomObject]` with a `Status` property (`Preview`, `NoChange`, `Success` or `PartialFailure`) plus `BucketName`, `Region`, `DeletedVersions`, `DeletedMarkers`, failed and remaining counts and `BucketDeleted`, instead of an `Int32` count. Status and progress text moved from the success pipeline to the verbose and information streams. A declined confirmation, an invalid bucket name, a missing bucket or a `-Region` that does not match the bucket now throws a terminating, categorized error before any delete (#172). `-Force` skips only the typed confirmation; it does not bypass validation or `-WhatIf`. After a partial failure, rerun the command to delete only the remaining versions and delete markers
### Changed
- Minimum PowerShell version is now 7.6 (`PowerShellVersion = '7.6'`, Core edition only). Windows 7 and earlier and Windows PowerShell 5.1 are unsupported. Manifest description, tags, README, installation guide, help and `assets/psgallery-description.md` (#156) now use the same description and include a read-only `Find-CHARCFNStackError` example (#172)
### Fixed
- `Get-CHAREC2SGInUse` — MQ brokers are now described by `BrokerId` (#149). `Audit-AWSAccount.psm1` changed, so the signature block must be re-applied
- `Scripts/Build-Module.ps1` — the tag collision check no longer aborts when the existing release tag points at `HEAD`. `publish.yml` builds the tagged commit, so since the check began matching `v`-prefixed tags (#172) every publish failed with "tag 'v1.0.0-prerelease1' already exists". A tag on any other commit still aborts the build. The signature block was removed and must be re-applied
### Infrastructure
- `powershell-version-compat.yml` prints `pwsh --version` on Linux, Windows and macOS runners and asserts `Import-Module` fails on pinned PowerShell 7.5.4 (#172)
- Added a `develop` branch workflow for planning the next and N+2 releases: `pr-quality-gate.yml`, `branch-path-policy.yml` and `signature-compliance.yml` now run for pull requests into `develop`, and `main-status-checks.yml` runs for pushes to `develop`
- `pr-quality-gate.yml` and `main-status-checks.yml` can now be run on demand (`workflow_dispatch`)
- `Scripts/Test-BranchPathPolicy.ps1` — new `-TargetBranch` parameter; a same-repository pull request between `develop` and `main` passes the path policy, and `branch-path-policy.yml` supplies the target. The signature block was removed and must be re-applied
- `Scripts/Build-Module.ps1 -PrepareRelease` now uses the full prerelease version (`ModuleVersion` plus `PSData.Prerelease`, for example `1.0.0-preview1`), matching `auto-tag-publish.yml` and `publish.yml`. It writes the changelog heading `## [1.0.0-preview1]` for a preview and `## [1.0.0]` for stable, prints `v`-prefixed tag and `publish/v<version>` branch names, and its tag-collision check covers both `v<version>` and the bare version. Fixed the `v${$version}` text in its changelog messages (#172). The signature block was removed and must be re-applied
- `publish.yml` — after each publish, the job summary shows the PowerShell Gallery description file and the Gallery edit link, and the job fails if `assets/psgallery-description.md` is missing (#156)
- Added ADR-011 (develop branch and release planning), a "Target Branch" section in `CONTRIBUTING.md`, and a "Release Flow with Develop" section in `docs/BUILD-PROCESS.md`

## [0.9.0] - 2026-11-22
### Added
- `Get-CHARPrincipalPermission` — audits the permissions of an IAM principal, with optional action and effect filters, in `IAM-Customizations.psm1`, backed by new private helpers in `Private/IAMPrivateFunctions.ps1` (#128)
- `Find-CHAREC2Process` — finds running processes by name on EC2 instances using SSM Run Command, built on the new private helper `Invoke-CHAREC2ProcessScan` (#146)
- `Find-CHAREC2MissingProcess` — reports EC2 instances that are not running one or more specified processes (#146)
- Pester tests for `Get-CHARPrincipalPermission`, `IAMPrivateFunctions`, `Invoke-CHAREC2ProcessScan`, `Find-CHAREC2Process`, and `Find-CHAREC2MissingProcess` (#128, #146)
- Kiro spec documents for the `iam-permission-role-auditing` feature (#128)
### Changed
- ACM certificate output now includes `SubjectAlternativeNames` and `SubjectAlternativeNameCount` for PFX inspection, import, update, and inventory results (#134)
- `Import-CHARPfxCertificateToACM` and `Update-CHARPfxCertificateInACM` — replacing an existing certificate now fails when the replacement DNS names do not match the existing ACM certificate; the new `-Force` switch skips that check (#134)
- `Audit-AWSAccount.psm1` — refactored alongside the EC2 process functions (#146)
- Module manifest version bumped to `0.9.0`; `FunctionsToExport` expanded with 3 new functions (60 total exported functions)
- Python dependency `uv` bumped from 0.11.21 to 0.13.9 in `requirements.txt` (#135, #140, #143, #144)
- GitHub Actions dependencies updated (`actions/checkout`, `actions/github-script`, `actions/upload-artifact`) (#138)
- `auto-tag-publish.yml` — passes `RELEASE_PAT` to checkout so tag pushes trigger downstream workflows
- `*.code-workspace` files are now gitignored
### Infrastructure
- Dependabot now scans Python (`pip`) dependencies, including security updates (#133)
- Branch path policy: added `dependabot/*` branches as an allow-list type that may change only `requirements.txt` and `.github/workflows/`; updated `Test-BranchPathPolicy.ps1` (re-signed), the pre-commit hook, ADR-002, and tests (#136, #139)
- Branch name ruleset now allows AI-tool feature and infrastructure prefixes (`codex-feature/*`, `copilot-infrastructure/*`, `kiro-feature/*`, etc.) and exempts a trusted integration from the ruleset (#132)

## [0.8.0] - 2026-10-01

### Added

- `PowerShell-Utilities.psm1` — new nested module under `Public/PowerShell/` providing general-purpose PowerShell helpers not tied to a specific AWS service (#127)
- `ConvertTo-CHARHashtable` — converts a `PSCustomObject` into an ordered hashtable suitable for splatting, with inclusion filtering (`-Property`), exclusion filtering (`-ExcludeProperty`), and optional recursive conversion of nested objects (`-Depth`) (#127)
- `IAM-Customizations.psm1` — new nested module under `Public/AWS/IAM/` providing IAM policy and role audit/search functions (#125)
- `Find-CHARDeletedPrincipalPolicy` — enumerates customer-managed IAM policies and detects statements that reference deleted principals (identified by AWS unique-ID prefixes such as AIDA, AROA, AGPA) (#125)
- `Find-CHARDeletedPrincipalRole` — enumerates IAM roles and detects trust-policy references to deleted principals (#125)
- `Search-CHARPolicyStatement` — searches customer-managed IAM policy documents for a specified string, with case-insensitive matching by default and an optional `-CaseSensitive` switch (#125)
- Comprehensive Pester test coverage for all new IAM and PowerShell-Utilities functions (#125, #127)
- ADR-009 — architecture decision record documenting newcomer-friendly design choices (#126)

### Changed

- Module manifest version bumped to `0.8.0`; `NestedModules` updated to include `Public/AWS/IAM/IAM-Customizations.psm1` and `Public/PowerShell/PowerShell-Utilities.psm1`; `FunctionsToExport` expanded with 4 new functions (57 total exported functions) (#125, #127)
- Branch name ruleset expanded and the main-branch merge requirements consolidated: `branch-path-policy.json` replaced by `main-branch-merge-requirements.json` (#122)
- `Test-BranchPathPolicy.ps1` reworked and re-signed to align with the expanded branch ruleset (#122)
- Pre-commit hook and `signed-powershell-editing.instructions.md` updated for the revised branch classifications (#122)
- cSpell dictionary expanded with project-specific terms (#122)

### Infrastructure

- Kiro spec documents added for the `powershell-utilities` feature (#127)
- Kiro steering (`copilot-steering.md`, `powershell-module-development.md`) updated (#122)
- Ruleset activation logs updated for the branch ruleset changes (#122)
- Added `tests/scripts/Test-BranchPathPolicy.Tests.ps1` and expanded `Install-CHARGitHook` tests (#122)

## [0.7.0] - 2026-08-23

### Added

- `Config-Operations.psm1` — new nested module under `Public/AWS/Config/` providing AWS Config resource lifecycle and compliance query functions (#113)
- `Get-CHARConfigResourceCreationDate` — determines when an AWS resource was first recorded by Config and correlates with CloudTrail to identify the creating principal (#113)
- `Get-CHARConfigResourceDeleteDate` — determines when an AWS resource was deleted and correlates with CloudTrail to identify the deleting principal (#113)
- `Get-CHARConfigNonCompliantResource` — retrieves all resources evaluated as non-compliant by a specified AWS Config rule (#113)
- `Get-CHARConfigResourceComplianceReport` — retrieves all Config rule compliance evaluations for a specific resource (#113)
- `Test-CHARConfigResourceType` — correction-first validator for AWS Config resource type strings with dynamic enum caching from `Get-CFGDiscoveredResourceCount` (#113)
- `Test-CHARIsWindows` — private helper function wrapping `$IsWindows` to enable mocking in Pester tests
- Comprehensive Pester test suite for all Config-Operations functions including property-based tests for the resource type validator
- `publish.yml` workflow now accepts a `tag` input for manual dispatch, enabling publish from branch refs without requiring the tag to be the triggering ref (#115)
- `publish.yml` adds a `resolve-tag` job that determines the effective tag from either input or push event, improving reliability for manual runs (#109, #115)

### Changed

- `Set-CHARAuthenticodeSignature` — refactored platform check to use `Test-CHARIsWindows` instead of a script-scoped `$CHARIsWindows` variable; added SSL.com certificate issuer support (falls back to Sectigo timestamp server) (#117)
- `Set-CHARAuthenticodeSignature` — standalone script `Path` parameter changed from `ValueFromPipeline` to positional `[Parameter(Position = 0)]` to fix parse error (#117)
- `auto-tag-publish.yml` — uses `RELEASE_PAT` secret for tag push so downstream workflows are triggered (tags pushed with `GITHUB_TOKEN` do not trigger `on:push` workflows) (#109)
- Branch name ruleset simplified: replaced per-tool code/infra prefixes (`copilot-code/*`, `kiro-infra/*`, etc.) with unified AI tool prefixes (`copilot/*`, `codex/*`, `kiro/*`) and added `dependabot/*` (#112)
- ADR-002 (branch path policy) amended to document AI-generated branch prefix allowance and clarify that PR path enforcement still applies (#112)
- Module manifest version bumped to `0.7.0`; `NestedModules` updated to include `Config-Operations.psm1`; `FunctionsToExport` expanded with 5 new functions (52 total exported functions)
- cSpell dictionary expanded with project-specific terms

### Removed

- `tests/Unit/Core/Set-CHARFileSignature.Tests.ps1` — replaced by updated `tests/src/Public/Set-CHARAuthenticodeSignature.Tests.ps1` that uses `Test-CHARIsWindows` mocking

### Infrastructure

- Kiro spec documents added for `aws-config-operations` and `config-resource-type-validator` features
- Ruleset activation logs updated for branch name changes (#112)

## [0.6.0] - 2026-08-05

### Changed

- AWS-facing functions now call `Test-CHARAWSCmdlet` before their first AWS operation, checking one representative cmdlet from each AWS Tools service module they use (#100)
- `Test-CHARAWSCmdlet` enhanced to support pipeline input of multiple cmdlet names, improved error messaging, and streamlined module-version matching logic (#103)
- AWS cmdlet validation documentation updated across all nested modules with consistent usage examples (#102)
- `auto-tag-publish.yml` workflow updated to use current GitHub Actions versions, replacing deprecated Node.js 16 action runners (#98)
- `tests/Run-PesterFailedOnly.ps1` now excludes ignored test cases from failed-only output (#105)
- `.github/rulesets` updated to allow `code/*` branches to modify repository cSpell configuration (#107)
- All source files re-signed with current Authenticode certificates
- Module manifest version bumped to `0.6.0`

## [0.5.0] - 2026-07-26

### Added

- `Get-CHARAWSRegionFromIp` — resolves an IPv4 or IPv6 address to the matching AWS region using the official AWS IP ranges dataset, with 24-hour in-memory caching (#90)
- `Test-CHARAWSCmdlet` — verifies an AWS Tools cmdlet is available; if missing, discovers the owning module from PSGallery, prompts before installing it at the matching AWS.Tools.Common version, and confirms availability (#95)
- `Export-CHARPfxCertificatePem` — converts PFX/P12 files to PEM format (certificate, private key, chain) and writes them to disk (#92)
- `Import-CHARPfxCertificateToACM` — imports PFX certificate material directly into AWS Certificate Manager (#92)
- `Update-CHARPfxCertificateInACM` — replaces an existing ACM certificate with renewed PFX material, preserving the ARN and service associations (#92)
- `Test-CHARPfxCertificate` — inspects a local PFX/P12 file and reports identity, validity, private-key, and chain-validation status (#92)
- `Test-CHARACMCertificate` — validates the status and remaining lifetime of an ACM certificate (#92)
- `Get-CHARACMCertificateInventory` — lists ACM certificates in a region with detailed status, expiration, and service-association data (#92)
- `ACM-Customizations.psm1` nested module added under `Public/AWS/ACM/` (#92)
- `Update-CHARSSOCredentialList` — `-UseAccountName` parameter to generate profile names using AWS account name instead of account ID (#96)
- `Update-CHARSSOCredentialList` — SSO verification code now printed to output for user confirmation during device authorization flow (#96)
- `tests/Run-PesterFailedOnly.ps1` helper script for running Pester and displaying only failures
- Comprehensive Pester test coverage for all new functions

### Changed

- `Update-CHARSSOCredentialList` — `-SaveCredentials` mode no longer writes to the AWS config file; only credential-file updates occur (#96)
- `Update-CHARSSOCredentialList` — inline help examples sanitized to use generic placeholder URLs (`d-1234567890.awsapps.com`) and account IDs (`123456789012`) (#89)
- Module manifest `NestedModules` updated to include `Public/AWS/ACM/ACM-Customizations.psm1`
- Module manifest `FunctionsToExport` expanded with 8 new functions (48 total exported functions)
- Module manifest arrays reformatted to omit trailing commas (PowerShell style preference)
- Module manifest version bumped to `0.5.0`

### Security

- Removed real SSO portal URLs and account IDs from inline help examples (#89)

## [0.4.1] - 2026-07-12

### Added

- `Invoke-CHARScriptMultiRegionProfile` — ambient credentials support: when no `-ProfileName` is specified and no stored profile exists, the function now detects and uses ambient credentials (AWS CloudShell, EC2 instance roles, ECS task roles, environment variables) via a `Get-STSCallerIdentity` probe (#77)
- `Invoke-CHARScriptMultiRegionProfile` — `-SuppressEmptyResult` parameter to skip emitting placeholder objects for profile/region combinations that return no data (#76)
- `publish/*` branch type added to branch path policy — scoped to release-prep paths only (`src/`, `docs/`, root files, `assets/`), blocked from `.github/`, `.githooks/`, `.kiro/`, `.vscode/`, `Scripts/`, and `tests/` (#73)
- `auto-tag-publish.yml` workflow — automatically creates a signed version tag when a `publish/*` PR merges to `main`, triggering the existing publish workflow (#73)
- GPG tag signature verification step added to `publish.yml` — publish workflow now validates the tag was signed by the authorized release key before proceeding (#73)
- `CONTRIBUTING.md` — comprehensive contributor guide covering prerequisites, branching, code standards, testing, signing, and release flow (#72)
- `SECURITY.md` — security policy with private vulnerability reporting instructions (#72)
- Architecture Decision Records (ADRs) added in `docs/architecture-decisions/` — documenting the CHAR prefix convention, branch path policy, Authenticode signing workflow, SSO config decision, AWS parameter splatting, quality gates philosophy, AI-assisted development approach, and publish branch design (#72)

### Changed

- `Invoke-CHARScriptMultiRegionProfile` — AWS session state restore now uses direct global variable assignment instead of `Set-AWSCredential -ProfileName`, fixing issues where `$StoredAWSCredentials` held a credential object rather than a profile name string (#77)
- `Invoke-CHARScriptMultiRegionProfile` — `$PSDefaultParameterValues` injected into ScriptBlock no longer includes `*:ProfileName` when running with ambient credentials (#77)
- `Invoke-CHARScriptMultiRegionProfile` — removed excessive `Write-Debug`/`Write-Verbose` noise from inner loops (#77)
- README branch standards section condensed — detailed branching and path policy docs moved to `CONTRIBUTING.md` (#72)
- `docs/BUILD-PROCESS.md` — consolidated distribution content from deleted `docs/DISTRIBUTION.md`; fixed release tag construction to include `v` prefix (#72)
- `docs/AWS-Account-Audit.md` and `docs/CloudFormation-TemplateProcessing.md` — trimmed redundant prerequisites, installation, and contributing sections; added cross-reference links (#72)
- `docs/STRUCTURE.md` — moved module-loading and prefix details to `CONTRIBUTING.md` (#72)
- `Test-BranchPathPolicy.ps1` — added `publish/*` blocked paths and branch prefix entry; re-signed (#73)
- Branch name ruleset updated to include `refs/heads/publish/*` (#73)
- Pre-commit hook updated with `publish/*` branch classification and approved-prefix text (#73)
- Module manifest version bumped to `0.4.1`

### Removed

- `docs/DISTRIBUTION.md` — content merged into `docs/BUILD-PROCESS.md` (#72)
- `docs/parameter-reference.md` — raw parameter documentation removed (covered by `Get-Help` and `docs/NEW-FEATURE-PARAMETERS.md`) (#72)

### Infrastructure

- Kiro steering and development-standards documentation updated (#72)
- Ruleset activation logs updated for publish branch additions (#73)

### Workflow Testing

- Workflow test added to validate that merging triggers the publish workflow

## [0.4.0] - 2026-07-05

### Added

- `Get-CHARDeprecatedLMFunctionList` — date-aware Lambda deprecated runtime filter command (#21)
- `Update-CHARSSOCredentialList` refactored to write SSO profiles to the shared AWS credential file for use with `aws sso login` workflows (#68)
- Dependabot configuration with GitHub Actions pinned to full commit SHAs for supply-chain security (#53)
- Branch path policy now separates test ownership by branch type — code branches own `tests/src/`, infrastructure branches own `tests/scripts/` (#60)
- Comprehensive Pester test coverage added for previously untested functions (#66)
- `Test-ManifestCompliance.ps1` script to validate manifest export alignment and sorted array formatting (#39)

### Changed

- **Breaking:** Renamed all 40 public functions from `CC` prefix to `CHAR` prefix (e.g., `Get-CCAWSMFASession` → `Get-CHARAWSMFASession`, `Find-CCCFNStackError` → `Find-CHARCFNStackError`, `Clear-CCS3Bucket` → `Clear-CHARS3Bucket`) (#48)
- **Breaking:** Renamed `Invoke-CCScriptMultiAccountRegion` → `Invoke-CHARScriptMultiRegionProfile` (verb-noun alignment + prefix rename) (#43, #48)
- Renamed all standalone `.ps1` files to match new CHAR-prefixed function names (8 files)
- Updated all nested module `Export-ModuleMember` declarations to export CHAR-prefixed names
- Updated module manifest `FunctionsToExport` and `AliasesToExport` to use CHAR-prefixed names (`Set-CHARFileSignature`, `Test-CHARAuthenticodeSignatures`)
- Renamed all unit test files and updated internal references to use CHAR-prefixed function names (24 test files)
- Updated all documentation to reflect new function names
- Simplified `$script:CCIsWindows` to `$script:IsWindows` in applicable scripts
- Stripped all Authenticode signature blocks from source files and re-signed them for this release
- `Invoke-CHARScriptMultiRegionProfile` — improved credential and region handling for multi-account execution (#62)
- Manifest compliance now enforces sorted `.psd1` arrays and `.psm1` `Export-ModuleMember -Function` arrays with one element per line to reduce merge conflicts (#39)
- Reorganized test directory structure — module tests moved to `tests/src/`, script tests moved to `tests/scripts/` (#61, #63)
- Improved build process with enhanced validation and CI gates (#45, #52)
- Promoted module from beta to stable release (removed `Prerelease` tag from manifest)

### Fixed

- Lambda `Get-CHARDeprecatedLMFunctionList` — `Runtime` property is now converted to string before comparison to prevent type mismatch errors (#64)
- Various test fixes for source-mirrored test layout (#67)

### Infrastructure

- Added repository rulesets for branch naming and path controls (#49)
- Added Kiro and AI-assistant configuration files (#42)
- GitHub Actions workflows pinned to full commit SHAs (#53)

### Notes

- **Breaking change for end users** — all exported command names now use the `CHAR` prefix instead of `CC`. Users must update scripts that reference the old names.
- **Breaking rename** — `Invoke-CCScriptMultiAccountRegion` is now `Invoke-CHARScriptMultiRegionProfile`. The new name better reflects that it iterates regions per profile.
- Private/internal functions (`New-AWSParamSplat`, `CFNPrivateFunctions`) were not renamed; only their comment references were updated.
- The `CHAR` prefix was chosen to be more unique, clearly identifying these as Charland's custom functions, and avoiding potential naming conflicts with other modules.
- All source files have been signed with Authenticode certificates in this release.
- This is the first stable (non-beta) release.

## [0.3.1] - 2026-06-13

### Added

- `Test-CCAuthenticodeSignature` — public function and standalone script for validating Authenticode signatures on release-critical PowerShell files
- `Invoke-CCScriptMultiAccountRegion` now sets `$global:StoredAWSRegion` and `$global:StoredAWSCredentials` during ScriptBlock execution so AWS.Tools cmdlets resolve context without explicit `-Region`/`-ProfileName`
- `Invoke-CCScriptMultiAccountRegion` now wraps string and primitive ScriptBlock results in a `Value` property for consistent enrichment with `-IncludeAccountId`/`-IncludeRegion`
- `Invoke-CCScriptMultiAccountRegion` terminates early with a clear error when AWS region configuration is missing (e.g., `No RegionEndpoint`, `DefaultAWSRegion is not configured`)
- Publish workflow now supports `workflow_dispatch` with a `-WhatIf` dry-run option
- `Build-Module.ps1` strips non-PowerShell files (`.gitkeep`, etc.) from build output before packaging

### Changed

- `Publish-CharlandCustomizations.ps1` now requires Windows (throws on non-Windows)
- `Publish-CharlandCustomizations.ps1` signature validation refactored to use `Test-CCAuthenticodeSignatures`/`Test-CCAuthenticodeSignature` instead of raw `Get-AuthenticodeSignature` calls
- `Publish-CharlandCustomizations.ps1` now rejects module directories containing non-PowerShell files before publishing
- Signature Compliance workflow renamed to "Signature Compliance - Scripts" and scoped to `Scripts/**/*.ps1` only (module source validated separately)
- All scripts re-signed with updated Authenticode certificates
- Module manifest version bumped to `0.3.1`

### Fixed

- `Invoke-CCScriptMultiAccountRegion` region iteration — AWS session globals are now properly saved/restored in the `finally` block, preventing state leakage between iterations
- `Edit-CCCFTTEbsVolume` property-based test reliability — mock re-registration per iteration replaced with script-scoped variable pattern to avoid Pester overhead

## [0.3.0] - 2026-06-11

### Added

- `Get-CCAllEC2Patch` — new function to retrieve SSM patch compliance data for all EC2 instances with exponential backoff retry logic
- `Test-CCAuthenticodeSignature` — new module-first function (with standalone script wrapper) for validating Authenticode signatures with timestamp compliance
- GitHub rulesets for deployment tag protection (`protect-deployment-tags.json`, `Block-Malformed-Tags.json`) with required status checks
- Publish workflow expanded with status-check verification, Authenticode signature validation step, tag immutability via GitHub Releases, and `workflow_dispatch` support
- PR quality gate now uploads Pester test result artifacts
- `Test-HelpCompliance.ps1` now enforces dual-level help (script-level + function-level) for all `Public/*.ps1` files
- `Build-Module.ps1` removes `.gitkeep` placeholder files from build output
- Manifest now exports `Set-CCFileSignature` and `Test-CCAuthenticodeSignatures` as aliases for backward compatibility

### Changed

- Renamed `Set-CCFileSignature` → `Set-CCAuthenticodeSignature` (alias preserved for backward compat)
- Refactored `Set-CCAuthenticodeSignature` and `Clear-CCAuthenticodeSignature` into module-first commands with standalone execution support
- `Test-SignatureCompliance.ps1` simplified to a thin wrapper that delegates to `Test-CCAuthenticodeSignature`
- Publish script now accepts `-SkipGitValidation` for CI use and supports both `v`-prefixed and bare version tags
- Publish script outputs success messages and uses `exit 0` on completion
- Module manifest `IconUri` fixed to use correct lowercase `assets` path casing
- Module version bumped to `0.3.0`
- All scripts re-signed with current Authenticode certificates

### Fixed

- Module manifest `IconUri` path casing (`Assets` → `assets`) causing broken icon on PowerShell Gallery
- Duplicate file entries removed from `STRUCTURE.md`

## [0.2.0-beta] - 2026-06-05

### Changed

- Removed `DefaultCommandPrefix = 'CC'` from the module manifest (`CharlandCustomizations.psd1`)
- Hardcoded the "CC" prefix directly into all 37 public function names (e.g., `Find-CFNStackError` → `Find-CCCFNStackError`)
- Renamed standalone `.ps1` files to match new function names (e.g., `Clear-AuthenticodeSignature.ps1` → `Clear-CCAuthenticodeSignature.ps1`)
- Updated all unit test files — renamed and updated internal references to use CC-prefixed function names
- Updated all documentation to reflect the new function names
- Many code changes, working on deployment process and procedures.

### Notes

- **No breaking change for end users** — the exported command names remain the same (e.g., `Find-CCCFNStackError` still works exactly as before)
- Using `Import-Module -Prefix` will now stack on top of the already-embedded "CC" prefix (e.g., `-Prefix My` would produce `Find-MyCCCFNStackError`)
- Private/internal functions (`New-AWSParamSplat`, `CFNPrivateFunctions`) were not renamed

## [0.1.0-beta1] - 2026-05-24

### Added

- Initial release, migrated from private repository. First public version with core AWS and Git utilities.

### Notes

- Published to PowerShell Gallery as a pre-release (`0.1.0-beta1`).
- Reviewer-identified code updates are intentionally deferred to a future release; this beta focuses on packaging and documentation alignment.
