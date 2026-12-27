# KMS tests

Pester v5 tests for `KMS-Customizations.psm1`. All AWS cmdlets are mocked.

| File | Covers |
|------|--------|
| `KMS-Customizations/Find-CHARKMSKeyResource.Tests.ps1` | Service scanners, key matching, failures, filtering, no object-level calls |
| `KMS-Customizations/Find-CHARKMSKeyPolicyDeletedPrincipal.Tests.ps1` | Principal parsing, unique IDs, cross-account skip, key selection |
| `KMS-Customizations/KMS-Customizations.Module.Tests.ps1` | Exports, AWS common parameters, help sections |

The private helper tests are `tests/src/Private/KMSPrivateFunctions.Tests.ps1` (each `Get-CHARKMSUsage*` scanner called directly) and `tests/src/Private/Test-CHARConfigRecordedPrincipal.Tests.ps1`.
