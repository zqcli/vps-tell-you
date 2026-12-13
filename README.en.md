[简体中文](README.md) | English

<div align="center">

<img src="docs/images/icon.png" width="112" alt="VPS Tell You">

# VPS Tell You

**A local-first ledger for your personal VPS fleet: costs, renewals, and quick SSH / SFTP.**

[![Version](https://img.shields.io/badge/version-0.9.0-blue)](CHANGELOG.en.md)
[![Release](https://img.shields.io/github/v/release/zqcli/vps-tell-you)](https://github.com/zqcli/vps-tell-you/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/zqcli/vps-tell-you/ci.yml?branch=dev&label=CI)](https://github.com/zqcli/vps-tell-you/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.6-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platforms](https://img.shields.io/badge/platform-iOS%20%7C%20Android-lightgrey)](#install)

<img src="docs/images/en/hero.png" alt="VPS Tell You preview" width="800">

</div>

> Images on this page show the previous interface; see [status](docs/STATUS.md) for the scope of 0.9.0 candidate verification.

## Why

As the number of VPS grows, the details scatter: which provider, when it expires, what it costs, how you log in. They end up in notes, spreadsheets and old emails. VPS Tell You keeps them in one app, and only on your phone.

- **Local first**: data lives in SQLite on your device; the ledger starts empty and works offline.
- **No account**: nothing to sign up for, no cloud sync.
- **No telemetry**: no analytics, no ads, your ledger is never uploaded.
- **Fully open source**: MIT licensed; the code, the provider directory and the build scripts are all in this repository.

## Features

### Server ledger and providers

- Record name, IPv4 / IPv6 / hostname, purpose, specs and notes; search, groups, favorites, due-date filters and sorting
- Names, logos and descriptions of 88 cloud and VPS providers, searchable when you add a server; you can still create your own
- Archived servers can be restored; IPv4, IPv6 and hostname are independent and optional
- Swipe right in All or Favorites to copy an address or duplicate a server, or in Due to open a payment draft. Swipe left for SSH or favorites. Long-press for more actions, including Archive with confirmation
- Switch to collapsible groups in More. See matching fields in search, preview the server on long press, and compare time remaining in Due
- Duplicate prefills the provider, group, hardware and price. Addresses, dates, payments and SSH settings are not copied. Nothing is saved until you tap Save
- Simplified Chinese and English interface; light, dark or follow the system; on iOS 26 and later a restrained “Liquid Glass” look (tab bar, navigation buttons, search field and sheet buttons), while other systems keep the frosted look
- The server list builds only the rows on screen, so thousands of servers open quickly

<table>
  <tr>
    <td align="center"><img src="docs/images/en/servers.png" width="260" alt="Server list"><br>Server list</td>
    <td align="center"><img src="docs/images/en/servers-dark.png" width="260" alt="Dark theme"><br>Dark theme</td>
    <td align="center"><img src="docs/images/en/detail.png" width="260" alt="Server detail"><br>Server detail</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/en/form.png" width="260" alt="Add server"><br>Add a server</td>
    <td align="center"><img src="docs/images/en/provider-picker.png" width="260" alt="Provider picker"><br>Provider picker</td>
    <td></td>
  </tr>
</table>

### Costs, renewals and reminders

- Switch between a renewal list and calendar. Tap a day for its subtotal, swipe right on an actual renewal to record a payment, and compare the old and new due dates
- The iPhone Home Screen widget shows overdue and next-seven-day counts. Medium adds up to three upcoming entries and the 30-day estimate. Tap counts for Due or the estimate for Costs. Open the app to refresh the local snapshot

- Cost overview: subtotals in original currencies, known / unknown coverage, provider and group breakdowns, 30-day and six-month forecasts
- Record a payment and renew 1–3 cycles, with duplicate-submit protection and safe undo; it only keeps records and never pays a provider
- Manual USD / EUR to CNY reference rates; the remaining-value calculator supports quotes and fees, and can copy text or share a PNG
- Per-server expiry reminders as local notifications that never include names, addresses or amounts

<table>
  <tr>
    <td align="center"><img src="docs/images/en/costs.png" width="260" alt="Costs"><br>Costs</td>
    <td align="center"><img src="docs/images/en/calculator.png" width="260" alt="Remaining-value calculator"><br>Remaining value</td>
    <td align="center"><img src="docs/images/en/reminders.png" width="260" alt="Reminders"><br>Reminders</td>
  </tr>
</table>

### SSH terminal, SFTP and TCP test

- Full-screen xterm terminal: password or key login (including encrypted keys), a special-keys row, command snippets
- SSH / SFTP survive a short trip to the background (the system decides on iOS, typically about 30 s; a fixed 30 s on Android); coming back continues the session and a longer absence closes it cleanly. For long-running work use tmux / screen on the server
- 4 terminal color schemes; prompts, IPs, paths and errors are colored automatically and the text is left untouched
- SFTP file manager: browse, upload, download, rename, move and delete, plus a text editor with syntax highlighting
- Single-target TCP test; SSH, SFTP and TCP all work with IPv6
- Host keys must be confirmed on first connect, and a changed key blocks the connection
- SSH, SFTP and TCP tests can go through a SOCKS5, HTTP or HTTPS proxy (saved under Settings › Proxies (Security section); the password stays in secure storage and is never backed up); if the proxy fails you get an error, never a silent fallback to a direct connection
- When a connection fails, tap the red banner or “Details ›” to open Error Details: the failing stage, the target, the proxy used and the original error with passwords and keys removed, with a Copy button; typing `exit` to leave a session is not an error

<table>
  <tr>
    <td align="center"><img src="docs/images/en/terminal.png" width="260" alt="SSH terminal"><br>SSH terminal</td>
    <td align="center"><img src="docs/images/en/sftp.png" width="260" alt="SFTP files"><br>SFTP files</td>
    <td align="center"><img src="docs/images/en/sftp-editor.png" width="260" alt="SFTP text editor"><br>Text editor</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/en/tcp.png" width="260" alt="TCP test"><br>TCP test</td>
    <td></td>
    <td></td>
  </tr>
</table>

### Settings, backup and About

- JSON ledger export (with a preview of what is included) and restore into an empty ledger
- Providers, language, appearance and reminder permission live in Settings
- Settings › About › What's New lists versions newest first; released notes match the GitHub release with the same tag, while unreleased entries have no release link. The license and open-source components are also available

<table>
  <tr>
    <td align="center"><img src="docs/images/en/providers.png" width="260" alt="Providers"><br>Settings › Providers</td>
    <td align="center"><img src="docs/images/en/settings.png" width="260" alt="Settings"><br>Settings</td>
    <td align="center"><img src="docs/images/en/about.png" width="260" alt="About"><br>About</td>
  </tr>
</table>

## See it in action

<table>
  <tr>
    <td align="center"><img src="docs/images/en/add-server.gif" width="260" alt="Add a server"><br>Add a server: search and pick a provider</td>
    <td align="center"><img src="docs/images/en/terminal.gif" width="260" alt="SSH terminal"><br>SSH: trust the host key, run commands, switch colors</td>
    <td align="center"><img src="docs/images/en/renew.gif" width="260" alt="Record a renewal"><br>Record a renewal and see the new due date</td>
  </tr>
</table>

## Privacy and safety

- **No account, no telemetry.** Apart from the SSH / SFTP / TCP connections you start yourself, the only network request is downloading the public provider directory (`catalog/` in this repository, from GitHub raw with a jsDelivr mirror). The request carries no ledger data. Update-on-launch can be turned off in Settings › Providers.
- **SSH passwords and keys live only in the device's secure storage** (iOS Keychain / Android Keystore). Viewing them needs device authentication, and they are never exported.
- **A changed host key blocks the connection** until you verify it again.
- **Proxy passwords are kept the same way**, in secure storage and never in backups. Proxies apply only to the SSH / SFTP / TCP connections you start, and never fall back to direct.
- **Error Details live in memory only**, with passwords, passphrases, keys and proxy credentials removed before you copy them; they are never saved, logged or exported.
- **JSON backups are not encrypted, and they contain no credentials or proxies.** Names, addresses and costs are plain text, so store the file carefully.
- **Archiving is not cancelling.** Archiving a server in the app does not cancel the service with the provider or stop billing.
- **Payments are bookkeeping.** The app never pays anyone.
- **Valuations and FX rates are for reference only.** They are computed from the figures you enter and are not quotes.

For the full boundaries see the [developer guide](docs/DEVELOPMENT.md) (Chinese) and the wiki's Security and Privacy page.

## Install

This branch contains **0.9.0 in development (unreleased)**, with the Due view, server directory and group-scoped payment improvements (see the [changelog](CHANGELOG.en.md)). Build from source with Flutter 3.47.6 (stable).

```sh
git clone https://github.com/zqcli/vps-tell-you.git
cd vps-tell-you
flutter pub get --enforce-lockfile
```

- **iOS** (iOS 15 or later): requires macOS and Xcode. Open `ios/Runner.xcworkspace`, pick your Apple ID's Team under Signing & Capabilities (change the Bundle Identifier to your own if needed), connect your iPhone and run a Release build. A free Personal Team signature **expires after 7 days**, after which the app must be re-signed and reinstalled; a paid developer account does not have this limit.
- **Android** (Android 7.0 / API 24 or later): install the Android SDK and JDK 17, then
  ```sh
  flutter build apk --release --target-platform android-arm64,android-x64
  ```
  The APK is signed with the debug key. It is fine for installing on your own device, but it is not a store-ready package.

Step-by-step instructions are on the wiki [Install](https://github.com/zqcli/vps-tell-you/wiki/Install-EN) page.

## Quick start

1. Open the app. The ledger starts empty.
2. Tap **+**, enter a name, search for and pick a provider, then save.
3. Fill in the due date and cost; set an expiry reminder for the server if you want one.
4. Add an SSH password or key for the server, verify and confirm the host key on first connect, then open the terminal.
5. After you renew with the provider, record the payment on the server; the due date moves forward.

More in the wiki [Quick-Start](https://github.com/zqcli/vps-tell-you/wiki/Quick-Start-EN) page.

## Provider directory

Provider names, logos and descriptions live in [`catalog/`](catalog/). They are not bundled with the app: it downloads and caches them, and uses the cache offline. Your provider is missing?

1. Add `provider.json` (and an optional `logo.png`) under `catalog/providers/<id>/`.
2. Run `python3 tool/build_catalog.py` to validate and regenerate `index.json`.
3. Open a pull request.

Field rules and logo requirements are in [catalog/README.md](catalog/README.md) (Chinese). PRs are welcome. Names and logos in the directory are trademarks or copyrights of their respective owners, used for identification only, and imply no affiliation or endorsement.

## Roadmap

These are plans, not promises:

- Prebuilt releases and TestFlight, so you don't have to build it yourself
- Persisting the terminal color scheme and highlighting switch (currently for the running session only)
- Growing the remote provider directory through pull requests

## Contributing

Issues and pull requests are welcome. Please read the [developer guide](docs/DEVELOPMENT.md) (Chinese) and the wiki [Contributing](https://github.com/zqcli/vps-tell-you/wiki/Contributing-EN) page first. Before submitting, run:

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
VPS_SSH_FIXTURE_PYTHON="$PWD/.ssh-test-venv/bin/python" flutter test   # candidate verification: docs/STATUS.md
python3 tool/build_catalog.py --check
```

The full SSH protocol and proxy tests need Python dependencies (`.ssh-test-venv`); see the developer guide for setup. Never commit real passwords, private keys, API tokens or user databases.

## Documentation

- [Wiki home](https://github.com/zqcli/vps-tell-you/wiki/Home-EN): installation, usage, FAQ
- [Changelog](CHANGELOG.en.md) ([中文](CHANGELOG.md))
- [Developer guide](docs/DEVELOPMENT.md) (Chinese): code layout, data rules, migrations, security boundaries, tests
- [`docs/`](docs/): [providers](docs/PROVIDERS.md), [IPv6](docs/IPV6.md), [SSH terminal](docs/SSH_TERMINAL_UX.md), [localization](docs/LOCALIZATION.md), [status](docs/STATUS.md) (Chinese)

## License

Released under the [MIT License](LICENSE), Copyright (c) 2026 zqcli and contributors. Third-party components keep their own licenses; see [docs/LICENSES.md](docs/LICENSES.md) for the audit, or Settings › About › Open-source components in the app for the full texts. Provider names and logos belong to their respective owners and are used for identification only.

## Support

VPS Tell You is free and open source. No ads, no purchases, no account. For help and bug reports see [SUPPORT.en.md](SUPPORT.en.md); for data and privacy see [PRIVACY.en.md](PRIVACY.en.md). You can support the project by starring the repository, reporting issues or sending improvements.
