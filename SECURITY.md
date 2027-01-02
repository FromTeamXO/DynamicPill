# Security Policy

## Supported Versions

Security fixes are prioritized for the latest released version of Dynamic Pill.

| Version | Supported |
| --- | --- |
| 3.17.x | Yes |
| < 3.17.0 | No |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report them privately using **GitHub Private Vulnerability Reporting**:

1. Open the repository's **Security** tab on GitHub:
   https://github.com/FromTeamXO/DynamicPill/security/advisories
2. Click **Report a vulnerability**.
3. Include as much detail as possible:
   - Dynamic Pill version and build number
   - macOS version and CPU architecture (Apple silicon / Intel)
   - Steps to reproduce or proof of concept
   - Impact assessment (for example, local privilege, clipboard handling, file tray symlink/path handling, local developer API exposure, or Accessibility event tap)

## Response Expectations

- **Initial acknowledgment:** within 72 hours.
- **Triage and status update:** within 7 days.
- **Fix and disclosure:** coordinated once a patched release is available.

## Scope & Privacy Context

Dynamic Pill runs locally on macOS with no analytics backend. See [PRIVACY.md](PRIVACY.md) for permissions, caches, and opt-in integrations (such as the local developer API, Accessibility media-key interception, and clipboard monitoring).
