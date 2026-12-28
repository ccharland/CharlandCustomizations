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

# SIG # Begin signature block
# MIIgzAYJKoZIhvcNAQcCoIIgvTCCILkCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCB4tJYlMr7A9riu
# CoRF1NFY6uAB5Qxa4CEfeUy5c4txCKCCG1gwggN5MIIC/qADAgECAhAcz51nzeIZ
# /xLZmv82guWnMAoGCCqGSM49BAMDMHwxCzAJBgNVBAYTAlVTMQ4wDAYDVQQIDAVU
# ZXhhczEQMA4GA1UEBwwHSG91c3RvbjEYMBYGA1UECgwPU1NMIENvcnBvcmF0aW9u
# MTEwLwYDVQQDDChTU0wuY29tIFJvb3QgQ2VydGlmaWNhdGlvbiBBdXRob3JpdHkg
# RUNDMB4XDTE5MDMwNzE5MzU0N1oXDTM0MDMwMzE5MzU0N1oweDELMAkGA1UEBhMC
# VVMxDjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3VzdG9uMREwDwYDVQQKDAhT
# U0wgQ29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNpZ25pbmcgSW50ZXJtZWRp
# YXRlIENBIEVDQyBSMjB2MBAGByqGSM49AgEGBSuBBAAiA2IABOpt7gyJbfdl1TyX
# rJy6JZGueJwq39d2z/FOJTbnNRuYrlS823MWKvLp+ziKPRCumlXWYiCS5X0xZxWv
# 2FIxsD9Tf7tCm8JcqSsa6W8uRyjXT+yEBglVRcOJGZiIjeFxJKOCAUcwggFDMBIG
# A1UdEwEB/wQIMAYBAf8CAQAwHwYDVR0jBBgwFoAUgtGFczDnNQTTjgKS++Wk0cQh
# 6M0weAYIKwYBBQUHAQEEbDBqMEYGCCsGAQUFBzAChjpodHRwOi8vd3d3LnNzbC5j
# b20vcmVwb3NpdG9yeS9TU0xjb20tUm9vdENBLUVDQy0zODQtUjEuY3J0MCAGCCsG
# AQUFBzABhhRodHRwOi8vb2NzcHMuc3NsLmNvbTARBgNVHSAECjAIMAYGBFUdIAAw
# EwYDVR0lBAwwCgYIKwYBBQUHAwMwOwYDVR0fBDQwMjAwoC6gLIYqaHR0cDovL2Ny
# bHMuc3NsLmNvbS9zc2wuY29tLWVjYy1Sb290Q0EuY3JsMB0GA1UdDgQWBBQyeLEO
# kNtGzxrPtmMRbf4w52dUMDAOBgNVHQ8BAf8EBAMCAYYwCgYIKoZIzj0EAwMDaQAw
# ZgIxAIZwNaUUH2Oi1OfK9PES0J4Ay3EIm1mAOjpxEHItL3pSmV+5tJ/iQQqK2Dwg
# evkxFQIxAIHLuf6CWo8Wvxn2XZR/+3do0Q/XjqQSbfhJlqwRUVPlxUz5aK1vpJwv
# LRHaPzhzXTCCA8AwggNHoAMCAQICEFEd7vPtDKtYV7OYcsTNL88wCgYIKoZIzj0E
# AwMweDELMAkGA1UEBhMCVVMxDjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3Vz
# dG9uMREwDwYDVQQKDAhTU0wgQ29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNp
# Z25pbmcgSW50ZXJtZWRpYXRlIENBIEVDQyBSMjAeFw0yNjA4MDcxOTA3NTdaFw0y
# NzExMDgxOTA3NTdaMHkxCzAJBgNVBAYTAlVTMRYwFAYDVQQIDA1OZXcgSGFtcHNo
# aXJlMRQwEgYDVQQHDAtOZXcgSXBzd2ljaDEdMBsGA1UECgwUQ2hyaXN0b3BoZXIg
# Q2hhcmxhbmQxHTAbBgNVBAMMFENocmlzdG9waGVyIENoYXJsYW5kMHYwEAYHKoZI
# zj0CAQYFK4EEACIDYgAEnBTifag8qbU07/B2aFtw7h3deXWsME/+F18vvlqQOnQg
# 5YNQyYRisw1XkwtXq2m1AMiqAddMEVOkmxIi71eYqVi87p/RQct3k/HuXi/clk4C
# YqaYFCEpq7tFMUDd8cUCo4IBkzCCAY8wDAYDVR0TAQH/BAIwADAfBgNVHSMEGDAW
# gBQyeLEOkNtGzxrPtmMRbf4w52dUMDB5BggrBgEFBQcBAQRtMGswRwYIKwYBBQUH
# MAKGO2h0dHA6Ly9jZXJ0LnNzbC5jb20vU1NMY29tLVN1YkNBLWNvZGVTaWduaW5n
# LUVDQy0zODQtUjIuY2VyMCAGCCsGAQUFBzABhhRodHRwOi8vb2NzcHMuc3NsLmNv
# bTBRBgNVHSAESjBIMAgGBmeBDAEEATA8BgwrBgEEAYKpMAEDAwEwLDAqBggrBgEF
# BQcCARYeaHR0cHM6Ly93d3cuc3NsLmNvbS9yZXBvc2l0b3J5MBMGA1UdJQQMMAoG
# CCsGAQUFBwMDMEwGA1UdHwRFMEMwQaA/oD2GO2h0dHA6Ly9jcmxzLnNzbC5jb20v
# U1NMY29tLVN1YkNBLWNvZGVTaWduaW5nLUVDQy0zODQtUjIuY3JsMB0GA1UdDgQW
# BBRaKfdK1zqVgfdqPHp69Ump7V7QDjAOBgNVHQ8BAf8EBAMCB4AwCgYIKoZIzj0E
# AwMDZwAwZAIwfyXRtBRHbkmoEP6vHjnUe6Xb6WUcfzZ+r2mFqz3pxpokqXkdYfbn
# ySinlBy2oScEAjAmFdwaA7/yG/M+bPD8UviQ9p13KC3R2X1eXbRlCoRwLwdKSF89
# FQPG4jtmL9FPIawwggaCMIIEaqADAgECAhA2wrC9fBs656Oz3TbLyXVoMA0GCSqG
# SIb3DQEBDAUAMIGIMQswCQYDVQQGEwJVUzETMBEGA1UECBMKTmV3IEplcnNleTEU
# MBIGA1UEBxMLSmVyc2V5IENpdHkxHjAcBgNVBAoTFVRoZSBVU0VSVFJVU1QgTmV0
# d29yazEuMCwGA1UEAxMlVVNFUlRydXN0IFJTQSBDZXJ0aWZpY2F0aW9uIEF1dGhv
# cml0eTAeFw0yMTAzMjIwMDAwMDBaFw0zODAxMTgyMzU5NTlaMFcxCzAJBgNVBAYT
# AkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLjAsBgNVBAMTJVNlY3RpZ28g
# UHVibGljIFRpbWUgU3RhbXBpbmcgUm9vdCBSNDYwggIiMA0GCSqGSIb3DQEBAQUA
# A4ICDwAwggIKAoICAQCIndi5RWedHd3ouSaBmlRUwHxJBZvMWhUP2ZQQRLRBQIF3
# FJmp1OR2LMgIU14g0JIlL6VXWKmdbmKGRDILRxEtZdQnOh2qmcxGzjqemIk8et8s
# E6J+N+Gl1cnZocew8eCAawKLu4TRrCoqCAT8uRjDeypoGJrruH/drCio28aqIVEn
# 45NZiZQI7YYBex48eL78lQ0BrHeSmqy1uXe9xN04aG0pKG9ki+PC6VEfzutu6Q3I
# cZZfm00r9YAEp/4aeiLhyaKxLuhKKaAdQjRaf/h6U13jQEV1JnUTCm511n5avv4N
# +jSVwd+Wb8UMOs4netapq5Q/yGyiQOgjsP/JRUj0MAT9YrcmXcLgsrAimfWY3MzK
# m1HCxcquinTqbs1Q0d2VMMQyi9cAgMYC9jKc+3mW62/yVl4jnDcw6ULJsBkOkrcP
# LUwqj7poS0T2+2JMzPP+jZ1h90/QpZnBkhdtixMiWDVgh60KmLmzXiqJc6lGwqoU
# qpq/1HVHm+Pc2B6+wCy/GwCcjw5rmzajLbmqGygEgaj/OLoanEWP6Y52Hflef3XL
# vYnhEY4kSirMQhtberRvaI+5YsD3XVxHGBjlIli5u+NrLedIxsE88WzKXqZjj9Zi
# 5ybJL2WjeXuOTbswB7XjkZbErg7ebeAQUQiS/uRGZ58NHs57ZPUfECcgJC+v2wID
# AQABo4IBFjCCARIwHwYDVR0jBBgwFoAUU3m/WqorSs9UgOHYm8Cd8rIDZsswHQYD
# VR0OBBYEFPZ3at0//QET/xahbIICL9AKPRQlMA4GA1UdDwEB/wQEAwIBhjAPBgNV
# HRMBAf8EBTADAQH/MBMGA1UdJQQMMAoGCCsGAQUFBwMIMBEGA1UdIAQKMAgwBgYE
# VR0gADBQBgNVHR8ESTBHMEWgQ6BBhj9odHRwOi8vY3JsLnVzZXJ0cnVzdC5jb20v
# VVNFUlRydXN0UlNBQ2VydGlmaWNhdGlvbkF1dGhvcml0eS5jcmwwNQYIKwYBBQUH
# AQEEKTAnMCUGCCsGAQUFBzABhhlodHRwOi8vb2NzcC51c2VydHJ1c3QuY29tMA0G
# CSqGSIb3DQEBDAUAA4ICAQAOvmVB7WhEuOWhxdQRh+S3OyWM637ayBeR7djxQ8Si
# hTnLf2sABFoB0DFR6JfWS0snf6WDG2gtCGflwVvcYXZJJlFfym1Doi+4PfDP8s0c
# qlDmdfyGOwMtGGzJ4iImyaz3IBae91g50QyrVbrUoT0mUGQHbRcF57olpfHhQESt
# z5i6hJvVLFV/ueQ21SM99zG4W2tB1ExGL98idX8ChsTwbD/zIExAopoe3l6JrzJt
# Pxj8V9rocAnLP2C8Q5wXVVZcbw4x4ztXLsGzqZIiRh5i111TW7HV1AtsQa6vXy63
# 3vCAbAOIaKcLAo/IU7sClyZUk62XD0VUnHD+YvVNvIGezjM6CRpcWed/ODiptK+e
# vDKPU2K6synimYBaNH49v9Ih24+eYXNtI38byt5kIvh+8aW88WThRpv8lUJKaPn3
# 7+YHYafob9Rg7LyTrSYpyZoBmwRWSE4W6iPjB7wJjJpH29308ZkpKKdpkiS9WNsf
# /eeUtvRrtIEiSJHN899L1P4l6zKVsdrUu1FX1T/ubSrsxrYJD+3f3aKg6yxdbugo
# t06YwGXXiy5UUGZvOu3lXlxA+fC13dQ5OlL2gIb5lmF6Ii8+CQOYDwXM+yd9dbmo
# cQsHjcRPsccUd5E9FiswEqORvz8g3s+jR3SFCgXhN4wz7NgAnOgpCdUo4uDyllU9
# PzCCBqcwggSPoAMCAQICEQCQrAhyIP3Fp8RrXMcN9z0GMA0GCSqGSIb3DQEBDAUA
# MFcxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLjAsBgNV
# BAMTJVNlY3RpZ28gUHVibGljIFRpbWUgU3RhbXBpbmcgUm9vdCBSNDYwHhcNMjYw
# MzI1MDAwMDAwWhcNNDEwMzI0MjM1OTU5WjBVMQswCQYDVQQGEwJHQjEYMBYGA1UE
# ChMPU2VjdGlnbyBMaW1pdGVkMSwwKgYDVQQDEyNTZWN0aWdvIFB1YmxpYyBUaW1l
# IFN0YW1waW5nIENBIFI0MTCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIB
# AK7kSqIBrYIcYvlmLVuaA8zw1RfBhkn4G1CoemzjcYtML6yNUvKmwGH7y6/5MuSC
# 1UYP/+9KYDSqvMQt/1hEKHYxMAD9oZpBkoaDQFEKbOJHelsKe+BaO0ZcENTKfePc
# raVkA7wrGAW2XHA5gQCQv4IKori/3PNOXxnDMOk8yIMgVrlMeTxqfWJ4XkjT1xc2
# s9DD7URHWWJOFobTPoWs6mrDFlaY9FlAHDYTfbzvxQHVsvRmn3W+5ZmCwyk02I8K
# gGPT/UX4sTz41GiR+ppwUjQXa1+2tEHZbsdAKUtH3OPEVtZvlt7atx4h83IdRR8o
# Yi8wjY3OjFKXFecWpQbzzsPxbUKPwMWiTrzwkrFa8dH/1pDKRJt371W62PfqKPay
# Cr/XbnBOlRn8CALSmHnRtGzuAWtTJpcT3BKw6oy8IIL6wSbu938F6ZIbRNIc1dKb
# IJtr4ULN6R5ZfTdNEhwXctqp3RHDbg4fuOl6LjNoaFwjud92EEDhzxFJzE1jqN4c
# sceZIwxOT1aqfsfh0uFQE/lgTBuBs3i6/WL2W1OceWLy3XEdXRK1f0EWCuea6dNf
# X2RRdjUfk5EltFnJkN2+bWhnK14OPRKcyjOv5hKZ0iV4NRNd1+hjtva1rPyzb5Bs
# 7EvFxqEQhgZbOq7qH3nm0rBwA0dxniBOYCFPdu246JCxAgMBAAGjggFuMIIBajAf
# BgNVHSMEGDAWgBT2d2rdP/0BE/8WoWyCAi/QCj0UJTAdBgNVHQ4EFgQUOnSlDGfG
# QlDC/bX8x7spNIL0erkwDgYDVR0PAQH/BAQDAgGGMBIGA1UdEwEB/wQIMAYBAf8C
# AQAwEwYDVR0lBAwwCgYIKwYBBQUHAwgwIwYDVR0gBBwwGjAIBgZngQwBBAIwDgYM
# KwYBBAGyMQECAQMIMEwGA1UdHwRFMEMwQaA/oD2GO2h0dHA6Ly9jcmwuc2VjdGln
# by5jb20vU2VjdGlnb1B1YmxpY1RpbWVTdGFtcGluZ1Jvb3RSNDYuY3JsMHwGCCsG
# AQUFBwEBBHAwbjBHBggrBgEFBQcwAoY7aHR0cDovL2NydC5zZWN0aWdvLmNvbS9T
# ZWN0aWdvUHVibGljVGltZVN0YW1waW5nUm9vdFI0Ni5wN2MwIwYIKwYBBQUHMAGG
# F2h0dHA6Ly9vY3NwLnNlY3RpZ28uY29tMA0GCSqGSIb3DQEBDAUAA4ICAQAy3lJH
# ZvGeA2b43yhzoarvobHVzbfl+RfuPDwej0wCQkYAN6scTt2GwFe22qbOCv/tllqF
# lLKQZE+E9jVyuPTbyQHwrM7R0oLapAEDC1+CowsqSRf/ptira5Pfd4PoHICnb9co
# PQtyZmHSQp5y9IGvqWf1qNfq7V2fHZ8DvEQrLUzeoGF9BJRYu2OzacW3QQtUum3N
# OVf0gPRwv6I4991uhncJ6VP4lcpUpHZKB7R3hiIUC09mR9KjzPVnXHvL9n2bAwiU
# ECfK5Zezhiw27F2tgi39DETfU8M4n0N6xLgFzsf05M5GURX8C9+IX9V6kpmmKtrU
# zMti4LD66gtmf+mSm934K81NL6YQeMEk1rpYrWPypcW76Mir6wb1AgseLIHqn/Gk
# euQm7zOTDf3f5WoX14qVNjZWNHF3JxkutV6ZnhinfCLfdv5bnwKWUfceqOajCVnt
# I6uCbHxjBg6SCsexc5AfIGno7gVFvwifT4XONPsSUaJ71XsJ+EvciVUVnjOO4qxm
# 0fWJTd8a7jP8mc4ZPqwJvQFtOp7+6G+kUJAF0fnE8YgD8uttBReNTa1YmAeFMiqc
# 38e8fI4eLm0zjM/eeGCHasnoqqrbGwcF41iz9HXzFDwN4iD5z3QShp6HRiU3UpTw
# DJiiXcr0z6pjl7PyzJ3/tmWtGehV7CAfc/WlyzCCBuIwggTKoAMCAQICEQDnTvJV
# sFBP+tum3/f8i6MVMA0GCSqGSIb3DQEBDAUAMFUxCzAJBgNVBAYTAkdCMRgwFgYD
# VQQKEw9TZWN0aWdvIExpbWl0ZWQxLDAqBgNVBAMTI1NlY3RpZ28gUHVibGljIFRp
# bWUgU3RhbXBpbmcgQ0EgUjQxMB4XDTI2MDMyNTAwMDAwMFoXDTM3MDYyNDIzNTk1
# OVowcjELMAkGA1UEBhMCR0IxFzAVBgNVBAgTDkdyZWF0ZXIgTG9uZG9uMRgwFgYD
# VQQKEw9TZWN0aWdvIExpbWl0ZWQxMDAuBgNVBAMTJ1NlY3RpZ28gUHVibGljIFRp
# bWUgU3RhbXBpbmcgU2lnbmVyIFIzNzCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCC
# AgoCggIBALL/w21L3FDZRS0FEXfZuPtUrefibnRSqOT/NNyJLOJhXjQfUspqHT+g
# SSVgbjYThUI/cO+wFQHoOakKQNnSMKdkE8gR69ofXlkk5DAVY/ZlevliOUmlvrw2
# Vuz4SU28rHfb/Vgd17eqpRIvJuO6XE8vPpPzn4c4iorszUF6nwuynKEQ/+rqfDmQ
# bFNKsa+5+Z4f4kXwKdUFxUwUDjQWUhiHRwMlUWGF9N91aAvL+9a4sxCgqR/ez8W8
# HJ/XqvSu1vIeb+J6bDFKKgkv3PJkMMpQ0BsdeXR2FejZXFRXY1w9dZe6gqyMv7px
# +TpWbYMefECUV0WxoEMgXUk6RKcLo94uUHOdmfZu4Xe8ghglyro3/N4VEKTj8dcP
# PvOBGxFEx1QH6uHKTkWhloGPDScurcZnd8KUtTHl6zmlQDHM04MwGfsmQViKnYEA
# YE8RHl5XRE6GTq0ZMb59SIyJX6+CODVic/kW+dhbIS1Z5AP8HaGne/PRG+12QzSn
# eKDJp3Ot+k4GrmmlWT9iy6FNCQ/32K+d4cAZ+Ll7uWbEn6Z6gE+tEu7MyZvzWvPN
# sRKMkcyyflFW1zpRyzutwypALXc9Qg7sFsYERNXa58KZXqU9Onc/tck6+adQJFM9
# tW8xOnE//P5I4eDj84IGGKqzgUD37ihC+WST3DfY0YBKWL0ZaubnAgMBAAGjggGO
# MIIBijAfBgNVHSMEGDAWgBQ6dKUMZ8ZCUML9tfzHuyk0gvR6uTAdBgNVHQ4EFgQU
# YRDpehKvUcSF1PLPpHQPUM0gr/gwDgYDVR0PAQH/BAQDAgbAMAwGA1UdEwEB/wQC
# MAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwSgYDVR0gBEMwQTAIBgZngQwBBAIw
# NQYMKwYBBAGyMQECAQMIMCUwIwYIKwYBBQUHAgEWF2h0dHBzOi8vc2VjdGlnby5j
# b20vQ1BTMEoGA1UdHwRDMEEwP6A9oDuGOWh0dHA6Ly9jcmwuc2VjdGlnby5jb20v
# U2VjdGlnb1B1YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNybDB6BggrBgEFBQcBAQRu
# MGwwRQYIKwYBBQUHMAKGOWh0dHA6Ly9jcnQuc2VjdGlnby5jb20vU2VjdGlnb1B1
# YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNydDAjBggrBgEFBQcwAYYXaHR0cDovL29j
# c3Auc2VjdGlnby5jb20wDQYJKoZIhvcNAQEMBQADggIBAAPqPY3RrM36GXqTpsoH
# n9TpW5I6z3dkFvc9zPL1W0Egq7j3jtnkbAvRoWeAjGX4ZK4sWsmA+u4EJG8okQmy
# buS/4tDUI5UIQb21n4hG2vihxShrneWB0VoQ2VLQ3jCCRmRtAQ+/7H7WVKNiH5Pg
# l4v2ZTOdPsStzpKnl1YuRrmww/+bcZmLqgk909ywIpZqAfubYfbEMYjIckLk90f2
# mG+L8qaGSS2JJVM02pV5XltZ1fbOFETpRN/PQhwygIv33qUUjJ1fE4ITgw0McMzR
# qziWdOJP8ocxxw7qXxz1OdRWCalyL1qvUgAFnZTVdSRiMYZKf0wLcQcM/1Xf1W4F
# W9nff8ERX8RZJGt/TtPuMWmUpf6BCv9Q6o8YyUTtknvZRpSQ0nLttWXdtwsrN2mM
# gfMuR//gxVrVXvDzCoK/lbiA6dEZOW53lQwBFtEzwE/FH8JdhegyYg4PymZOTZrG
# BEvgsbxe25yEhJ0IdGa1pwCYsarldJhJVMdNcAOU7jyIMqHcczav3wtIXp/SwbXZ
# 3xX0mfsLfANSJ47G4qPgx1atb6GIlTaQXzu/p4fTQeAIUVzZXT4K984IyfuO7NLj
# WMtog1wGUpZD98pv+4Mt9Y5bvfPUjaUVjtePy1DVdi0rl5ESNYi0zyOmXVxtA5zz
# xu1H7RdLZOZugT/XjX69rY9bMYIEyjCCBMYCAQEwgYwweDELMAkGA1UEBhMCVVMx
# DjAMBgNVBAgMBVRleGFzMRAwDgYDVQQHDAdIb3VzdG9uMREwDwYDVQQKDAhTU0wg
# Q29ycDE0MDIGA1UEAwwrU1NMLmNvbSBDb2RlIFNpZ25pbmcgSW50ZXJtZWRpYXRl
# IENBIEVDQyBSMgIQUR3u8+0Mq1hXs5hyxM0vzzANBglghkgBZQMEAgEFAKCBhDAY
# BgorBgEEAYI3AgEMMQowCKACgAChAoAAMBkGCSqGSIb3DQEJAzEMBgorBgEEAYI3
# AgEEMBwGCisGAQQBgjcCAQsxDjAMBgorBgEEAYI3AgEVMC8GCSqGSIb3DQEJBDEi
# BCA5aeoqkzupc+BspMAHuP3fociuVchyluSAr0siTWrnHDALBgcqhkjOPQIBBQAE
# aDBmAjEAxdCyy/4GfGeN6Xg7lKk5GuETzpILCPPsQIFPQSjCYlvuXcYSa0xp+XSr
# 5Xi13cDRAjEAt2oWrcDkhebDxrjbws/mASkjQJcY2iNVRG55zapdB5wPxMUvg51E
# 5nAuZybrvKB4oYIDIzCCAx8GCSqGSIb3DQEJBjGCAxAwggMMAgEBMGowVTELMAkG
# A1UEBhMCR0IxGDAWBgNVBAoTD1NlY3RpZ28gTGltaXRlZDEsMCoGA1UEAxMjU2Vj
# dGlnbyBQdWJsaWMgVGltZSBTdGFtcGluZyBDQSBSNDECEQDnTvJVsFBP+tum3/f8
# i6MVMA0GCWCGSAFlAwQCAgUAoHkwGAYJKoZIhvcNAQkDMQsGCSqGSIb3DQEHATAc
# BgkqhkiG9w0BCQUxDxcNMjYxMjI4MjMzMTQ3WjA/BgkqhkiG9w0BCQQxMgQwrx8B
# WOu1yd3CeBA84IvODbQQ77CrJFh6JqHYWSDt/0Eern3jKdhJZdDwTEdW3mUWMA0G
# CSqGSIb3DQEBAQUABIICADTuuYkyLBY3DutVOA4y511Ppbx6bcOw5dsX+kJO7cap
# Lqafw1kncTMDVKVcMIq1dZ1xb6vhErtKiP88Wm1TXSNZVu2fVt6uJoFvsw09Ql16
# dF+mKAM5NdNwzq+l+hqtxvMbAjDFymH/nXV1t/8506cEnQnweU2PuWgmx368IfxR
# von8p7shBbnDCZWGBZx1JUO+A9Lq6edGrWov0s93dO1Rfw/R6m2F9yiY1BheGLLD
# UFA7gHqz6anI3DASweXoJTti2fbOoIlenN7ExxSlioUcdqFg7o2dx3DZZfeCa7lg
# Pq618n2v9Gr8aZd51i12EXcvxxJIBYHw2vrZhltLQfKaha5Jl2t7xjTLlbN1I/CP
# WfKNDglXA4nzWi/yPsRMV5Sb8DkFVlAq00YYSk8j+WBHmqqXppOaM6j5/SZm0tHL
# 12pZYpvy4RiCLmOUZPg8ZKR3xM1FXgICzZOMzOlO0Ye3/FtnYOXKgSI1KWMLiVdD
# LXP40RTBLbZI6i+YWwekG8nDMihyDrDeK8OanWpkZkolZaTvTYfa6DnHDd6pIdpw
# gLnMmkH5TW+d67bMc0fw1p2YuADLtRGd3lV5EvFD8+FoK45AEsNciRwfIZcIGsCD
# oHze2RMZXrkbfDMN4BEu1HBEvk87s6UTXapjClDq6VWrnm6Wtntubkgtrl9yhlQc
# SIG # End signature block
