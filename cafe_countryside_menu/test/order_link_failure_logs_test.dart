// phase25-pre C step 8 (01 section 9): a forced failure in each helper writes
// exactly one Bug Log. (The repository's own failures are in
// order_link_repository_test.dart.)
import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/data/order_link_repository.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_view.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/recent_order_link.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

class _Store extends MemoryStore {
  bool failRead = false, failWrite = false, failRemove = false;
  @override
  String? read(String key) => failRead ? throw StateError('no $kLinkId') : super.read(key);
  @override
  void write(String key, String value) => failWrite ? throw StateError('no $value') : super.write(key, value);
  @override
  void remove(String key) => failRemove ? throw StateError('no') : super.remove(key);
}

class _Buggy extends OrderLinkRepository {
  const _Buggy() : super(posProjectId: 't', posWebApiKey: 't', businessId: 't');
  @override
  Future<OrderLinkView> fetchOrderLink(String linkId) async => throw StateError('bug near $linkId');
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  final logs = captureBugLogs();

  ProviderContainer container(_Store store, {OrderLinkRepository? repo}) {
    final c = ProviderContainer(overrides: [
      localStoreProvider.overrideWithValue(store),
      if (repo != null) orderLinkRepositoryProvider.overrideWithValue(repo),
      cafeOverride(),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  void oneLog(String type) {
    expect(logs, hasLength(1), reason: logs.map(logText).join('\n---\n'));
    expect(logs.single['type'], type);
    expect(logs.single['source'], 'OrderLink.page');
    expect(logText(logs.single), isNot(contains(kLinkId)));
  }

  test('saved link unreadable', () async {
    final store = _Store()..failRead = true;
    expect(container(store).read(recentOrderLinkProvider), isNull);
    await _settle();
    oneLog('WARN');
  });

  test('link not saved', () async {
    final store = _Store();
    final c = container(store)..read(recentOrderLinkProvider);
    store.failWrite = true;
    c.read(recentOrderLinkProvider.notifier).remember(kLinkId);
    await _settle();
    oneLog('WARN');
  });

  test('link not forgotten', () async {
    final store = _Store();
    final c = container(store)..read(recentOrderLinkProvider);
    c.read(recentOrderLinkProvider.notifier).remember(kLinkId);
    store.failRemove = true;
    c.read(recentOrderLinkProvider.notifier).forget(onlyId: kLinkId);
    await _settle();
    oneLog('WARN');
  });

  test('an unforeseen error while loading the page: error screen and one ERROR', () async {
    final c = container(_Store(), repo: const _Buggy());
    final sub = c.listen(orderLinkProvider(kLinkId), (_, _) {});
    await _settle();
    expect(sub.read().phase, LinkPhase.error);
    oneLog('ERROR');
  });

  test('App Check token that throws: one WARN, and the read still happens', () async {
    final client = ScriptedClient([linkReply('valid')]);
    await linkRepo(client, appCheckStarted: true, token: () async => throw StateError('blocked')).fetchOrderLink(kLinkId);
    await _settle();
    expect(client.requests, hasLength(1));
    oneLog('WARN');
  });
}
