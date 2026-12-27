import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../core/app_info.dart';
import 'about_common.dart';
import 'changelog.dart';

/// Asset holding the changelog for [languageCode]; Chinese is the fallback.
String changelogAsset(String languageCode) =>
    languageCode == 'en' ? 'CHANGELOG.en.md' : 'CHANGELOG.md';

// Uncached: the text is read once per visit and never kept in memory.
Future<String> _loadAsset(String asset) =>
    rootBundle.loadString(asset, cache: false);

/// Settings › About › What's New: renders the bundled changelog.
class ChangelogPage extends StatefulWidget {
  const ChangelogPage({super.key, this.load});

  /// Test seam; defaults to `rootBundle.loadString`.
  final Future<String> Function(String asset)? load;

  @override
  State<ChangelogPage> createState() => _ChangelogPageState();
}

class _ChangelogPageState extends State<ChangelogPage> {
  Future<List<ChangelogRelease>>? releases;
  String? asset;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = changelogAsset(Localizations.localeOf(context).languageCode);
    if (next == asset) return;
    asset = next;
    releases = (widget.load ?? _loadAsset)(next).then(parseChangelog);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppScaffold(
      title: l10n.r11AboutWhatsNew,
      largeTitle: false,
      children: [
        FutureBuilder<List<ChangelogRelease>>(
          future: releases,
          builder: (context, snapshot) {
            if (snapshot.hasError || (snapshot.data?.isEmpty ?? false)) {
              return AboutNotice(l10n.r11ChangelogUnavailable);
            }
            final data = snapshot.data;
            if (data == null) return const AboutLoading();
            return AppSection(
              topSpacing: 12,
              footer: l10n.r17ChangelogFooter,
              children: [
                for (final release in data)
                  AppRow(
                    key: ValueKey('changelog-${release.version}'),
                    title: release.version,
                    subtitle: release.label.isEmpty ? null : release.label,
                    value: release.version == kAppVersion
                        ? null
                        : l10n.r17ChangelogCount(release.bulletCount),
                    trailing: release.version == kAppVersion
                        ? StatusPill(
                            l10n.r17CurrentVersion,
                            tone: AppTone.blue,
                          )
                        : null,
                    chevron: true,
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChangelogReleasePage(release: release),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// One version: its sections, and the matching GitHub release when tagged.
class ChangelogReleasePage extends StatelessWidget {
  const ChangelogReleasePage({super.key, required this.release});
  final ChangelogRelease release;

  String get releaseUrl => '$kRepoUrl/releases/tag/${release.tag}';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppScaffold(
      title: release.version,
      largeTitle: false,
      children: [
        if (release.label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
            child: Text(release.label, style: context.footnoteStyle),
          ),
        for (final section in release.sections) _Section(section),
        if (release.released)
          AppSection(
            children: [
              AppRow(
                key: const ValueKey('changelog-github-release'),
                leading: const AppIconSquare(
                  icon: Icons.sell_outlined,
                  color: AppTints.accent,
                ),
                title: l10n.r17GithubRelease,
                subtitle: release.tag,
                onTap: () => copyAboutLink(
                  context,
                  releaseUrl,
                  (l10n) => l10n.r17ReleaseLinkCopied,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.section);
  final ChangelogSection section;

  @override
  Widget build(BuildContext context) {
    final bullets = <Widget>[];
    final notes = <Widget>[];
    for (final item in section.items) {
      if (item.bullet) {
        bullets.add(AboutBullet(item.text));
      } else {
        notes.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(
              boldSpans(item.text),
              style: context.footnoteStyle,
            ),
          ),
        );
      }
    }
    final paragraphs = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: notes,
    );
    // Paragraphs without bullets (or a lone intro) are plain text, not an
    // empty card.
    if (bullets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
        child: paragraphs,
      );
    }
    return AppSection(
      header: section.title,
      footerWidget: notes.isEmpty ? null : paragraphs,
      children: bullets,
    );
  }
}
