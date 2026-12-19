# ADR-010: Shell-oriented PowerShell development

## Status

Accepted

## Date

2026-12-19

## Context

CharlandCustomizations is a collection of command-line tools used by shell users, system administrators, and AWS operators. Contributors may come from Bash or other shell environments and may have little experience with C# or the .NET class library.

PowerShell offers native commands, pipelines, functions, operators, and data literals alongside full access to .NET. AI-generated implementations frequently reach for .NET constructors, generic collections, static methods, and object-oriented abstractions even when ordinary PowerShell can express the same operation clearly. This adds concepts that users need to understand before they can maintain their own tools.

This decision extends [ADR-009](009-newcomer-friendly-design-choices.md) to the implementation of the module itself.

## Decision

Write PowerShell as a shell scripting language. Prefer familiar commands and straightforward control flow that an administrator with Bash experience can follow. Use PowerShell's native object pipeline and established module conventions.

- Prefer built-in PowerShell cmdlets and existing module functions for filtering, sorting, grouping, searching, filesystem operations, and data conversion.
- Prefer readable pipelines, `foreach` loops, `if` statements, splatting, and named intermediate variables. Choose the form that makes the operation easiest to follow.
- Prefer `@()` for arrays and collected output, `@{}` for keyed data, and `[PSCustomObject]@{}` for structured command output.
- Avoid `[Type]::new()`, routine `New-Object` calls, generic .NET collections, static .NET utility methods, custom classes, LINQ, and design patterns imported from application frameworks when ordinary PowerShell suffices. Replacing a constructor with `New-Object` alone does not simplify the design.
- Use advanced functions, full cmdlet names, parameter validation, pipeline support, object output, and PowerShell's error and diagnostic streams. Preserve `SupportsShouldProcess` where applicable.
- Prefer a direct implementation and introduce shared helpers when there is a meaningful reusable operation.
- Use .NET or AWS SDK types where required by an API contract, PowerShell internals, or a demonstrated correctness or performance need. Keep the interaction localized, use the clearest supported construction, and explain the reason for it. Preserve required types, collection semantics, and serialized request fields.

These conventions apply to new and modified PowerShell code, including module functions, scripts, and test fixtures. Existing implementations can be improved when they are touched and the change preserves behavior.

### Examples

Collect matching results directly from a loop instead of allocating and mutating a generic list.

```powershell
$expiredCertificates = @(foreach ($certificate in $certificates) {
    if ($certificate.NotAfter -lt $now) {
        $certificate
    }
})
```

Create ordinary output records with a PowerShell literal.

```powershell
[PSCustomObject]@{
    CertificateArn = $certificate.CertificateArn
    NotAfter = $certificate.NotAfter
}
```

Use PowerShell commands for common operations.

```powershell
$logPath = Join-Path -Path $directory -ChildPath 'audit.log'
Get-Content -Path $logPath | Select-String -Pattern 'ERROR'
```

Shell-oriented code still returns PowerShell objects, enabling callers to filter, sort, and export results without parsing display text.

## Consequences

### Positive

- Code is easier to learn, inspect, troubleshoot, and modify for shell users.
- Public functions compose naturally through PowerShell pipelines.
- AI-generated code follows a consistent scripting style.

### Negative

- Some specialized operations require direct .NET or SDK interaction, so contributors need judgment about when exceptions are justified.
- Native cmdlet pipelines or array handling may have greater overhead in performance-sensitive code; measure representative workloads before introducing more specialized collections or methods.

### Neutral

- PowerShell's object model and advanced function features remain integral to the module.
- Existing behavior, API contracts, and quality gates remain part of the implementation requirements.
