# Repository guidance for AI coding agents

## PowerShell implementation style

Follow [ADR-010: Shell-oriented PowerShell development](docs/architecture-decisions/010-shell-oriented-powershell.md) when writing or reviewing PowerShell modules, scripts, and tests.

- Write for shell users and administrators familiar with Bash and PowerShell.
- Prefer native cmdlets, readable pipelines and loops, splatting, `@()` arrays, `@{}` hashtables, and `[PSCustomObject]@{}` output.
- Avoid `[Type]::new()`, routine `New-Object`, generic .NET collections, static .NET utility methods, and class-based abstractions when a clear PowerShell equivalent exists.
- Localize and explain direct .NET or AWS SDK usage needed for API contracts, correctness, or demonstrated performance requirements. Preserve existing command and output contracts.
- Follow the existing [PowerShell module development guidelines](.kiro/steering/powershell-module-development.md), [code quality guidance](docs/CODE-QUALITY.md), and [architecture decisions](docs/architecture-decisions/README.md).

## Signatures

Do not comment on, warn about, or report missing or invalid signatures (Authenticode or commit). Re-signing is a manual step the owner takes when needed. When you edit a signed file, strip its signature block first (see [PowerShell module development guidelines](.kiro/steering/powershell-module-development.md)) and say nothing further about it.
