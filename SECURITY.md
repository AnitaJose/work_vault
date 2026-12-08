# Security policy

Work Vault stores sensitive data, so security reports are very welcome.

## Reporting a vulnerability

**Please do not open a public issue for a security problem.**

Report it privately instead: on the repository's **Security** tab, click
**Report a vulnerability**. Please include:

- what the problem is and what an attacker could do with it,
- steps to reproduce it, using only dummy data,
- the app version or commit you tested.

I will reply as soon as I can. This is a one-person hobby project, so there
is no guaranteed response time.

## Supported versions

Only the latest code on the `main` branch gets security fixes.

## Scope

In scope: anything that could expose vault contents, for example weak or
missing encryption, passwords leaking into logs, the search index or
backups, the clipboard not being cleared, or the auto-lock not working.

Out of scope: an attacker who already controls your unlocked computer
(malware, keyloggers), and forgotten master passwords. There is
intentionally no way to reset the master password.

This project has not been independently audited.
