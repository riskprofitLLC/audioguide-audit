// N10: реестр blob URL — revoke ровно один раз и никогда «в использовании».

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/audio/services/blob_url_registry.dart';


class Harness {
  Harness() {
    registry = BlobUrlRegistry(
      create: (bytes) {
        created.add(bytes);
        return 'blob:fake-${created.length}';
      },
      revoke: revoked.add,
    );
  }

  late final BlobUrlRegistry registry;
  final List<List<int>> created = [];
  final List<String> revoked = [];
}


void main() {
  test('acquire нового ключа создаёт blob; повторный acquire того же ключа — тот же URL без revoke', () {
    final h = Harness();
    final a1 = h.registry.acquire('url-1', [1, 2]);
    final a2 = h.registry.acquire('url-1', [1, 2]);
    expect(a2, a1);
    expect(h.created, hasLength(1));
    expect(h.revoked, isEmpty, reason: 'живой blob не revoke-ится при повторном acquire');
  });

  test('acquire другого ключа освобождает прежний (источник подменяется) — ровно один раз', () {
    final h = Harness();
    final a = h.registry.acquire('url-1', [1]);
    final b = h.registry.acquire('url-2', [2]);
    expect(b, isNot(a));
    expect(h.revoked, [a]);
    // Повторный acquire нового ключа — без лишнего revoke.
    h.registry.acquire('url-2', [2]);
    expect(h.revoked, [a]);
  });

  test('release освобождает ровно один раз; повторный release — no-op', () {
    final h = Harness();
    final a = h.registry.acquire('url-1', [1]);
    h.registry.release('url-1');
    h.registry.release('url-1');
    expect(h.revoked, [a]);
    expect(h.registry.liveCount, 0);
  });

  test('releaseAll освобождает все живые URL по одному разу', () {
    final h = Harness();
    final a = h.registry.acquire('url-1', [1]);
    final b = h.registry.acquire('url-2', [2]);
    // acquire url-2 уже освободил url-1.
    expect(h.revoked, [a]);
    h.registry.releaseAll();
    expect(h.revoked, [a, b]);
    expect(h.registry.liveCount, 0);
    // Повторный releaseAll ничего не делает.
    h.registry.releaseAll();
    expect(h.revoked, [a, b]);
  });

  test('release неизвестного ключа — no-op, revoke не вызывается', () {
    final h = Harness();
    h.registry.release('no-such');
    expect(h.revoked, isEmpty);
  });

  test('каждый созданный URL revoke-ится максимум один раз за жизнь реестра', () {
    final h = Harness();
    final urls = <String>[];
    for (var i = 0; i < 5; i++) {
      urls.add(h.registry.acquire('url-$i', [i]));
    }
    h.registry.releaseAll();
    expect(h.revoked.length, h.revoked.toSet().length,
        reason: 'ни один URL не освобождён дважды');
    expect(h.revoked.toSet(), urls.toSet());
  });
}
