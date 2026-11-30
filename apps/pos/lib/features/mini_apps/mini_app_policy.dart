import '../../core/pos_api.dart';

/// Only navigation and bridge messages from the catalog's exact app origin are
/// accepted. A mini app cannot ask Flutter to proxy arbitrary API requests.
bool miniAppOriginAllowed(Uri expected, Uri? actual) =>
    actual != null &&
    {'http', 'https'}.contains(actual.scheme) &&
    {'http', 'https'}.contains(expected.scheme) &&
    actual.origin == expected.origin &&
    (expected.scheme == 'https' ||
        (expected.scheme == 'http' &&
            {'localhost', '127.0.0.1', '::1'}.contains(expected.host)));

class MiniAppEntry {
  MiniAppEntry(Json row)
    : id = row['id'] as String,
      name = row['name'] as String,
      description = row['description'] as String,
      entry = Uri.parse(row['entryUrl'] as String),
      revision = '${row['revision']}:${row['grantRevision']}';
  final String id, name, description, revision;
  final Uri entry;
}
