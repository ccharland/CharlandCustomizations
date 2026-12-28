<#
.SYNOPSIS
    S3 helper functions for AWS account maintenance.
#>

# Load private helper functions needed by this nested module (added by Kiro, aws-common-params spec)
. "$PSScriptRoot/../../../Private/New-AWSParamSplat.ps1"
. "$PSScriptRoot/../../Test-CHARAWSCmdlet.ps1"
. "$PSScriptRoot/../../../Private/ConvertTo-CHARS3BucketErrorRecord.ps1"


function Clear-CHARS3Bucket {
    <#
    .SYNOPSIS
        Empties an S3 bucket by deleting all object versions and delete markers.

    .DESCRIPTION
        Deletes every object version and delete marker in an S3 bucket, and
        optionally the bucket itself. This is a high-impact, irreversible
        operation.

        Before any change the command validates the target and throws a
        terminating error, with nothing deleted, when:

        - BucketName breaks S3 bucket naming rules, or contains a wildcard,
          whitespace or a comma (for example an array passed to -BucketName).
          Error ID CHARS3InvalidBucketName, category InvalidArgument.
        - The bucket does not exist or cannot be read. Error ID
          CHARS3BucketNotFound, category ObjectNotFound.
        - The bucket region cannot be determined, or -Region names a different
          region than the one the bucket lives in. Error IDs
          CHARS3BucketRegionUnknown (category InvalidResult) and
          CHARS3BucketRegionMismatch (category InvalidArgument).

        When validation passes, every S3 call runs against the bucket's
        actual region.

        -WhatIf lists the bucket, its region, every object version and delete
        marker that would be deleted, and the bucket deletion when
        -DeleteBucket is given. It makes no delete calls.

        Without -Force the command asks you to type the bucket name. A wrong
        answer stops the run with a terminating error (ID
        CHARS3ConfirmationRefused, category PermissionDenied) and deletes
        nothing. The error's TargetObject is a result object with Status
        Refused.

        The command writes one result object per bucket to the success
        pipeline. Progress and plan text goes to the verbose and information
        streams, not the success pipeline. Status tells the outcomes apart:

        - Preview: -WhatIf run. Nothing was deleted. PlannedVersions,
          PlannedMarkers and BucketDeletePlanned show the plan.
        - NoChange: the bucket was already empty and nothing was deleted.
        - Success: everything planned was deleted.
        - PartialFailure: a delete failed. The command stops at the first
          failure and also writes an error (ID CHARS3PartialFailure). The
          result shows what was deleted, which delete failed (Message), how
          many versions and delete markers of the current page remain
          (RemainingVersions, RemainingMarkers), and whether more pages were
          not listed yet (ListingIncomplete). Rerun the same command: it
          lists the bucket again and deletes only what is left.
        - Refused: reported through the terminating error described above.

        This command is not safe to run unattended by an AI agent or an
        unreviewed script. Run a destructive run (no -WhatIf) only after a
        person has reviewed the -WhatIf output and approved the run outside
        the agent or automation that invokes it, for example in a change
        ticket or pull request approval. Do not let the process that plans
        the run also approve it.

    .PARAMETER BucketName
        Name of the S3 bucket to empty. Must be a single bucket name that
        follows S3 naming rules. Wildcards, whitespace and lists are rejected.

    .PARAMETER DeleteBucket
        Delete the bucket itself after emptying it.

    .PARAMETER Force
        Skips only the typed bucket-name confirmation prompt. -Force does not
        bypass target validation (name, existence, region) and does not bypass
        -WhatIf: a run with -WhatIf -Force still deletes nothing. -Force is
        not an approval. Obtain approval outside the agent or automation
        before a destructive run.

    .PARAMETER Region
        AWS region of the bucket. If specified, it must match the bucket's
        actual region or the command stops before any change. If omitted, the
        region is detected from the bucket.

    .PARAMETER ProfileName
        AWS credential profile name.

    .PARAMETER AccessKey
        AWS IAM access key for explicit credentials.

    .PARAMETER SecretKey
        AWS IAM secret key for explicit credentials.

    .PARAMETER SessionToken
        AWS session token for temporary credentials.

    .PARAMETER Credential
        Pre-built AWS credential object (AWSCredentials).

    .PARAMETER ProfileLocation
        Path to a custom AWS credential file.

    .PARAMETER EndpointUrl
        Custom AWS service endpoint URL.

    .INPUTS
        System.String. Bucket names, or objects with a BucketName property.

    .OUTPUTS
        PSCustomObject (CHAR.S3BucketClearResult). Properties: Status
        (Preview, NoChange, Success, PartialFailure), BucketName, Region,
        DeletedVersions, DeletedMarkers, FailedVersions, FailedMarkers,
        RemainingVersions, RemainingMarkers, ListingIncomplete,
        PlannedVersions, PlannedMarkers, BucketDeletePlanned, BucketDeleted,
        Message.

        BREAKING CHANGE in 1.0.0: earlier versions returned an Int32 count
        and wrote status text to the success pipeline.

    .EXAMPLE
        Clear-CHARS3Bucket -BucketName "123456789012-staging-us-east-1" -WhatIf

        Detects the bucket region and lists what would be deleted. Nothing is deleted.
        The result has Status Preview.

    .EXAMPLE
        Clear-CHARS3Bucket -BucketName "123456789012-staging-us-east-1" -Region "us-east-1" -Force

        Empties the bucket without the typed confirmation, after validation passes.
        Run this only after a person approved the -WhatIf output outside the agent.
        Check the result:

            $result = Clear-CHARS3Bucket -BucketName 'my-bucket' -Force
            if ($result.Status -eq 'PartialFailure') { 'Rerun to finish.' }

    .NOTES
        Generated by Kiro using Auto, reviewed by ccharland
        Last updated: December 2026

    .LINK
        https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$BucketName,

        [Parameter()]
        [switch]$Force,

        [Parameter()]
        [switch]$DeleteBucket,

        # AWS common parameters
        [Parameter()]
        [string]$Region,

        [Parameter()]
        [string]$ProfileName,

        [Parameter()]
        [string]$AccessKey,

        [Parameter()]
        [string]$SecretKey,

        [Parameter()]
        [string]$SessionToken,

        [Parameter()]
        [SecureString] $Credential,

        [Parameter()]
        [string]$ProfileLocation,

        [Parameter()]
        [string]$EndpointUrl
    )

    begin {
        $null = Test-CHARAWSCmdlet -Name 'Get-S3Version'

        $awsParams = New-AWSParamSplat -BoundParameters $PSBoundParameters
    }

    process {
        # Validate the target before any change. Every failure here is terminating.
        # S3 general purpose bucket naming: 3-63 chars, lowercase letters, digits, dots, hyphens,
        # starts and ends with a letter or digit, no consecutive dots, not an IP address.
        $NameIsValid = $BucketName -cmatch '^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$' -and
            $BucketName -notmatch '\.\.' -and
            $BucketName -notmatch '^\d{1,3}(\.\d{1,3}){3}$'
        if (-not $NameIsValid) {
            $Message = "BucketName '$BucketName' is not a single valid S3 bucket name. Wildcards, whitespace, lists and names that break S3 naming rules are rejected. Nothing was changed."
            $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3InvalidBucketName' -Category InvalidArgument -TargetObject $BucketName))
        }

        $BucketExists = $false
        $BucketRegion = $null
        $LookupError = $null
        try {
            $BucketExists = [bool](Test-S3Bucket -BucketName $BucketName @awsParams)
            if ($BucketExists) {
                $Location = Get-S3BucketLocation -BucketName $BucketName @awsParams
                $RawRegion = if ($null -ne $Location.Value) { [string]$Location.Value } else { [string]$Location }
                # S3 reports us-east-1 as an empty string and eu-west-1 as the legacy value EU.
                $BucketRegion = switch ($RawRegion) {
                    ''      { 'us-east-1' }
                    'EU'    { 'eu-west-1' }
                    default { $RawRegion }
                }
            }
        }
        catch {
            $LookupError = $_.Exception.Message
        }

        if ($LookupError) {
            $Message = "Could not read bucket '$BucketName' or its region: $LookupError Nothing was changed."
            $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3BucketRegionUnknown' -Category InvalidResult -TargetObject $BucketName))
        }
        if (-not $BucketExists) {
            $Message = "Bucket '$BucketName' does not exist or is not accessible with these credentials. Nothing was changed."
            $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3BucketNotFound' -Category ObjectNotFound -TargetObject $BucketName))
        }
        if (-not $BucketRegion) {
            $Message = "Could not determine the region of bucket '$BucketName'. Nothing was changed."
            $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3BucketRegionUnknown' -Category InvalidResult -TargetObject $BucketName))
        }
        if ($Region -and $Region -ne $BucketRegion) {
            $Message = "Bucket '$BucketName' is in region '$BucketRegion', but -Region is '$Region'. Nothing was changed."
            $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3BucketRegionMismatch' -Category InvalidArgument -TargetObject $BucketName))
        }

        # Run every later S3 call in the bucket's actual region.
        $bucketParams = $awsParams.Clone()
        $bucketParams.Region = $BucketRegion

        if (-not $Force -and -not $WhatIfPreference) {
            Write-Warning "This will permanently delete all objects and versions in bucket '$BucketName' in region '$BucketRegion'."
            Write-Warning 'This action is irreversible.'
            $Confirmation = Read-Host 'Type the bucket name to confirm'
            if ($Confirmation -ne $BucketName) {
                $Refused = [PSCustomObject]@{
                    PSTypeName      = 'CHAR.S3BucketClearResult'
                    Status          = 'Refused'
                    BucketName      = $BucketName
                    Region          = $BucketRegion
                    DeletedVersions = 0
                    DeletedMarkers  = 0
                    BucketDeleted   = $false
                }
                $Message = "Confirmation for bucket '$BucketName' did not match. Nothing was deleted."
                $PSCmdlet.ThrowTerminatingError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3ConfirmationRefused' -Category PermissionDenied -TargetObject $Refused))
            }
        }

        $Preview = [bool]$WhatIfPreference
        $DeletedVersions = 0
        $DeletedMarkers = 0
        $PlannedVersions = 0
        $PlannedMarkers = 0
        $FailedVersions = 0
        $FailedMarkers = 0
        $RemainingVersions = 0
        $RemainingMarkers = 0
        $BucketDeleted = $false
        $ListingIncomplete = $false
        $FailureMessage = $null
        $KeyMarker = $null
        $VersionIdMarker = $null

        $PlanText = "Bucket '$BucketName' in region '$BucketRegion'"
        if ($DeleteBucket) { $PlanText += ', then delete the bucket' }
        Write-Information $PlanText
        Write-Verbose "Emptying bucket '$BucketName' in $BucketRegion."

        do {
            $Params = @{
                BucketName = $BucketName
                MaxKey     = 1000
            }
            if ($KeyMarker) {
                $Params.KeyMarker = $KeyMarker
                $Params.VersionIdMarker = $VersionIdMarker
            }

            try {
                $Response = Get-S3Version @Params @bucketParams -ErrorAction Stop
            }
            catch {
                $FailureMessage = "Failed to list versions in s3://${BucketName}: $($_.Exception.Message)"
                $ListingIncomplete = $true
                break
            }

            # One work list per listed page: object versions first, then delete markers.
            $Work = @(
                foreach ($Version in $Response.Versions) { [PSCustomObject]@{ Kind = 'Version'; Key = $Version.Key; VersionId = $Version.VersionId } }
                foreach ($Marker in $Response.DeleteMarkers) { [PSCustomObject]@{ Kind = 'Marker'; Key = $Marker.Key; VersionId = $Marker.VersionId } }
            )

            for ($i = 0; $i -lt $Work.Count; $i++) {
                $Item = $Work[$i]
                $Action = if ($Item.Kind -eq 'Version') { 'Delete object version' } else { 'Delete delete marker' }
                $Target = "s3://$BucketName/$($Item.Key) (VersionId: $($Item.VersionId), Region: $BucketRegion)"
                if (-not $PSCmdlet.ShouldProcess($Target, $Action)) {
                    if ($Preview) {
                        if ($Item.Kind -eq 'Version') { $PlannedVersions++ } else { $PlannedMarkers++ }
                    }
                    continue
                }
                try {
                    Remove-S3Object -BucketName $BucketName -Key $Item.Key -VersionId $Item.VersionId @bucketParams -Force -ErrorAction Stop
                    if ($Item.Kind -eq 'Version') { $DeletedVersions++ } else { $DeletedMarkers++ }
                }
                catch {
                    # Stop at the first failure. A rerun lists the bucket again and deletes only what is left.
                    $FailureMessage = "Failed to delete ${Target}: $($_.Exception.Message)"
                    if ($Item.Kind -eq 'Version') { $FailedVersions++ } else { $FailedMarkers++ }
                    $Left = @($Work[$i..($Work.Count - 1)])
                    $RemainingVersions = @($Left | Where-Object Kind -eq 'Version').Count
                    $RemainingMarkers = @($Left | Where-Object Kind -eq 'Marker').Count
                    $ListingIncomplete = [bool]$Response.IsTruncated
                    break
                }
            }
            if ($FailureMessage) { break }

            $KeyMarker = $Response.NextKeyMarker
            $VersionIdMarker = $Response.NextVersionIdMarker
        } while ($Response.IsTruncated)

        Write-Verbose "Deleted $DeletedVersions version(s) and $DeletedMarkers delete marker(s) from '$BucketName'."

        if ($DeleteBucket -and -not $FailureMessage) {
            if ($PSCmdlet.ShouldProcess("s3://$BucketName (Region: $BucketRegion)", 'Delete bucket')) {
                try {
                    Remove-S3Bucket -BucketName $BucketName @bucketParams -Force -ErrorAction Stop
                    $BucketDeleted = $true
                    Write-Verbose "Bucket '$BucketName' deleted."
                }
                catch {
                    $FailureMessage = "Failed to delete bucket s3://${BucketName}: $($_.Exception.Message)"
                }
            }
        }

        $Status = if ($FailureMessage) { 'PartialFailure' }
        elseif ($Preview) { 'Preview' }
        elseif ($DeletedVersions + $DeletedMarkers -gt 0 -or $BucketDeleted) { 'Success' }
        else { 'NoChange' }

        $Result = [PSCustomObject]@{
            PSTypeName          = 'CHAR.S3BucketClearResult'
            Status              = $Status
            BucketName          = $BucketName
            Region              = $BucketRegion
            DeletedVersions     = $DeletedVersions
            DeletedMarkers      = $DeletedMarkers
            FailedVersions      = $FailedVersions
            FailedMarkers       = $FailedMarkers
            RemainingVersions   = $RemainingVersions
            RemainingMarkers    = $RemainingMarkers
            ListingIncomplete   = $ListingIncomplete
            PlannedVersions     = $PlannedVersions
            PlannedMarkers      = $PlannedMarkers
            BucketDeletePlanned = [bool]($Preview -and $DeleteBucket)
            BucketDeleted       = $BucketDeleted
            Message             = $FailureMessage
        }
        $Result

        if ($Status -eq 'PartialFailure') {
            $Message = "$FailureMessage The run is incomplete: $DeletedVersions version(s) and $DeletedMarkers delete marker(s) were deleted. Rerun the same command to delete only what remains."
            $PSCmdlet.WriteError((ConvertTo-CHARS3BucketErrorRecord -Message $Message -ErrorId 'CHARS3PartialFailure' -Category WriteError -TargetObject $Result))
        }
    }
}

Export-ModuleMember -Function 'Clear-CHARS3Bucket'
