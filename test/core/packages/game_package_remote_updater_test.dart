import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_remote_updater.dart';

void main() {
  group('GamePackageRemoteUpdater configuration', () {
    test(
      'fails closed when remote package delivery is not configured',
      () async {
        final updater = GamePackageRemoteUpdater(
          manifestUrl: '',
          publicKeyBase64: '',
        );

        await expectLater(updater.refresh(), throwsStateError);
      },
    );

    test('rejects a non-HTTPS manifest URL before making a request', () async {
      final updater = GamePackageRemoteUpdater(
        manifestUrl: 'http://packages.example.test/manifest.json',
        publicKeyBase64: 'not-used',
      );

      await expectLater(updater.refresh(), throwsFormatException);
    });

    test(
      'does not load a remote package without a pinned public key',
      () async {
        final updater = GamePackageRemoteUpdater(
          manifestUrl: '',
          publicKeyBase64: '',
        );

        expect(await updater.loadActivePackage(), isNull);
      },
    );

    test('rejects manifest URLs containing embedded credentials', () async {
      final updater = GamePackageRemoteUpdater(
        manifestUrl:
            '***packages.example.test/manifest.json',
        publicKeyBase64: 'not-used',
      );

      await expectLater(updater.refresh(), throwsFormatException);
    });
  });
}
