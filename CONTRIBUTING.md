# Contributing

Thank you for helping. Bug reports, ideas and pull requests are welcome.

## Before you open a pull request

1. Run `flutter analyze` and fix all issues.
2. Run `flutter test` and make sure every test passes.
3. Add or update tests for what you changed.
4. Keep database code (`lib/data/`) free of UI code, so that a future mobile
   app can reuse it.
5. Ask in an issue before adding a new package.

## Use only dummy data

Never put real hostnames, IP addresses, usernames, passwords or company names
in code, tests, issues, screenshots or examples. Use made-up values, for
example IP addresses from `192.0.2.0/24` and domains ending in `.example`.

## Security rules for contributors

Every change must keep these rules:

- The master password is never stored, logged or hardcoded.
- Right after opening a database: apply the key (safely escaped), check that
  `PRAGMA cipher;` returns a value (stop if it does not), then read from
  `sqlite_master` to detect a wrong password.
- Tests check that the database file does not start with `SQLite format 3`
  and contains no plaintext dummy values.
- Passwords never go into the search index or the logs.
- Passwords are masked by default. A copied password is cleared from the
  clipboard after 30 seconds.
- The vault locks after 5 idle minutes.
- Backups are copies of the encrypted database, made safely (never in the
  middle of a write).
- Use the `sqlite3` package (3.x) with the SQLite3MultipleCiphers source set
  in `pubspec.yaml`. Do not use `sqlcipher_flutter_libs`.

## Database

The schema is in [schema.sql](schema.sql). Every connection sets
`PRAGMA foreign_keys = ON`, and schema versions are tracked with
`PRAGMA user_version`. The `search_index` table is written in the same
transaction as each save, and search terms are quoted before `MATCH`.

## Security problems

Do not open a public issue. See [SECURITY.md](SECURITY.md).

By contributing, you agree that your contribution is licensed under the
[MIT License](LICENSE).
