import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_endpoint.dart';
import 'pos_api.dart';
import 'register_access.dart';
import 'register_database.dart';

/// The original register keeps its database path and credential keys. Additional
/// businesses each have a separate database, device identity and PIN store.
class BusinessRegisters {
  BusinessRegisters(this.root);

  final Directory root;
  final _storage = const FlutterSecureStorage();
  late final _indexKey = 'emenu.pos.registers.${_digest(root.absolute.path)}';
  final _slugs = <String, String>{};
  String _active = '';
  String? _origin;

  String? get slug => _slugs[_active];
  String? get origin => _origin;
  Iterable<String> get alternatives =>
      _slugs.entries.where((e) => e.key != _active).map((e) => e.value);

  String _businessNameKey(String slug) => '$_indexKey.name.$slug';

  Future<String?> savedBusinessName(String slug) =>
      _storage.read(key: _businessNameKey(slug));

  Future<void> rememberBusinessName(String slug, String name) async {
    try {
      await _storage.write(key: _businessNameKey(slug), value: name);
    } catch (_) {
      // The business selector can still use the name for this session.
    }
  }

  static String _digest(String input) =>
      sha256.convert(utf8.encode(input)).toString();

  Future<void> restore() async {
    final raw = await _storage.read(key: _indexKey);
    if (raw == null) return;
    final index = jsonObjectFromString(raw);
    _active = index['active'] as String;
    _origin = index['origin'] as String;
    _slugs.addAll(Map<String, String>.from(index['businesses'] as Map));
  }

  Future<RegisterAccess> open([String? key]) async {
    final id = key ?? _active;
    if (id.isNotEmpty && !RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
      throw const FormatException('INVALID_BUSINESS_SLUG');
    }
    final dir = id.isEmpty ? root : Directory('${root.path}/businesses/$id');
    await dir.create(recursive: true);
    return RegisterAccess(
      RegisterDatabase.open(File('${dir.path}/register.sqlite')),
      vaultPrefix: id.isEmpty ? '' : '$_indexKey.$id.',
    );
  }

  Future<({String key, String slug})> resolve(
    String input,
    String currentSlug,
    String apiOrigin,
  ) async {
    final requested = input.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9-]{1,100}$').hasMatch(requested)) {
      throw const FormatException('INVALID_BUSINESS_SLUG');
    }
    _slugs[_active] = currentSlug;
    String? savedKey(String slug) =>
        _slugs.entries.where((entry) => entry.value == slug).firstOrNull?.key;
    final saved = savedKey(requested);
    if (saved != null) return (key: saved, slug: requested);
    final api = PosApi(apiOrigin);
    try {
      final reply = await api.request(
        ApiEndpoint.lookupBusiness,
        query: {'slug': requested},
      );
      final business = jsonObject(reply['business']);
      final canonical = business['slug'] as String;
      final name = (business['name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) {
        await rememberBusinessName(canonical, name);
      }
      return (
        key: savedKey(canonical) ?? _digest('${api.origin}/$canonical'),
        slug: canonical,
      );
    } finally {
      api.close();
    }
  }

  bool isActive(String key) => key == _active;

  Future<void> select(String key, String slug, String origin) async {
    final next = {..._slugs, key: slug};
    await _storage.write(
      key: _indexKey,
      value: jsonEncode({'active': key, 'origin': origin, 'businesses': next}),
    );
    _slugs.addAll(next);
    _active = key;
    _origin = origin;
  }
}
