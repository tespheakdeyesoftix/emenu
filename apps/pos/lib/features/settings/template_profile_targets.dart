part of 'setting_services.dart';

/// An empty selection is the register's current profile. All is resolved at save time.
class TemplateProfileTargets {
  const TemplateProfileTargets({this.all = false, this.ids = const {}});
  final bool all;
  final Set<String> ids;
}

class PartialReceiptSave implements Exception {
  PartialReceiptSave(this.profiles, this.cause);
  final List<String> profiles;
  final Object cause;
}

extension TemplateProfileSaving on SettingService {
  Future<List<Json>> templateProfiles(String expectedScope) async {
    _checkScope(expectedScope);
    final operator = register.operator.value!.id;
    final api = register.api;
    final profiles = await register.access.withSession(
      api,
      operator,
      (token) => api.pages(ApiEndpoint.profiles, 'profiles', token),
      profileId: register.installation.value!.profileId,
    );
    _checkScope(expectedScope);
    if (operator != register.operator.value?.id) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return profiles;
  }

  Future<List<Json>> resolveTemplateProfiles(
    String expectedScope,
    TemplateProfileTargets targets,
  ) async {
    _checkScope(expectedScope);
    final current = jsonObject(register.context['profile']);
    if (!targets.all &&
        (targets.ids.isEmpty ||
            (targets.ids.length == 1 && targets.ids.contains(current['id'])))) {
      return [current];
    }
    final available = await templateProfiles(expectedScope);
    final profiles = targets.all
        ? available
        : available.where((p) => targets.ids.contains(p['id'])).toList();
    if (profiles.isEmpty ||
        (!targets.all && profiles.length != targets.ids.length)) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return profiles;
  }

  Future<void> saveHostTemplates(
    String expectedScope,
    TemplateProfileTargets targets,
    Future<void> Function(String) write,
  ) async {
    final profiles = await resolveTemplateProfiles(expectedScope, targets);
    final setup = register.installation.value!;
    await register.database.transaction(() async {
      for (final profile in profiles) {
        _checkScope(expectedScope);
        if (register.paired.value) {
          throw const FormatException('kot_host_settings');
        }
        await write(
          PrinterMappingStore.scope(
            setup.apiOrigin,
            setup.businessId,
            profile['id'] as String,
          ),
        );
      }
    });
  }

  Future<void> saveScopedReceipt(
    String expectedScope,
    List<PosReceiptSettings> drafts, {
    required int expectedVersion,
    required Json baseline,
    required bool preferDraft,
    required TemplateProfileTargets targets,
    required int selectedTemplate,
    required Future<String?> Function() requestPassword,
  }) async {
    final templates = [...drafts];
    Future<void> saveCurrent() => saveReceiptVariants(
      expectedScope,
      templates.first,
      templates.skip(1).toList(),
      expectedVersion: expectedVersion,
      baseline: baseline,
      preferDraft: preferDraft,
    );
    if (!targets.all && targets.ids.isEmpty) return saveCurrent();
    final actor = register.operator.value?.id;
    final profiles = await resolveTemplateProfiles(expectedScope, targets);
    final id = register.installation.value!.profileId;
    final others = profiles.where((p) => p['id'] != id).toList();
    if (others.isNotEmpty) {
      final selected = templates[selectedTemplate].toJson();
      for (final kind in ['logo', 'bank_qr']) {
        final key = '${kind}_url';
        if (selected[key] case final String ref when ReceiptAssets.local(ref)) {
          selected[key] = await uploadStaged(expectedScope, kind, ref);
        }
      }
      templates[selectedTemplate] = PosReceiptSettings.fromConfig({
        'pos_receipt': selected,
      });
      await _copyReceiptToProfiles(
        expectedScope,
        others,
        selected,
        requestPassword,
      );
    }
    _checkScope(expectedScope);
    if (actor != register.operator.value?.id) {
      throw const FormatException('SELECTION_CHANGED');
    }
    if (profiles.any((p) => p['id'] == id)) {
      try {
        await saveCurrent();
      } catch (e) {
        if (others.isEmpty) rethrow;
        throw PartialReceiptSave([
          for (final p in others) p['name'] as String,
        ], e);
      }
    }
  }

  Future<void> _copyReceiptToProfiles(
    String expectedScope,
    List<Json> profiles,
    Json template,
    Future<String?> Function() requestPassword,
  ) async {
    final api = register.api;
    final setup = register.installation.value!;
    final actor = register.operator.value!;
    String? discovery;
    void check() {
      _checkScope(expectedScope);
      if (register.operator.value?.id != actor.id || !canSaveReceipt) {
        throw const FormatException('SELECTION_CHANGED');
      }
    }

    Future<void> release(String token) async {
      try {
        await api.request(
          ApiEndpoint.currentSession,
          method: 'DELETE',
          token: token,
        );
      } on Exception {
        // Short-lived sessions also expire on the server.
      }
    }

    Future<String> session(Json profile) async {
      String? parent = discovery;
      if (parent == null && profile['branch_id'] == setup.branchId) {
        parent = await register.access.passwordSessionForOperator(actor.id);
      }
      if (parent == null) {
        final password = await requestPassword();
        if (password == null) {
          throw const FormatException('PASSWORD_SESSION_REQUIRED');
        }
        check();
        final auth = await api.login(setup.businessSlug, actor.email, password);
        discovery = auth['token'] as String;
        if (auth['business_id'] != setup.businessId ||
            auth['user_id'] != actor.id) {
          throw const FormatException('WRONG_PROFILE');
        }
        parent = discovery!;
      }
      check();
      final result = await api.startSession(parent, profile['id'] as String);
      return result['token'] as String;
    }

    final completed = <String>[];
    try {
      for (final profile in profiles) {
        check();
        final id = profile['id'] as String;
        final name = profile['name'] as String;
        Future<void> copy(String token) async {
          const path = ApiEndpoint.posReceiptSettings;
          var response = await api.request(path, token: token);
          if (ReceiptAssets.needsExtraction(
            jsonObject(response['pos_receipt'] ?? {}),
          )) {
            check();
            await api.request(
              '$path/migrate-images',
              method: 'POST',
              token: token,
            );
            response = await api.request(path, token: token);
          }
          final previous = jsonObject(response['pos_receipt'] ?? {});
          final updated = receiptWithTemplate(previous, template);
          check();
          final result = await api.request(
            path,
            method: 'PUT',
            token: token,
            body: {
              ...updated,
              'expected_variants_version': previous['variants_version'] ?? 0,
            },
          );
          _checkScope(expectedScope);
          await register.database.cacheReceiptSettings(
            id,
            jsonObject(result['pos_receipt']),
          );
        }

        try {
          if (await register.access.tokenForOperator(
                api,
                actor.id,
                profileId: id,
              ) !=
              null) {
            await register.access.withSession(
              api,
              actor.id,
              copy,
              profileId: id,
            );
          } else {
            final token = await session(profile);
            try {
              await copy(token);
            } finally {
              await release(token);
            }
          }
        } catch (e) {
          final reason = switch (e) {
            PosApiError(:final message) => message,
            FormatException(:final message) => message.tr,
            _ => e.toString(),
          };
          final detail = 'template_profile_failed'.trParams({
            'profile': name,
            'reason': reason,
          });
          throw FormatException(
            completed.isEmpty
                ? detail
                : "${'template_saved_profiles'.trParams({'profiles': completed.join(', ')})}\n$detail",
          );
        }
        completed.add(name);
      }
    } finally {
      if (discovery != null) await release(discovery!);
    }
  }
}
