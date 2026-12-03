import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/data/resources/game_package_manifest.dart';

Map<String, Object> manifest({
  String entryScreen = 'ui/home.jui',
  List<Map<String, Object>>? files,
  int? totalSizeBytes,
}) {
  final entries = files ??
      [
        {
          'path': 'ui/home.jui',
          'sizeBytes': 12,
          'sha256': 'a' * 64,
        },
        {
          'path': 'locales/en_us.json',
          'sizeBytes': 8,
          'sha256': 'b' * 64,
        },
      ];

  return {
    'schemaVersion': 1,
    'packageId': 'gtn2.game',
    'packageVersion': '2.1.0',
    'minimumHostVersion': '2.0.0',
    'hostApiVersion': 1,
    'juiApiVersion': 1,
    'luaApiVersion': 1,
    'entryScreen': entryScreen,
    'totalSizeBytes': totalSizeBytes ??
        entries.fold<int>(
          0,
          (sum, item) => sum + (item['sizeBytes']! as int),
        ),
    'files': entries,
  };
}

void main() {
  group('GamePackageManifest', () {
    test('parses a valid manifest and freezes its file inventory', () {
      final parsed = GamePackageManifest.fromJson(manifest());

      expect(parsed.packageId, 'gtn2.game');
      expect(parsed.packageVersion, '2.1.0');
      expect(parsed.entryScreen, 'ui/home.jui');
      expect(parsed.totalSizeBytes, 20);
      expect(parsed.files, hasLength(2));
      expect(parsed.files.first.sha256, 'a' * 64);
      expect(
        () => parsed.files.add(parsed.files.first),
        throwsUnsupportedError,
      );
    });

    test('parses exact manifest bytes', () {
      final bytes = utf8.encode(jsonEncode(manifest()));

      expect(
        GamePackageManifest.fromBytes(bytes).entryScreen,
        'ui/home.jui',
      );
    });

    test('rejects an unsupported schema', () {
      final value = manifest()..['schemaVersion'] = 2;

      expect(
        () => GamePackageManifest.fromJson(value),
        throwsFormatException,
      );
    });

    test('rejects path traversal and absolute paths', () {
      for (final unsafePath in [
        '../outside.txt',
        'ui/../../outside.txt',
        '/ui/home.jui',
        r'ui\home.jui',
        'ui/C:drive.jui',
      ]) {
        final value = manifest(
          files: [
            {
              'path': unsafePath,
              'sizeBytes': 12,
              'sha256': 'a' * 64,
            },
          ],
          totalSizeBytes: 12,
        );

        expect(
          () => GamePackageManifest.fromJson(value),
          throwsFormatException,
          reason: unsafePath,
        );
      }
    });

    test('rejects duplicate file paths', () {
      final entry = {
        'path': 'ui/home.jui',
        'sizeBytes': 12,
        'sha256': 'a' * 64,
      };

      expect(
        () => GamePackageManifest.fromJson(
          manifest(files: [entry, entry], totalSizeBytes: 24),
        ),
        throwsFormatException,
      );
    });

    test('rejects mismatched totals and missing entry screens', () {
      expect(
        () => GamePackageManifest.fromJson(
          manifest(totalSizeBytes: 21),
        ),
        throwsFormatException,
      );
      expect(
        () => GamePackageManifest.fromJson(
          manifest(entryScreen: 'ui/start.jui'),
        ),
        throwsFormatException,
      );
    });

    test('rejects malformed hashes and oversized file entries', () {
      expect(
        () => GamePackageManifest.fromJson(
          manifest(
            files: [
              {
                'path': 'ui/home.jui',
                'sizeBytes': 12,
                'sha256': 'not-a-digest',
              },
            ],
            totalSizeBytes: 12,
          ),
        ),
        throwsFormatException,
      );
      expect(
        () => GamePackageManifest.fromJson(
          manifest(
            files: [
              {
                'path': 'ui/home.jui',
                'sizeBytes': GamePackageManifest.maxFileBytes + 1,
                'sha256': 'a' * 64,
              },
            ],
            totalSizeBytes: GamePackageManifest.maxFileBytes + 1,
          ),
        ),
        throwsFormatException,
      );
    });
  });
}
