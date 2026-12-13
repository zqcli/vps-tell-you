import '../core/search_match.dart';
import '../servers/ledger_controller.dart';
import 'provider_directory.dart';
import 'provider_record.dart';

/// Directory providers that have no local provider yet.
List<DirectoryProvider> notAddedDirectoryProviders(LedgerController ledger) {
  final added = {for (final p in ledger.providers) ?p.catalogId};
  return [
    for (final c in ledger.directory.providers)
      if (!added.contains(c.id)) c,
  ];
}

/// Linked providers match only their local name. Unlinked directory entries
/// match both languages and all aliases, sorted by the current display name.
({List<ProviderRecord> local, List<DirectoryProvider> catalog}) searchProviders(
  LedgerController ledger,
  String language,
  List<String> tokens,
  Map<String, String> folded,
) {
  bool matches(String text) =>
      matchesTokens(folded.putIfAbsent(text, () => foldSearch(text)), tokens);

  final local = [
    for (final provider in ledger.providers)
      if (tokens.isEmpty || matches(provider.name)) provider,
  ]..sort((a, b) => compareNames(a.name, b.name));
  final catalog = notAddedDirectoryProviders(ledger);
  if (tokens.isNotEmpty) {
    catalog.removeWhere((p) => !matches(p.searchNames.join('\u0001')));
  }
  catalog.sort(
    (a, b) => compareNames(a.nameFor(language), b.nameFor(language)),
  );
  return (local: local, catalog: catalog);
}
