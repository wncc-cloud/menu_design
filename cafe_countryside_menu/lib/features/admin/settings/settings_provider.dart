import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../menu/presentation/menu_provider.dart';
import '../../shared/models/business_model.dart';
import '../shared_admin_business_provider.dart';
import '../../shared/repositories/business_repository.dart';
import '../../../core/activity/activity_log.dart';
import '../../../core/logging/client_log.dart';
import '../auth/auth_provider.dart';
import '../team/team_providers.dart' show actorFromAdmin;

part 'settings_provider.g.dart';

@riverpod
BusinessRepository settingsBusinessRepository(Ref ref) =>
    BusinessRepository(FirebaseFirestore.instance);

@riverpod
class SettingsNotifier extends _$SettingsNotifier {
  @override
  Future<BusinessModel?> build() async {
    return ref.read(settingsBusinessRepositoryProvider).fetchBusiness();
  }

  Future<String?> save(BusinessModel business) async {
    // Captured BEFORE the await (auto-disposed notifier): who, and what was there.
    final actor = actorFromAdmin(ref.read(currentAdminProvider).asData?.value);
    final before = state.asData?.value?.settingsFields();
    try {
      await ref
          .read(settingsBusinessRepositoryProvider)
          .saveSettings(business);
      state = AsyncValue.data(business);
      // The Dashboard and the customer pages read the cached businessProvider:
      // refresh it so "Self-ordering: Off" does not linger after a save.
      ref.invalidate(businessProvider);
      ref.invalidate(adminBusinessProvider); // the owner's tools switch lives there
      final changed = changedSettingNames(before, business.settingsFields());
      activityLog.record(
        actor,
        ActivityEvent(
          action: changed.contains('adminToolsEnabled') ? 'tools.switch' : 'settings.save',
          area: 'settings',
          summary: '${changedFieldsText(changed)} — LIVE',
        ),
        window: Duration.zero,
      );
      return null;
    } catch (e, st) {
      logClientError('Settings.save', e, stackTrace: st);
      return e.toString();
    }
  }
}

/// Names of the settings whose value differs (never the values themselves).
List<String> changedSettingNames(Map<String, dynamic>? before, Map<String, dynamic> after) {
  if (before == null) return after.keys.toList()..sort();
  final out = <String>[];
  for (final k in after.keys) {
    if ('${before[k]}' != '${after[k]}') out.add(k);
  }
  out.sort();
  return out;
}
