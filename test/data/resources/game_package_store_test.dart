import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/data/resources/game_package_store.dart';

void main() {
  late Directory temporaryRoot;
  late GamePackageStore store;

  setUp(() async {
    temporaryRoot = await Directory.systemTemp.createTemp(
      'gtn2-package-store-',
    );
    store = GamePackageStore(
      root: Directory(
        [temporaryRoot.path, 'packages'].join(Platform.pathSeparator),
      ),
    );
  });

  tearDown(() async {
    if (await temporaryRoot.exists()) {
      await temporaryRoot.delete(recursive: true);
    }
  });

  Future<InstalledGamePackage> installFixture(
    String directoryName,
    String version,
  ) async {
    final directory = Directory(
      [
        storeRootPath(),
        'versions',
        directoryName,
      ].join(Platform.pathSeparator),
    );
    await directory.create(recursive: true);
    await File(
      [directory.path, 'manifest.json'].join(Platform.pathSeparator),
    ).writeAsString('{}');
    return InstalledGamePackage(
      version: version,
      directoryName: directoryName,
      manifestSha256:
          '44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a',
      installedAtMillis: 1000,
      bootSuccessful: false,
    );
  }

  String storeRootPath() => [
    temporaryRoot.path,
    'packages',
  ].join(Platform.pathSeparator);

  test('starts with no active package and resolves offline to null', () async {
    expect((await store.load()).active, isNull);
    expect(await store.resolveActiveDirectory(), isNull);
  });

  test(
    'activates a staged package and marks it known-good after boot',
    () async {
      final first = await installFixture('2.0.0', '2.0.0');

      await store.activate(first);

      final pending = await store.load();
      expect(pending.active?.version, '2.0.0');
      expect(pending.active?.bootSuccessful, isFalse);
      expect(pending.lastKnownGood, isNull);

      await store.markActiveBootSuccessful();

      final confirmed = await store.load();
      expect(confirmed.active?.bootSuccessful, isTrue);
      expect(confirmed.lastKnownGood?.version, '2.0.0');
      final activeDirectory = await store.resolveActiveDirectory();
      expect(activeDirectory, isNotNull);
      expect(await activeDirectory!.exists(), isTrue);
    },
  );

  test(
    'preserves and restores last-known-good after a failed new boot',
    () async {
      final first = await installFixture('2.0.0', '2.0.0');
      final second = await installFixture('2.1.0', '2.1.0');

      await store.activate(first);
      await store.markActiveBootSuccessful();
      await store.activate(second);

      expect((await store.load()).active?.version, '2.1.0');
      expect((await store.load()).lastKnownGood?.version, '2.0.0');

      expect(await store.rollbackToLastKnownGood(), isTrue);
      final restored = await store.load();
      expect(restored.active?.version, '2.0.0');
      expect(restored.active?.bootSuccessful, isTrue);
      expect(restored.lastKnownGood?.version, '2.0.0');
    },
  );

  test('refuses to activate a missing package or manifest', () async {
    final missing = InstalledGamePackage(
      version: '2.0.0',
      directoryName: 'missing',
      manifestSha256: 'a' * 64,
      installedAtMillis: 1000,
      bootSuccessful: false,
    );

    await expectLater(
      store.activate(missing),
      throwsA(isA<FileSystemException>()),
    );
    expect((await store.load()).active, isNull);
  });

  test('rejects unsafe package directory names from persisted metadata', () {
    expect(
      () => InstalledGamePackage.fromJson({
        'version': '2.0.0',
        'directoryName': '../outside',
        'manifestSha256': 'a' * 64,
        'installedAtMillis': 1000,
        'bootSuccessful': true,
      }),
      throwsFormatException,
    );
  });
}
