# Changelog

<!--
How to add entries (the app shows this file under Settings / About / What’s New):
1. Add a release heading at the top: `## 0.2.0 — 2026-11-01`, or `## 0.2.0 — Unreleased`.
2. Group entries under `### Added`, `### Changed`, `### Fixed` and `### Removed` as needed
   (they match 新增 / 变更 / 修复 / 移除 in the Chinese CHANGELOG.md).
3. Start each entry with `- ` and write one user-facing sentence; indent
   continuation lines by two spaces; `**bold**` is available for emphasis.
4. Update CHANGELOG.md as well; when releasing, change kAppVersion in
   lib/core/app_info.dart together with version in pubspec.yaml.
This comment is not shown.
-->

## 0.9.1 — 2026-12-27

### Added

- **Automatic public exchange rates and 10 currencies**: supports CNY, USD, EUR, HKD, GBP, JPY, CAD, AUD, SGD and TWD; downloads public rates on launch over HTTPS with a fallback mirror (skipping repeat downloads for 12 hours), with one-tap refresh, offline cache preservation, manual override and automatic protection for existing manual rates
- **Multi-currency display modes**: choose Converted + original, Converted only or Original currency only in Currency & Rates across the server list and details; missing rates fall back honestly to the original currency
- **Encrypted ledger backups (v3) and flexible restore**: export plain JSON or encrypt backups locally with a passphrase (AES-256-CTR + PBKDF2-HMAC-SHA256 + HMAC-SHA256), with optional snippets, SSH settings, reminder rules and app preferences; restore into an empty ledger, merge or overwrite with upfront local impact counts
- **Ops hub and quick access**: dedicated Ops tab brings together quick SSH, standalone SFTP, TCP checks, Security, Proxies, snippets and terminal display; one-tap SSH from server list and detail, inline credential creation, in-place reconnect on drop and live terminal font resizing
- **SFTP bookmarks and batch delete**: save remote directory bookmarks, multi-select batch deletion and extra confirmation for non-empty directories
- **Tags, hardware presets, panel URLs and archive deletion**: filter by custom tags, pick hardware presets, store cleaned provider panel URLs (rejecting credentials, query strings and fragments), clear built-in demo data in one step and permanently delete individual archived servers

### Changed

- **Refactored Ledger workspace**: top sub-tabs organize Overview, Calendar, Payments and Valuation; Calendar uses an inline interactive month grid, Payments adds period totals with quick Record entry, and Valuation becomes a single live flow with progressive disclosure for advanced dates and transfer quotes
- **Light-mode Hero palette and unified Settings**: Overview, Valuation and Server Detail Hero cards switch to a soft blue-white gradient with dark ink in Light mode while meeting WCAG AA contrast in both themes; Settings and About adopt unified semantic color icons, all 13 Settings rows keep an equal 48px single-line height at standard widths, and redundant small hints are trimmed across the app
- **Reminder management**: batch-toggle reminders globally or by group, edit the default lead-days template and keep large fleets responsive with a compact preview list

### Fixed

- **SSH connection and reconnect safety**: verify live database server, SSH config, credential and proxy state before one-tap connect and reconnect, block stale saved targets, reset terminal modes and drafts on reconnect and stop connecting when saving SSH settings fails or conflicts
- **FX editing and concurrency consistency**: lock rate inputs while syncing, confirm before replacing dirty drafts on refresh or overwriting newer rates on save, silently drop stale requests (including late errors) without overwriting manual edits or restored backups and clearly distinguish no-cache, kept-cache and reload failures
- **Backup disclosure and finance accuracy**: disclose exact local SSH, reminder, snippet and SFTP bookmark counts before overwrite restore, check provider catalog identity during merge to avoid misattribution and fix edge cases in partial FX coverage, unconverted multi-currency subtotals, cross-month 30-day renewals and revoked-payment accessibility semantics

## 0.9.0 — Unreleased

### Changed

- All remains the default. Collapse groups, see what matched a search, or press and hold to check the address and billing details
- Due highlights time remaining and separates overdue servers, the next seven days and later dates when sorted by date
- Switch the renewal list to a calendar and tap a day for its subtotal. Swipe right on an actual renewal to log a payment, then open the saved record
- Compare the old and new due dates before checking the payment confirmation box
- Check the connection and remote path while working in SFTP. New file actions pause while changing directories
- Check the actual SSH and SFTP destination beside the connection buttons. Enter addresses and billing first, with a prompt before discarding changes
- Home statistics now open the exact overdue or next-30-days filter, or the Costs tab
- Costs shows the monthly estimate and the next three renewals first. Tap the heading for the full list. Payment records, remaining value and the calculator are grouped below
- Review missing details, exchange rates and due dates separately. Compare the total paid for multiple cycles with the reference price
- Shorter instructions on server, form, tool and reminder screens keep warnings and confirmations visible
- Swipe right in the directory to copy an address or duplicate a server, or in Due to open a payment draft. Choose sort order and payment date ranges in place
- Search longer server lists by name or address. SSH shows both the matching address and the connection target when they differ
- Drag groups to reorder them, swipe left to manage groups or snippets, and swipe right in SFTP to copy a path
- Choose a group and display currency in one sheet. Pick payment and exchange rate dates with a wheel and confirm before discarding edits

### Fixed

- Saving or deleting a payment or saving rates no longer dismisses a page opened during the operation
- Hide revealed proxy passwords when another page covers the form or the app leaves the foreground, just like saved credentials
- Keep late errors from a previous SSH connection out of the new session’s error details
- Sorting keeps the current filters. Opening monthly costs from Servers shows all groups
- When switching to a shorter month, the date picker now waits for the day to settle before accepting the date
- Keep payment actions within the selected group and ask for confirmation again after changes to the amount, currency or renewal period
- Review changed SFTP destinations before connecting and confirm before recreating deleted files. Stop unsafe replacements without deleting the original
- Improve large-text display of home categories, IPv6 and connection details, and complete accessibility semantics for statistics and tool actions

## 0.8.0 — Unreleased

### Changed

- **Calmer colours**: one accent colour (blue, for things you can tap and what is selected) plus a few status colours — amber = due within 30 days, red = overdue / error / delete, green = real success / online. Cards, avatars, icon tiles and expiry labels are neutral grey, and the cost-distribution chart uses shades of one colour instead of a rainbow
- **Monthly-cost and calculator result cards**: neutral background with a large amount instead of a blue gradient; the shared PNG follows
- **iOS 26 / 27 style navigation bar**: secondary buttons are monochrome and share one glass capsule, only the single primary action (“+”, “Save”) keeps the accent colour; the back button is a round chevron; the large title collapses continuously into the small one while scrolling, and the top edge blurs in softly as content slides under the bar (no more sudden switch)
- **Tab bar**: the selected tab sits on a sliding glass “lens” that springs to the new tab and stretches along the way; press and drag across the bar to scrub, with a light tap on every tab you pass and selection on release; tapping the current tab again scrolls to the top; pages switch with a very short fade instead of sliding
- **Smoother push / pop**: buttons fade in on the page that arrives and out on the page being covered, following your finger on edge-swipe back; the page behind a sheet no longer flickers
- **Haptics and press feedback**: selection taps for segments / pickers / tabs, a light tap for swipe actions and favourites, a medium tap when a save succeeds, a heavy tap before destructive confirmations; buttons and cards spring slightly when pressed. All motion is switched off with Reduce Motion
- The Archived notice now disappears after 5 seconds; Undo is available until then
- Empty states share one look: icon, one sentence and one action — also for “no results” and “failed to load”
- Secondary text has higher contrast (≥ 4.5:1 in light and dark); date numerals are neutral, only “N days left” is coloured by status

- Improve responsiveness when searching or changing favorites, appearance, exchange rates and groups, with fewer unrelated data refreshes and reminder reschedules
- Improve payment history, cost details, renewal and archive lists with many records while keeping the existing layout and interactions
- Reduce resource use during long SFTP downloads and improve directory refreshes after multiple uploads and progress updates when file size is unknown
- Improve caret movement in the SFTP text editor and restoration of larger ledger backups while preserving validation and cancellation behavior
- Separate search and filter notifications into `ServerListState`, cache finance projections and lazily build long finance and archive lists; split `LedgerStore` into server, finance, security and snippet modules and move management pages into their owning modules
- Recheck credentials and proxies by ID, revision and secret reference before connecting; restore backups with a batch inside one transaction, retaining rollback, cancellation and security regressions. Schema remains v14, backups write v2 and read v1/v2, with no new dependencies

### Fixed

- The page underneath no longer briefly grows a back button while a detail page slides in
- Long titles in sheet toolbars (for example “Currencies & Reference Rates”) are no longer cut off too early
- Search fields now show Cancel while active; Cancel, the keyboard’s Search key or scrolling put the keyboard away, in every search field
- English layout fixes: the Servers summary keeps three columns and hardware values stay on one line; shorter search hints and form rows. Show Approx only for actual currency conversion, not again when the original currency already matches the display currency
- Tapping empty space around search also dismisses the keyboard; mobile remaining-value PNG previews offer system sharing only, without a separate local-save button

## 0.6.1 — 2026-10-23

### Changed

- The remaining-value PNG preview now offers Share only; use the share sheet to save the image or save to Files

### Fixed

- The “Archived · Undo” message after archiving now disappears after a few seconds (it used to stay at the bottom until swiped away); other messages with an action button are fixed the same way

## 0.6.0 — 2026-10-20

### Added

- **Privacy Policy and Support**: Settings › About now has a Privacy Policy page (also published on GitHub) that explains what stays on your device and what is sent over the network, and a Support row that copies the support link
- **SSH, SFTP and TCP tests can go through a proxy**: SOCKS5, HTTP and HTTPS proxies are saved under Settings › Proxies (the password stays in secure storage and is never exported or backed up) and chosen in the SSH connection settings; the terminal and SFTP share that connection. The TCP test can use a saved proxy or a temporary one, and empty means direct; a success through a proxy only shows the proxy can reach the target
- **Duplicate a server**: swipe a server row to the right (or use the long-press menu) and choose Duplicate to open a new Add Server form named “… copy”, prefilled with the provider, group, region, purpose, OS, hardware and price. IP addresses and hostname, dates, notes, payments and SSH settings are not copied, and nothing is saved until you tap Save
- **See the original error behind SSH, SFTP and TCP failures**: tap the message or its “Details ›” link to open Error Details, showing what failed (DNS / TCP, proxy, SSH handshake, host key, authentication, shell channel, SFTP), the target `user@host:port`, the proxy used, the time and the raw error text (SocketException, SSHAuthFailError, the SOCKS5 reply code, the HTTP status line, the remote exit status), with a Copy button. Passwords, passphrases, private keys, proxy credentials and Authorization headers are removed first; the text lives in memory only and is never saved, logged or exported. A connection you canceled yourself shows no button

### Changed

- **Restrained iOS 26 "Liquid Glass" look**: on iOS 26 and later the tab bar floats as a capsule, and navigation buttons, the search field, and the top and close button of bottom sheets use glass — light blur and saturation, a thin specular rim, a barely visible inner highlight. Lists, cards and other content are unchanged
- iOS 18 and earlier keep the classic frosted look; with Increase Contrast on, surfaces turn opaque
- **Going to the background no longer disconnects SSH at once**: the app asks iOS for a little background time (the system decides, typically about 30 s). Coming back in time continues the terminal untouched; otherwise the session is closed cleanly and you see “SSH session to … ended because the app stayed in the background”. SFTP behaves the same, and a running transfer is cancelled when the time runs out
- Swiping a server row to the left now offers only SSH and Favorite; Archive moved to the long-press menu (still with its confirmation)
- **Performance**: the server list builds only the rows on screen (1,000 servers open in 0.7 s instead of 3.4 s; search is about 10× faster); switching tabs no longer rebuilds the other open pages; Costs caches its figures per ledger revision; moving the caret in the SFTP editor no longer re-lays out the whole file, and transfer progress no longer rebuilds the page
- Typing `exit` / `logout` in the terminal no longer shows an error, just “You left the SSH session”; network drops, server-side closes and signals still show Error Details
- About › What’s New lists versions (newest first); tap one to read its notes, which match the GitHub release of the same tag
- **The first App Store release is iPhone-only**: iPad is not supported for now (it runs in iPhone compatibility mode)

## 0.5.0 — 2026-10-16

### Added

- **Server ledger**: record name, IPv4 / IPv6 / hostname, purpose, specs and notes; search, groups, favorites, due-date filters and sorting; archived servers can be restored
- **Local first**: data lives in a SQLite database on your device, the ledger starts empty and no account is needed; an unreadable database is never deleted automatically
- **Cost overview**: subtotals in original currencies, known / unknown coverage, provider and group breakdowns, and 30-day and six-month forecasts
- **Payments and renewals**: record payments and renew 1–3 cycles with duplicate-submit protection and safe undo; it only keeps records and never pays a provider
- **Exchange rates and calculator**: manual USD / EUR to CNY reference rates; the remaining-value calculator supports quotes and fees, and can copy text or save a PNG
- **Expiry reminders**: choose how many days ahead each server reminds you; local notifications that never include names, addresses or amounts
- **SSH terminal**: full-screen xterm with password or key login (including encrypted keys), a special-keys row, command snippets; the terminal closes when the session ends
- **Terminal schemes and smart highlighting**: 4 color schemes, with prompts, IPs, paths and errors colored automatically and the text left untouched
- **SFTP file manager**: browse, upload, download, rename, move and delete, plus a text editor with syntax highlighting
- **Host key verification**: confirm on first connect; a changed key blocks the connection
- **TCP test**: check a single host and port, IPv6 included
- **IPv6**: SSH, SFTP and TCP tests all work with IPv6 addresses
- **Provider directory**: names, logos and descriptions of 88 cloud and VPS providers, searchable when you pick one; you can still create your own
- **Credential storage**: passwords and keys are kept in the system secure storage and need device authentication to view
- **Local backup**: export the ledger as JSON (with a preview of what is included) and restore it into an empty ledger; credentials and host trust are never included
- **Bilingual interface**: Simplified Chinese and English, or follow the system
- **Appearance**: light, dark or follow the system
- **About page**: version, changelog, source code, license and open-source components

### Changed

- The interface was redesigned in an iOS style, with consistent components and interactions throughout
- New name styling, VPS Tell You, and a new app icon: a server stack inside a renewal countdown ring
- The provider directory is downloaded from GitHub and cached, and the cache is used offline; the app never uploads your ledger
- The project is open source under the MIT license, free to use, with no ads, purchases or account

### Removed

- Panel adapters: servers are no longer imported or synced from provider panels
- Plans: servers no longer link to a plan, and backups no longer contain plan fields
