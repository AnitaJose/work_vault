# Work Vault

An offline, encrypted notes app for work details: servers, service logins,
error fixes, commands, links and notes. It is a Flutter desktop app for
Linux (Ubuntu) and macOS.

Everything stays in one encrypted file on your computer. The app has no
account and no cloud sync, and it never touches the network (the fonts are
bundled with it).

## Features

- **Entry types:** servers (host, URL, logins), services (website, logins),
  error fixes (symptom, steps, commands, linked server), commands, links and
  notes. Servers and services can hold several logins (label, username,
  password or key, remark).
- **Projects and tags** on every entry, plus a customizable sidebar.
- **Full-text search** (Ctrl+K). Passwords are never added to the search index.
- **Keyboard shortcuts:** Ctrl+K to search, Ctrl+N for a new entry, Ctrl+S
  to save (⌘K, ⌘N and ⌘S on macOS).
- **Copy buttons** for passwords, commands, hosts and URLs.
- **Backup and restore** of the encrypted vault file.

## Security model

- The vault is a SQLite database encrypted with
  [SQLite3MultipleCiphers](https://utelle.github.io/SQLite3MultipleCiphers/)
  through the Dart [`sqlite3`](https://pub.dev/packages/sqlite3) package.
- The master password is never stored, logged or hardcoded. **There is no
  password reset:** if you forget the master password, the data cannot be
  recovered.
- When the vault opens, the app checks that encryption is active and refuses
  to continue if it is not. A wrong password is detected before any data is
  shown.
- Passwords are masked by default. A copied password is cleared from the
  clipboard after 30 seconds.
- The vault locks after 5 minutes without activity.
- A backup is a byte-for-byte copy of the encrypted file. It is taken while
  no write is in progress, and it is checked before it is kept.

> **Disclaimer:** This is a personal project. It has not been independently
> audited. Use it at your own risk, and keep backups.

To report a security problem, see [SECURITY.md](SECURITY.md).

## Build and run on Linux

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install/linux)
(Dart 3.14 or newer) and the Linux desktop build tools that Flutter lists for
Ubuntu (`clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`).

```bash
git clone https://github.com/AnitaJose/work_vault.git
cd work_vault
flutter pub get
flutter run -d linux
```

On the first run you choose a master password. The vault is stored in the
app's support folder (on Linux, `~/.local/share/com.example.work_vault/`).

### Try it with demo data

In a debug build, this fills a new, empty vault with fake entries:

```bash
WORK_VAULT_DEMO=1 flutter run -d linux
```

### Install on Ubuntu

The install script builds a release version and installs it for your user
only (no `sudo`). It adds a launcher to the app menu.

```bash
tool/install_linux.sh               # build and install
tool/install_linux.sh --no-build    # install the existing release build
tool/install_linux.sh --uninstall   # remove the program, icon and launcher
```

The script never reads, moves or deletes your vault or backups.

## Build and run on macOS

macOS apps can only be built on a Mac. You need:

- [Xcode](https://apps.apple.com/app/xcode/id497799835) (free from the App
  Store). Open it once to accept the licence, then run
  `xcode-select --install` for the command-line tools.
- [CocoaPods](https://guides.cocoapods.org/using/getting-started.html)
  (`brew install cocoapods`).
- The [Flutter SDK](https://docs.flutter.dev/get-started/install/macos).

Run `flutter doctor` to check that everything is set up. Then:

```bash
git clone https://github.com/AnitaJose/work_vault.git
cd work_vault
flutter pub get
WORK_VAULT_DEMO=1 flutter run -d macos   # try it with fake data
```

To build the app:

```bash
flutter build macos
```

The app is at `build/macos/Build/Products/Release/work_vault.app`. Drag it
into your Applications folder. In the Dock and the menu bar it is called
"Work Vault". The vault is stored in
`~/Library/Application Support/com.example.workVault/`.

The app is not signed with an Apple Developer ID. An app you build yourself
opens normally. If you copy it to another Mac, macOS will say it "cannot be
opened because the developer cannot be verified". To open it anyway,
right-click the app, choose **Open**, then click **Open** again. You only
need to do this once.

The macOS app runs without the App Sandbox, so that backups and restores can
use any folder. Like the Linux version, it makes no network connections.

## Tests

```bash
flutter analyze
flutter test
```

Among other things, the tests check that the vault file does not start with
`SQLite format 3` and contains no plaintext test values.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Anita Jose.

The bundled Ubuntu and Ubuntu Mono fonts are under the
[Ubuntu Font Licence](assets/fonts/UBUNTU-FONT-LICENCE.txt).
