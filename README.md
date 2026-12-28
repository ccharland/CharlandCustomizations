# CharlandCustomizations

[![PowerShell Gallery Version](https://img.shields.io/powershellgallery/v/CharlandCustomizations)](https://www.powershellgallery.com/packages/CharlandCustomizations)
[![PowerShell Gallery Downloads](https://img.shields.io/powershellgallery/dt/CharlandCustomizations)](https://www.powershellgallery.com/packages/CharlandCustomizations)
[![PowerShell 7.6+](https://img.shields.io/badge/PowerShell-7.6%2B-blue)](https://github.com/PowerShell/PowerShell)

![Project Icon](assets/icon-128.png)

**Run any script block across many AWS accounts and regions in one call with Invoke-CHARScriptMultiRegionProfile. Troubleshoot CloudFormation stack failures, find IAM policies that reference deleted principals, audit EC2 security groups and inventory ACM certificates. Requires PowerShell 7.6 or later.** Missing `AWS.Tools` modules are installed on demand, and commands accept near-miss input and sensible defaults.

```powershell
Install-Module CharlandCustomizations -Scope CurrentUser
```

---

## Features

- **CloudFormation troubleshooting** — `Find-CHARCFNStackError` pinpoints stack deployment failures
- **IAM policy auditing** — detect deleted principals in policies and trust relationships
- **ACM certificate management** — inventory, test, import, and safely replace certificates
- **AWS Config compliance** — query non-compliant resources and detect drift across stacks
- **EC2 operations** — security group auditing, snapshot/volume reports, process discovery via SSM
- **Account Guard** — a registry of production, development, and sandbox accounts, and a guard that stops scripts from running destructive operations outside development
- **Multi-account automation** — SSO credential helpers, profile management, cross-account workflows
- **S3 utilities** — bucket clearing, object counts, and inventory
- **Lambda auditing** — find deprecated runtimes across your accounts
- **Beginner friendly** — missing `AWS.Tools.*` modules are installed for you (with a prompt, version-matched to `AWS.Tools.Common`), commands forgive near-miss input and run with no arguments, and `Invoke-CHARScriptMultiRegionProfile` runs a script block across accounts and regions without hand-written loops

All public commands use the "CHAR" prefix before the noun of the command (e.g., `Find-CHARCFNStackError`, `Set-CHARAWSEnv`).

---

This module is built for my own use in CloudShell, AWS WorkSpaces, and other environments without cloning this repository, and is designed so others can pick it up without extra setup.

> **v0.4.0 Breaking Change:** All commands were renamed from the `CC` prefix to `CHAR` (e.g., `Find-CCCFNStackError` → `Find-CHARCFNStackError`). If you are upgrading from v0.3.x or earlier, update your scripts to use the new prefix. See [docs/CHANGELOG.md](docs/CHANGELOG.md) for full details.

## What's new in v0.9.0
- **IAM principal permissions** — `Get-CHARPrincipalPermission` audits the permissions of an IAM principal, with optional action and effect filters
- **EC2 process auditing** — `Find-CHAREC2Process` finds running processes by name across EC2 instances via SSM, and `Find-CHAREC2MissingProcess` reports instances that are not running them
- **ACM certificate safety** — certificate results now include Subject Alternative Names, and replacing an ACM certificate fails when DNS names differ unless `-Force` is used
- **Dependabot support** — Python dependency scanning and a dedicated `dependabot/*` branch policy

## What's new in v0.8.0

- **IAM policy auditing** — `Find-CHARDeletedPrincipalPolicy` and `Find-CHARDeletedPrincipalRole` detect policy and trust-policy references to deleted principals, and `Search-CHARPolicyStatement` searches customer-managed policy documents for arbitrary text
- **Pipeline-friendly splatting** — `ConvertTo-CHARHashtable` converts a `PSCustomObject` into an ordered hashtable for splatting, with include/exclude filtering and optional recursive conversion
- **New PowerShell-Utilities module** — a nested module for general-purpose helpers not tied to a specific AWS service

## Goals

I'm using this project to learn how to build and maintain a PowerShell module, and to share useful functions that I create for my own work. The module is focused on AWS automation, but may include other utilities as well, especially around module deployment, code signing, and PowerShell Gallery publishing.

I'm also working on building a repeatable build and release process, including code signing, packaging, and publishing to the PowerShell Gallery. The goal is to make important steps hard to skip and keep module quality high over time. The more automation, the better.

## Quick start

```powershell

Install-Module CharlandCustomizations -Scope CurrentUser
Import-Module CharlandCustomizations

# Read-only: list failed stacks and the resources behind the failure
Find-CHARCFNStackError -RootStackName my-failed-stack -ProfileName my-sso-profile -Region us-east-1
```

Requires PowerShell 7.6 or later (Core edition) on Windows, Linux or macOS. Windows PowerShell 5.1 and Windows 7 and earlier are not supported. See [docs/INSTALLATION.md](docs/INSTALLATION.md).

## Upgrading to 1.0.0

`Invoke-CHARScriptMultiRegionProfile` now has `-SuppressEmptyResult` on by default. A profile and region combination whose script block returns no data no longer emits an empty tracking object, and errors are still emitted with the `Error` property set. To get one row for every combination as before, pass `-SuppressEmptyResult:$false`:

```powershell
Invoke-CHARScriptMultiRegionProfile -ProfileName dev, prod -Region us-east-1, eu-west-1 `
    -ScriptBlock { Get-S3Bucket } -IncludeRegion -SuppressEmptyResult:$false
```

## Designed for newcomers

You don't need to know the AWS Tools for PowerShell module layout to get started.

- **Dependencies handled for you.** On import, the module offers to install `AWS.Tools.Common`. Commands using `Test-CHARAWSCmdlet` also offer to install matching service modules. For unattended runs, set `$env:CHAR_AUTO_INSTALL_AWS_TOOLS = 'true'` before import to bypass only the Common installation prompt, then preinstall required service modules or invoke `Test-CHARAWSCmdlet -Name <required-cmdlet> -Force` for each required cmdlet.
- **Forgiving input and useful defaults.** `Test-CHARConfigResourceType 'aws::ec2::instance'` returns `AWS::EC2::Instance`. `Get-CHAREC2SGInUse` works with no arguments.
- **Estate-wide in one line.** `Invoke-CHARScriptMultiRegionProfile` runs your script block per profile and region, and a failure in one region doesn't stop the run.

Design rationale: [ADR-009](docs/architecture-decisions/009-newcomer-friendly-design-choices.md).

## Repository baseline
```
CharlandCustomizations/
    ├── .github/
    │   ├── rulesets/            # Repository ruleset definitions
    │   └── workflows/           # CI/CD pipelines
    ├── .githooks/
    │   └── pre-commit           # Branch path policy hook
    ├── .kiro/                   # Kiro IDE config and steering
    ├── Scripts/                 # Build, test, and deployment scripts
    ├── assets/                  # Icons and images
    ├── docs/                    # Project documentation
    ├── src/
    │   └── CharlandCustomizations/
    │       ├── CharlandCustomizations.psd1
    │       ├── CharlandCustomizations.psm1
    │       ├── Public/          # Exported functions
    │       │   ├── AWS/
    │       │   │   ├── AccountGuard/  # Block destructive operations outside development
    │       │   │   ├── ACM/     # Certificate Manager tools
    │       │   │   ├── Audit/   # Account audit functions
    │       │   │   ├── CloudFormation/
    │       │   │   ├── Config/  # AWS Config operations
    │       │   │   ├── IAM/     # IAM policy/role audit tools
    │       │   │   ├── Lambda/
    │       │   │   └── S3/
    │       │   ├── Git/         # Git helpers
    │       │   └── PowerShell/  # General-purpose helpers
    │       └── Private/         # Internal helpers
    ├── tests/                   # Pester tests
    ├── build/                   # Build output (gitignored)
    └── README.md
```

## Branch standards

All branches must use a `type/description` format (e.g., `feature/alarm-management`). The repository ruleset blocks branches that don't match an approved prefix, and a path policy prevents mixing source and infrastructure changes in the same branch.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full list of approved prefixes, path policy details, and override instructions.

## Release safety

### Version tags

Release tags follow the pattern `v<major>.<minor>.<patch>` (e.g., `v0.3.0`) or `v<major>.<minor>.<patch>-<prerelease>` for pre-releases. Tags are protected by a GitHub ruleset that enforces:

- **Immutability** — tags cannot be deleted, updated, or force-pushed.
- **Signed commits** — the tagged commit must have a verified signature.
- **Required status checks** — Pester Tests, PSScriptAnalyzer, Comment-Based Help, Manifest Compliance, and CodeQL must all pass.
- **No bypass actors** — no users or apps can skip these requirements.

The tag version must match the `ModuleVersion` (and optional `Prerelease`) in the module manifest. The publish workflow validates this before releasing to the PowerShell Gallery.

For release workflow details, see [docs/BUILD-PROCESS.md](docs/BUILD-PROCESS.md).

## Use of AI:

- AI is my "Intern powered by Red Bull" for code generation, documentation, and automation. I use the tools to do the majority of the work, but I review and edit when needed to make sure everything is working as expected.

- Tools used in this repository include:
  - Kiro
  - GitHub Copilot
  - ChatGPT for generic guidance and Image generation
  - Codex

## Adding components to the module

I want everything tested, documented, and included in the build and release process. This means that I need to add new functions to the module, add tests for those functions, and make sure they are included in the build and release process. My Pull requests will be large until I get the baseline established, but I will try to keep them as small as possible after that, and limit them to one module/function at a time, to keep the AI tools and code reviewers happy with smaller changes.
