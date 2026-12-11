# KMS Customizations

Read-only audit functions for AWS KMS keys. Source: `src/CharlandCustomizations/Public/AWS/KMS/KMS-Customizations.psm1`.

| Function | Purpose |
|----------|---------|
| `Find-CHARKMSKeyResource` | Lists resources that use a KMS key |
| `Find-CHARKMSKeyPolicyDeletedPrincipal` | Finds key policies that name deleted IAM principals |

Private helpers (not exported):

| Helper | File | Purpose |
|--------|------|---------|
| `Test-CHARConfigRecordedPrincipal` | `Private/Test-CHARConfigRecordedPrincipal.ps1` | Asks AWS Config whether an IAM user or role was recorded and deleted. Reusable by other audit functions. |
| `Get-CHARKMSUsage<Service>` | `Private/KMSPrivateFunctions.ps1` | One scanner per service behind `Find-CHARKMSKeyResource` |

## Find-CHARKMSKeyResource

```powershell
Find-CHARKMSKeyResource -KeyArn 'arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab'
Find-CHARKMSKeyResource -KeyArn $arn -ServiceFilter EBS, RDS -ProfileName prod
```

- Scans the Region and account of the key ARN. `-Region`, if given, must match.
- Services: `CloudWatchLogs`, `DynamoDB`, `EBS`, `EFS`, `Lambda`, `RDS`, `S3`, `SecretsManager`, `SNS`, `SQS`.
- Reads resource-level configuration only. It never lists or reads objects, items, messages, or log events.
- A resource matches when it names the key by ARN, key ID, alias name, or alias ARN.
- A failing service gives a warning and the scan continues. A closing warning lists skipped services.
- S3 is the slowest scan (one request per bucket). Leave it out with `-ServiceFilter`.
- Services outside the list are not scanned.

Output type `AWS.KMS.KeyResource`: `KeyArn`, `Service`, `ResourceType`, `ResourceId`, `ResourceArn`, `Region`.

## Find-CHARKMSKeyPolicyDeletedPrincipal

```powershell
Find-CHARKMSKeyPolicyDeletedPrincipal -Region us-east-1
Find-CHARKMSKeyPolicyDeletedPrincipal -KeyArn $arn -ConfigRegion us-east-1
```

Without `-KeyArn`, it checks every customer-managed key in the Region that is not pending deletion.

Output type `AWS.KMS.KeyPolicyDeletedPrincipal`: `KeyArn`, `KeyAlias`, `Statement`, `Principal`, `RecorderStatus`, `Confidence`.

| RecorderStatus | Confidence | Meaning |
|----------------|------------|---------|
| `Deleted` | Confirmed | Config lists the principal only as deleted, or the policy shows an IAM unique ID (AIDA, AROA, ...) in place of an ARN |
| `NotRecorded` | Unconfirmed | Config has no record of the principal |

Principals that are ignored: `*`, account root, bare account IDs, service and federated principals, groups, and principals in another account.

### The never-recorded gap

`NotRecorded` means "deleted, or never recorded by Config". The two cannot be told apart. Only `Deleted` is confirmed. Check each `NotRecorded` row by hand before you remove access.

The gap comes from three causes:

- The principal was deleted before Config started recording IAM.
- Config never recorded it.
- The recorder is off, or does not record IAM users and roles. The function then warns once and reports every Config-checked principal as `NotRecorded`.

How to shrink the gap:

- Turn on Config recording for IAM users and roles (`AWS::IAM::User`, `AWS::IAM::Role`) before you rely on the report.
- IAM is global. Config records it only in Regions where global resource types are on. Pass that Region in `-ConfigRegion` when it differs from the key's Region.

Known false negative: a role deleted and recreated with the same name shows as `Active`.

## Permissions (read-only)

KMS and Config:
`kms:ListKeys`, `kms:DescribeKey`, `kms:ListAliases`, `kms:GetKeyPolicy`, `config:DescribeConfigurationRecorders`, `config:DescribeConfigurationRecorderStatus`, `config:ListDiscoveredResources`, `sts:GetCallerIdentity`.

Per scanned service:
`s3:ListAllMyBuckets`, `s3:GetBucketLocation`, `s3:GetEncryptionConfiguration`, `ec2:DescribeVolumes`, `rds:DescribeDBInstances`, `rds:DescribeDBClusters`, `dynamodb:ListTables`, `dynamodb:DescribeTable`, `sqs:ListQueues`, `sqs:GetQueueAttributes`, `sns:ListTopics`, `sns:GetTopicAttributes`, `secretsmanager:ListSecrets`, `lambda:ListFunctions`, `logs:DescribeLogGroups`, `elasticfilesystem:DescribeFileSystems`.

## Deferred

"When was this key last used" is not in v1. Its method is undecided, and no CloudTrail lookup exists yet.
