# Implementation Plan

Work on a feature branch. Sign every commit. Do not install modules system-wide, and do not run live AWS write calls. Tests mock all AWS cmdlets.

- [x] 1. Create the nested module skeleton
  - Create `src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1` with file-level help (`.SYNOPSIS`, `.DESCRIPTION`, `.NOTES` with the Kiro attribution line)
  - Dot-source `New-AWSParamSplat.ps1` and `Test-CHARAWSCmdlet.ps1` with the same relative paths as `Config-Operations.psm1`
  - Add `Export-ModuleMember -Function 'Copy-CHARSSMDocument'` at the end
  - Create `src/CharlandCustomizations/Public/AWS/SSM/README.md` listing the module file
  - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.7_

- [x] 2. Register the module in the manifest
  - In `CharlandCustomizations.psd1`, add `'Public/AWS/SSM/SSM-Customizations.psm1'` to `NestedModules` after the S3 entry, one element per line, sorted
  - Add `'Copy-CHARSSMDocument'` to `FunctionsToExport` in sorted position
  - Bump the manifest version by one minor step
  - Run `./Scripts/Test-ManifestCompliance.ps1`
  - _Requirements: 1.5, 1.6, 10.6_

- [x] 3. Write the result helper and the selection helper
  - [x] 3.1 Add `New-SSMCopyResult` that builds the output `[PSCustomObject]` with the 11 properties in design order
    - _Requirements: 9.1, 9.2, 9.3_
  - [x] 3.2 Add `Resolve-SSMDocumentSelection`: an exact name returns as is; `*` or `?` lists owned documents with `Get-SSMDocumentList` and filters with `-clike`, sorted by name
    - Confirm the `-Filter` form against the installed AWS Tools version
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5_

- [x] 4. Write the source-reading helper
  - Add `Get-SSMSourceVersion` handling a number, `$DEFAULT`, `$LATEST` and `All`
  - For `All`, list with `Get-SSMDocumentVersionList` and sort numerically
  - Return objects with `Name`, `Version`, `VersionName`, `Content`, `DocumentType`, `DocumentFormat`, `TargetType`, `Requires`, `Status`, `Owner`, `HasAttachment`, `IsDefault`
  - Map not-found, non-owned, non-`Active` and S3-attachment cases to the errors and `Skipped` results in the design
  - _Requirements: 4.3, 4.4, 4.5, 4.6, 4.7, 5.11_

- [x] 5. Write the destination-writing helper
  - [x] 5.1 Add `Write-SSMDestinationVersion` with the per-document state object
    - Look up the destination once per document
    - Create with `New-SSMDocument` when missing
    - Fail when it exists without `-Force` and was not created in this call
    - Fail on a `DocumentType` mismatch
    - Update with `Update-SSMDocument -DocumentVersion '$LATEST'` when `-Force` is set
    - Report `Unchanged` for equal content; omit a duplicate `VersionName` and say so
    - Gate every write with `$Cmdlet.ShouldProcess`; return `WhatIf` when it is false
    - _Requirements: 5.1, 5.2, 5.5, 5.6, 5.7, 5.8, 5.9, 5.10, 8.2, 8.3_
  - [x] 5.2 Add the default-version step with `Update-SSMDocumentDefaultVersion`, skipped when the target is already default
    - Single selector: the written version. `All`: the destination version mapped from the source default
    - _Requirements: 5.2, 5.3, 5.4_

- [x] 6. Write the tag and permission helpers
  - Add `Copy-SSMDocumentTag`: read tags, drop `aws:` keys, add with `Add-SSMResourceTag`, never remove
  - Add `Copy-SSMDocumentPermission`: read the share list, drop the destination account ID with a warning, add with `Edit-SSMDocumentPermission`, never remove
  - Gate both with `ShouldProcess`
  - _Requirements: 6.1, 6.2, 6.3, 7.1, 7.2, 7.3_

- [x] 7. Write `Copy-CHARSSMDocument`
  - [x] 7.1 Add the parameter block, `CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')` and `OutputType`
    - `DocumentVersion` uses `(?-i)` in its validation pattern
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 8.1, 9.4_
  - [x] 7.2 Write the `begin` block: `Test-CHARAWSCmdlet` for `Get-SSMDocument` and `Get-STSCallerIdentity`, build both splats, resolve both account IDs, run the same-account/region/name check
    - _Requirements: 2.9, 4.1, 4.2, 4.8_
  - [x] 7.3 Write the `process` block: resolve names, reject `-NewDocumentName` with several matches, loop documents and versions, wrap each document in `try/catch`, then copy tags and permissions when requested
    - On a failed version under `All`, emit `Skipped` for the later versions of that document
    - _Requirements: 2.8, 3.6, 3.7, 5.10, 8.4, 8.5_
  - [x] 7.4 Write full comment-based help: all sections, a `.PARAMETER` per parameter, three examples (exact name, wildcard with `-DocumentVersion All`, `-WhatIf`), required IAM actions and the note on why the generic AWS parameters are not used
    - _Requirements: 4.4, 5.4, 10.1_

- [x] 8. Checkpoint: static checks
  - Parse the module, import it, and confirm `Get-Command Copy-CHARSSMDocument` works
  - Run PSScriptAnalyzer through `./Scripts/Test-CodeQuality.ps1` and fix new findings
  - Remove trailing whitespace
  - _Requirements: 10.2_

- [x] 9. Write the unit tests
  - [x] 9.1 Create `tests/src/Public/AWS/SSM/SSM-Customizations/Copy-CHARSSMDocument.Tests.ps1` (Pester v5, `-Tag 'Unit'`), mocking every AWS cmdlet and `Test-CHARAWSCmdlet` with `-ModuleName 'SSM-Customizations'`; `Get-STSCallerIdentity` returns different accounts by `ProfileName`
    - _Requirements: 10.3_
  - [x] 9.2 Selection and input tests: exact name, pattern, `*`, no match, name ordering, `-NewDocumentName` with several matches, same account/region/name, pipeline input
    - _Requirements: 2.7, 2.8, 2.9, 3.1, 3.2, 3.3, 3.4, 3.5_
  - [x] 9.3 Version tests: number, `$LATEST`, `$DEFAULT`, `All` order and default choice, version not found, owner `Amazon`, inactive version, S3 attachment
    - _Requirements: 4.3, 4.4, 4.5, 4.6, 4.7, 5.3, 5.11_
  - [x] 9.4 Destination tests: create, exists without `-Force`, update with `-Force`, `Unchanged`, duplicate `VersionName`, type conflict, destination failure then next document continues
    - _Requirements: 5.1, 5.5, 5.6, 5.7, 5.8, 5.9, 5.10, 3.7_
  - [x] 9.5 Option tests: `-IncludeTag` drops `aws:` keys, `-IncludePermission` warns on the destination ID, no call without the switches, `-WhatIf` makes no write call, source and destination splats carry the right profile and region, output has all properties
    - _Requirements: 4.2, 6.1, 6.2, 6.3, 7.1, 7.2, 7.3, 8.3, 9.1_
  - [x] 9.6 Extend `tests/src/CharlandCustomizations.psd1.Tests.ps1` to assert the new nested module and the exported function
    - _Requirements: 10.5_

- [x] 10. Checkpoint: run the new tests
  - Run `Invoke-Pester -Path ./tests/src/Public/AWS/SSM -Output Detailed` and the manifest test
  - Fix failures, then run `./Scripts/Test-ManifestCompliance.ps1` and `./Scripts/Test-CodeQuality.ps1` again
  - _Requirements: 10.2, 10.4_

- [x] 11. Update documentation
  - Add `Copy-CHARSSMDocument` to `docs/QUICK-REFERENCE.md`
  - Add its risk-based test notes to `docs/TEST-PLAN.md`
  - Add an entry for the new version to `docs/CHANGELOG.md`
  - Update the README of any directory whose files changed
  - _Requirements: 10.6_

- [x] 12. Commit
  - Commit with a signed commit and a message such as `Add Copy-CHARSSMDocument for cross-account SSM document copy`
  - Push the feature branch by name. Open no pull request unless asked
  - _Requirements: 10.2_
