# KMS

Read-only KMS audit functions, loaded as a nested module.

| File | Description |
|------|-------------|
| `KMS-Customizations.psm1` | `Find-CHARKMSKeyResource` and `Find-CHARKMSKeyPolicyDeletedPrincipal` |

Private helpers used by this module live in `src/CharlandCustomizations/Private/`:
`Test-CHARConfigRecordedPrincipal.ps1` and `KMSPrivateFunctions.ps1`.

See `docs/KMS-Customizations.md` for usage, permissions, and the never-recorded gap.
A "key last used" report is deferred.
