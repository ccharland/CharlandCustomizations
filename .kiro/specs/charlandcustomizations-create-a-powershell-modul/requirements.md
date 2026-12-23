# Requirements Document

## Introduction

This feature adds a nested PowerShell module, `SSM-Customizations.psm1`, to CharlandCustomizations. Its first function, `Copy-CHARSSMDocument`, copies AWS Systems Manager (SSM) documents from one account and region to another account and region. The operator names the document (or a wildcard pattern), optionally picks which version to copy, and gives the source and destination profile/region pairs. The function reads from the source and creates the documents in the destination.

The function follows the project conventions: `Verb-CHARNoun` singular naming, `Test-CHARAWSCmdlet` for cmdlet validation, `SupportsShouldProcess`, and `[PSCustomObject]` output. It is modelled on `Config-Operations.psm1` under `src/CharlandCustomizations/Public/AWS/Config/`.

## Glossary

- **SSM_Module**: The nested module file `SSM-Customizations.psm1` at `src/CharlandCustomizations/Public/AWS/SSM/`.
- **SSM_Document**: An AWS Systems Manager document (Command, Automation, Session, Package, Policy, etc.) identified by name within one account and region.
- **Source**: The account and region (selected by `SourceProfile` and `SourceRegion`) that holds the documents to copy.
- **Destination**: The account and region (selected by `DestinationProfile` and `DestinationRegion`) that receives the copies.
- **Document_Content**: The document body (JSON or YAML text) plus its `DocumentType`, `DocumentFormat`, `TargetType`, `VersionName`, `Requires` and `Attachments` metadata, and tags.
- **Customer_Document**: An SSM_Document owned by the calling account. AWS-owned (`Amazon`) and shared-from-other-account documents are not Customer_Documents.
- **Name_Pattern**: A `DocumentName` value that may contain the wildcard characters `*` and `?`, matched case-sensitively as SSM names are, using the PowerShell `-clike` operator.
- **Version_Selector**: The `DocumentVersion` value: a version number, `$DEFAULT`, `$LATEST` or `All`.
- **Operator**: A PowerShell user running CharlandCustomizations functions.

## Requirements

### Requirement 1: Module File Structure and Registration

**User Story:** As an operator, I want the SSM functions in a nested module that matches the other AWS domains, so that they load and export like the rest of CharlandCustomizations.

#### Acceptance Criteria

1. THE SSM_Module SHALL exist as a single `.psm1` file at `src/CharlandCustomizations/Public/AWS/SSM/SSM-Customizations.psm1`.
2. THE SSM_Module SHALL dot-source `Test-CHARAWSCmdlet.ps1` and the private helper file `Private/SSMPrivateFunctions.ps1` using relative paths from the module location. (`New-AWSParamSplat.ps1` is not used; see 4.2.)
3. THE SSM_Module SHALL include file-level comment-based help with Synopsis, Description and Notes sections.
4. THE SSM_Module SHALL end with an `Export-ModuleMember -Function` list that is sorted alphabetically with one element per line.
5. THE module manifest `CharlandCustomizations.psd1` SHALL list `Public/AWS/SSM/SSM-Customizations.psm1` in `NestedModules` and `Copy-CHARSSMDocument` in `FunctionsToExport`, both in sorted order.
6. WHEN the root module is imported, THE exported command list SHALL include `Copy-CHARSSMDocument`.
7. THE `src/CharlandCustomizations/Public/AWS/SSM/` directory SHALL contain a `README.md` describing its files.

### Requirement 2: Function Parameters

**User Story:** As an operator, I want to name the document, the version, the source and the destination in one call, so that I can copy documents without changing my session defaults.

#### Acceptance Criteria

1. THE `Copy-CHARSSMDocument` function SHALL accept a mandatory `[string]` parameter `DocumentName` that is validated as non-empty and accepts a Name_Pattern.
2. THE function SHALL accept mandatory `[string]` parameters `SourceProfile`, `SourceRegion`, `DestinationProfile` and `DestinationRegion`.
3. THE function SHALL accept an optional `[string]` parameter `DocumentVersion` that defaults to `$DEFAULT` and is validated as a positive integer, `$DEFAULT`, `$LATEST` or `All`.
4. THE function SHALL accept an optional `[string]` parameter `NewDocumentName` that defaults to the source document name and sets the name used in the Destination.
5. THE function SHALL accept optional `[switch]` parameters `Force`, `IncludeTag` and `IncludePermission`, described in Requirements 5, 6 and 7.
6. THE function SHALL NOT use the generic `ProfileName`/`Region` AWS common parameters, because two independent credential contexts are required.
7. WHEN `DocumentName` is supplied through the pipeline by property name, THE function SHALL process each value against the same Source and Destination.
8. WHEN `NewDocumentName` is supplied and `DocumentName` resolves to more than one document, THE function SHALL stop with a terminating error before any write call.
9. WHEN the Source and the Destination resolve to the same account and the same region and the resolved destination name equals the source name, THE function SHALL stop with a terminating error before any write call.

### Requirement 3: Resolving Documents (Wildcard and All)

**User Story:** As an operator, I want to copy one document, several by pattern, or every document I own, so that I can move a whole set in one call.

#### Acceptance Criteria

1. WHEN `DocumentName` contains no wildcard character, THE function SHALL treat it as one exact name.
2. WHEN `DocumentName` contains `*` or `?`, THE function SHALL list the Source documents with `Get-SSMDocumentList` filtered to `Owner` of `Self` and SHALL select those whose names match the Name_Pattern.
3. WHEN `DocumentName` is `*`, THE function SHALL select every Customer_Document in the Source.
4. IF a Name_Pattern matches no Customer_Document, THEN THE function SHALL write a non-terminating error naming the pattern, the source profile and the source region, and SHALL make no call to the Destination.
5. THE function SHALL process matched documents in ascending name order and SHALL emit one result per document, and one result per version when `DocumentVersion` is `All`.
6. WHEN a Name_Pattern resolves to more than one document, THE function SHALL write the match count with `Write-Verbose` before the first write call.
7. IF processing one matched document fails, THEN THE function SHALL record `Failed` for that document and SHALL continue with the next.

### Requirement 4: Reading the Source Document and Selecting Versions

**User Story:** As an operator, I want the function to read the version I ask for exactly as it exists in the source, so that the copy matches the original.

#### Acceptance Criteria

1. THE function SHALL call `Test-CHARAWSCmdlet` once for the first cmdlet used from the `AWS.Tools.SimpleSystemsManagement` module and once for the first cmdlet used from the `AWS.Tools.SecurityToken` module, before the first AWS call.
2. THE function SHALL build one splat for the Source from `SourceProfile` and `SourceRegion`, and one for the Destination from `DestinationProfile` and `DestinationRegion`, each a plain hashtable of `ProfileName` and `Region`. `New-AWSParamSplat` is not used because it accepts only one `$PSBoundParameters` dictionary.
3. WHEN `DocumentVersion` is a number, `$DEFAULT` or `$LATEST`, THE function SHALL read that one version with `Get-SSMDocument` and its metadata with `Get-SSMDocumentDescription`.
4. WHEN `DocumentVersion` is `All`, THE function SHALL list versions with `Get-SSMDocumentVersionList` and SHALL read each one with `Get-SSMDocument`.
5. IF the requested document or version does not exist in the Source, THEN THE function SHALL write a non-terminating error naming the document, version, source profile and source region, and SHALL make no call to the Destination for that document.
6. IF the document is not a Customer_Document in the Source, THEN THE function SHALL write a non-terminating error stating that only documents owned by the source account can be copied.
7. IF a version `Status` is not `Active`, THEN THE function SHALL skip that version and report its status in `Message`.
8. THE function SHALL resolve the source and destination account IDs with `Get-STSCallerIdentity` and SHALL include them in output and messages.

### Requirement 5: Creating and Updating the Destination Document

**User Story:** As an operator, I want each copy created in the destination with the same type, format and content, so that it behaves the same way there.

#### Acceptance Criteria

1. WHEN the document does not exist in the Destination, THE function SHALL create it with `New-SSMDocument`, passing the Source `Content`, `DocumentType`, `DocumentFormat`, `TargetType`, `VersionName` and `Requires` where the Source defines them.
2. WHEN `DocumentVersion` is a single version, THE function SHALL create or update the Destination with only that version's content, and SHALL make it the Destination default version.
3. WHEN `DocumentVersion` is `All` and the document does not exist in the Destination, THE function SHALL create it from the lowest Source version, then add each later Source version in ascending order with `Update-SSMDocument`, and SHALL set the Destination default to the content that is the Source default version.
4. THE function SHALL state in help and in `Message` that Destination version numbers are assigned by SSM and may differ from the Source numbers, and SHALL preserve `VersionName` when the Source has one.
5. WHEN the document already exists in the Destination and `Force` is not set, THE function SHALL write a non-terminating error naming the existing document and SHALL NOT modify it.
6. WHEN the document already exists in the Destination and `Force` is set, THE function SHALL add each selected version with `Update-SSMDocument` using `DocumentVersion` of `$LATEST`, then set the version that holds the selected default content as default with `Update-SSMDocumentDefaultVersion`.
7. WHEN `Force` is set and a version's content equals the content of the latest Destination version, THE function SHALL make no write call for it and SHALL report `Unchanged`.
8. WHEN `Force` is set and a `VersionName` already exists in the Destination document, THE function SHALL omit `VersionName` for that update and SHALL state the omission in `Message`.
9. THE function SHALL treat a Destination `DocumentType` that differs from the Source type as a conflict and SHALL write a non-terminating error instead of updating.
10. IF an AWS call to the Destination fails, THEN THE function SHALL write an error that includes the document name, destination profile, destination region and the AWS error message.
11. WHEN the Source version has `Attachments` that reference an S3 location, THE function SHALL write a non-terminating error stating attachment copying is not supported and SHALL NOT create or update the Destination document for that document.

### Requirement 6: Tags

**User Story:** As an operator, I want to carry tags across when I choose to, so that the copy keeps its cost and ownership labels.

#### Acceptance Criteria

1. WHEN `IncludeTag` is set, THE function SHALL read the Source tags with `Get-SSMResourceTag` and apply them to the Destination document with `Add-SSMResourceTag`, excluding keys that begin with `aws:`.
2. WHEN `IncludeTag` is not set, THE function SHALL apply no tags from the Source.
3. WHEN `IncludeTag` is set and the Destination document already exists, THE function SHALL add or update the Source tags and SHALL NOT remove tags that exist only in the Destination.

### Requirement 7: Document Permissions

**User Story:** As an operator, I want to optionally carry over the sharing list, so that the destination document is shared the same way.

#### Acceptance Criteria

1. WHEN `IncludePermission` is set, THE function SHALL read the Source sharing list with `Get-SSMDocumentPermission` and apply it to the Destination with `Edit-SSMDocumentPermission`.
2. WHEN `IncludePermission` is not set, THE function SHALL NOT change sharing on the Destination document, and a newly created Destination document SHALL be private.
3. THE function SHALL write a warning when `IncludePermission` is set and the Source shares with the Destination account ID, because that entry is redundant.

### Requirement 8: Safe Operation

**User Story:** As an operator, I want `-WhatIf` and confirmation on write operations, so that I do not change an account by mistake, especially when a wildcard selects many documents.

#### Acceptance Criteria

1. THE function SHALL declare `[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]`.
2. THE function SHALL gate every write call (`New-SSMDocument`, `Update-SSMDocument`, `Update-SSMDocumentDefaultVersion`, `Add-SSMResourceTag`, `Edit-SSMDocumentPermission`) behind `$PSCmdlet.ShouldProcess` with the Destination account ID, region, document name and version in the target text.
3. WHEN `-WhatIf` is supplied, THE function SHALL make no write call, SHALL still read the Source and the Destination, and SHALL emit results with `Action` of `WhatIf`.
4. THE function SHALL make no call that deletes or modifies the Source document.
5. THE function SHALL NOT write document content, credentials or tokens to the log or output streams; verbose messages SHALL name only the document, version, account ID and region.

### Requirement 9: Output

**User Story:** As an operator, I want one result object per document and version, so that I can see and filter what happened.

#### Acceptance Criteria

1. THE function SHALL emit one `[PSCustomObject]` per copied document version with the properties `DocumentName`, `NewDocumentName`, `SourceAccountId`, `SourceRegion`, `SourceVersion`, `DestinationAccountId`, `DestinationRegion`, `DestinationVersion`, `DocumentType`, `Action` and `Message`.
2. THE `Action` property SHALL be one of `Created`, `Updated`, `Unchanged`, `Skipped`, `WhatIf` or `Failed`.
3. WHEN a document or version is skipped or fails, THE function SHALL still emit a result object with `Action` set to `Skipped` or `Failed` and the reason in `Message`.
4. THE function SHALL declare `[OutputType([PSCustomObject])]`.

### Requirement 10: Quality, Tests and Documentation

**User Story:** As a maintainer, I want the new function tested and documented to project standards, so that it passes CI and stays maintainable.

#### Acceptance Criteria

1. THE function SHALL include comment-based help with `.SYNOPSIS`, `.DESCRIPTION`, a `.PARAMETER` entry per parameter, `.INPUTS`, `.OUTPUTS`, at least three `.EXAMPLE` entries (one exact name, one wildcard with `-DocumentVersion All`, one `-WhatIf`), `.NOTES` with the Kiro attribution line and the month and year, and `.LINK`.
2. THE SSM_Module code SHALL pass `./Scripts/Test-CodeQuality.ps1` and `./Scripts/Test-ManifestCompliance.ps1` with no new errors.
3. THE repository SHALL contain `tests/src/Public/AWS/SSM/SSM-Customizations/Copy-CHARSSMDocument.Tests.ps1` in Pester v5 style that mocks all AWS cmdlets.
4. THE tests SHALL cover: create in a new destination, existing document without `Force`, existing document with `Force` (update and unchanged), source not found, specific version not found, AWS-owned source, inactive version, same account/region/name rejection, `-WhatIf` making no write call, wildcard matching several documents, `*` matching all, wildcard with no match, `NewDocumentName` with several matches rejected, `DocumentVersion` of a number, `$LATEST` and `All` (order and default selection), duplicate `VersionName` omission, `IncludeTag`, `IncludePermission`, pipeline input, one document failing while the next continues, and that source and destination splats receive the correct profile and region.
5. THE manifest test SHALL be updated so the exported function and the new nested module are asserted.
6. THE repository SHALL update `docs/QUICK-REFERENCE.md`, `docs/TEST-PLAN.md` and `docs/CHANGELOG.md`, and bump the manifest version by a minor increment.

## Out of Scope

- Copying documents that are AWS-owned or shared from other accounts.
- Copying document attachments stored in S3.
- Deleting documents in the Source or the Destination.
- Keeping Destination version numbers identical to Source version numbers (SSM assigns them).
- Syncing deletions or removing Destination tags and permissions that do not exist in the Source.
