# Copilot Agent Instructions

Before starting repository work, use a branch with one of these prefixes:

- `copilot-code/<short-description>` for source, tests, and documentation changes.
- `copilot-infra/<short-description>` for workflows, build/release scripts, hooks, and repository configuration changes.

Do not create or use a bare `copilot/<name>` branch. Choose the prefix that matches the files being changed and follow the repository's branch path separation policy. If a task spans both categories, split it into separate branches and pull requests.

## PowerShell implementation style

Follow [ADR-010](../docs/architecture-decisions/010-shell-oriented-powershell.md). Write shell-oriented PowerShell using native cmdlets, pipelines, straightforward loops, splatting, arrays, hashtables, and `[PSCustomObject]` output. Avoid `[Type]::new()`, routine `New-Object`, generic .NET collections, and class-based abstractions when a clear PowerShell equivalent exists. Localize and explain necessary .NET or AWS SDK interactions and preserve required API contracts.

## Signatures

Do not comment on missing or invalid signatures. Re-signing is a manual step the owner takes when needed.
