# Work Vault

Personal, offline, encrypted notes app for work details. Flutter desktop on Ubuntu first; Android/iOS later.
I am new to Flutter and Dart: explain new concepts briefly as you use them.

## How to work
- Build one milestone at a time. Show a short plan and wait for my OK before coding.
- After each milestone run `flutter analyze` and `flutter test`, then tell me how to try it. Commit only after I confirm.
- Use only dummy data in code, tests and examples. Never ask me for real credentials, and never open my real vault or old notes file.
- Ask before adding a package.

## Tech
- Package `sqlite3` 3.x with SQLite3MultipleCiphers, set in pubspec.yaml:
  ```yaml
  hooks:
    user_defines:
      sqlite3:
        source: sqlite3mc
  ```
- Do not use `sqlcipher_flutter_libs` (obsolete).
- Keep database code separate from UI so mobile can reuse it.

## Security rules
- Master password is never stored, logged or hardcoded.
- Right after opening: apply the key (safely escaped), check that `PRAGMA cipher;` returns a value (stop if not), then read from sqlite_master to detect a wrong password.
- Test that the database file does not start with `SQLite format 3` and contains no plaintext dummy values.
- Passwords never go into the search index or logs.
- Passwords are masked by default. Clear a copied password from the clipboard after 30 s.
- Lock after 5 idle minutes. Backups are copies of the encrypted database, made safely (not mid-write).

## Screens
- Unlock (first run: create master password, typed twice; warn there is no reset).
- Three panes: sidebar (All, Servers, Services, Error fixes, Commands, Links, Notes; projects; Back up; Lock), search results, entry detail.
- Add/edit form that changes with type. Servers and services have repeatable logins (label, username, password or key, remark).
- Server: host, URL, logins, notes. Service: website, logins, notes.
- Error fix: symptom, steps, commands with copy buttons, linked server.
- Command: command, what it does, notes. Link: URL (Open, Copy), description. Note: title, text.
- Project and tags are optional on every type. Shortcuts: Ctrl+K search, Ctrl+N new.
- Style: light theme, Ubuntu font bundled in the app (no network fetch), blue #1d4ed8, sidebar #eef1f5, monospace for commands and hosts.

## Database
See schema.sql. Set `PRAGMA foreign_keys = ON` on every connection and track versions with `PRAGMA user_version`.
`search_index` is written by the app in the same transaction as each save (rowid = entry id).
Its `content` holds body fields, host, URL, project, tags, login labels, usernames, remarks and commands.
Quote user search terms before MATCH so input like `192.0.2.10` is not a syntax error.

## Milestones
1. Project skeleton; encrypted open/create with tests
2. Schema and data layer with tests
3. Unlock screen
4. List, detail and search
5. Add/edit/delete forms
6. Copy, auto-lock, backup and restore
