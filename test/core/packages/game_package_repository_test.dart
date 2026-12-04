import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_repository.dart';

const _screen = '''screen "game.play" version 1 {
  column id "play.root" gap 16 {
    text id "play.title" key "game.title" style "headline"
    text id "play.range" key "game.range" style "body"
    input id "play.guess" bind "guess.value" type integer
    button id "play.submit" key "game.guess" action "game.submitGuess"
    text id "play.feedback" bind "guess.feedback" style "body"
    text id "play.money" bind "wallet.money" style "value"
  }
}
''';
const _economy =
    '{"schemaVersion":1,"currency":{"id":"money","displayName":"Money"},"guessing":{"minimum":1,"maximum":100,"baseReward":10,"streakBonusPerLevel":0.05},"automation":{"enabled":false}}\n';
const _upgrades =
    '{"schemaVersion":1,"upgrades":[{"id":"reward_multiplier","name":"Reward Multiplier","description":"Earn more Money for each correct guess.","maxLevel":100,"baseCost":25,"costMultiplier":1.35,"effectPerLevel":0.1},{"id":"range_mastery","name":"Range Mastery","description":"Unlock larger number ranges and bigger rewards.","maxLevel":10,"baseCost":250,"costMultiplier":2.0,"effectPerLevel":10},{"id":"auto_guesser","name":"Auto Guesser","description":"Unlock a helper that makes progress between visits.","maxLevel":20,"baseCost":1000,"costMultiplier":1.8,"effectPerLevel":1}]}\n';
const _locale =
    '{"schemaVersion":1,"strings":{"game.title":"Guess the Number","game.range":"Find the hidden number","game.guess":"Make a guess","wallet.money":"Money"}}\n';

const _manifest = '''
{
  "schemaVersion": 1,
  "packageId": "com.jarrlyyy.guessthenumber.game",
  "packageVersion": 1,
  "revision": 1,
  "minRuntimeApi": 1,
  "maxRuntimeApi": 1,
  "entryScreen": "game.play",
  "totalBytes": 1346,
  "files": [
    {"path":"screens/game_play.jui","kind":"ui","bytes":435,"sha256":"024f2a9ff29ba0fd0c8e4961f389f4870f13a043000a183d1821b8bb041ca9d0"},
    {"path":"content/economy.json","kind":"catalog","bytes":181,"sha256":"aa53fc086da4f9d52d9154547e9aaec470b4f91ccabd5c1dba4de56b46536557"},
    {"path":"content/upgrades.json","kind":"catalog","bytes":577,"sha256":"54e4d46e96fe4839596cc3ca99f6012f0d50042ee73334cb8908e9b07c8f504a"},
    {"path":"localization/en_us.json","kind":"localization","bytes":153,"sha256":"418ed787ded263a457989f2eac8bd9868d5b2b25fb4d721f0ce7c505c24c7e6c"}
  ]
}
''';

class _MemoryAssetBundle extends CachingAssetBundle {
  _MemoryAssetBundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final content = assets[key];
    if (content == null) {
      throw StateError('Missing test asset: $key');
    }
    final bytes = Uint8List.fromList(utf8.encode(content));
    return ByteData.sublistView(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'validates the checked-in starter package before release publishing',
    () async {
      final package = await const GamePackageRepository().loadBundledStarter();

      expect(package.entryScreen.id, 'game.play');
      expect(package.manifest.files, isNotEmpty);
    },
  );

  group('GamePackageManifest', () {
    test('accepts a compatible manifest with exact file totals', () {
      final manifest = GamePackageManifest.fromJson(
        jsonDecode(_manifest) as Map<String, dynamic>,
      );

      expect(manifest.packageVersion, 1);
      expect(manifest.entryScreen, 'game.play');
      expect(manifest.files, hasLength(4));
      expect(manifest.totalBytes, 1346);
    });

    test('rejects path traversal before package loading', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      final files = json['files'] as List<dynamic>;
      (files.first as Map<String, dynamic>)['path'] = '../outside.jui';

      expect(() => GamePackageManifest.fromJson(json), throwsFormatException);
    });

    test('rejects a runtime API mismatch', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;

      expect(
        () => GamePackageManifest.fromJson(json, runtimeApi: 2),
        throwsFormatException,
      );
    });

    test('accepts a matching immutable GitHub release tag', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      json['releaseTag'] = 'game-v1-r1';

      final manifest = GamePackageManifest.fromJson(json);

      expect(manifest.releaseTag, 'game-v1-r1');
    });

    test(
      'rejects a GitHub release tag that does not match package version',
      () {
        final json = jsonDecode(_manifest) as Map<String, dynamic>;
        json['releaseTag'] = 'game-v2-r1';

        expect(() => GamePackageManifest.fromJson(json), throwsFormatException);
      },
    );

    test('rejects duplicate package paths', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      final files = json['files'] as List<dynamic>;
      files.add(Map<String, dynamic>.from(files.first as Map));

      expect(() => GamePackageManifest.fromJson(json), throwsFormatException);
    });

    test('preserves safe flattened GitHub Release asset names', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      final files = json['files'] as List<dynamic>;
      (files.first as Map<String, dynamic>)['assetName'] =
          'gtn2-1-1-screens--game_play.jui';

      final manifest = GamePackageManifest.fromJson(json);

      expect(manifest.files.first.assetName, 'gtn2-1-1-screens--game_play.jui');
    });

    test('rejects nested or unsafe GitHub Release asset names', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      final files = json['files'] as List<dynamic>;
      (files.first as Map<String, dynamic>)['assetName'] = '../outside.jui';

      expect(() => GamePackageManifest.fromJson(json), throwsFormatException);
    });

    test('rejects duplicate GitHub Release asset names', () {
      final json = jsonDecode(_manifest) as Map<String, dynamic>;
      final files = json['files'] as List<dynamic>;
      (files[0] as Map<String, dynamic>)['assetName'] = 'same-asset.jui';
      (files[1] as Map<String, dynamic>)['assetName'] = 'same-asset.jui';

      expect(() => GamePackageManifest.fromJson(json), throwsFormatException);
    });
  });

  test(
    'loads and verifies the bundled starter package and JUI entry screen',
    () async {
      final bundle = _MemoryAssetBundle({
        'assets/game_package/manifest.json': _manifest,
        'assets/game_package/screens/game_play.jui': _screen,
        'assets/game_package/content/economy.json': _economy,
        'assets/game_package/content/upgrades.json': _upgrades,
        'assets/game_package/localization/en_us.json': _locale,
      });

      final package = await const GamePackageRepository().loadBundledStarter(
        bundle: bundle,
      );

      expect(package.isBundledStarter, isTrue);
      expect(package.manifest.packageVersion, 1);
      expect(package.entryScreen.id, 'game.play');
      expect(package.files, hasLength(4));
    },
  );

  test('rejects a bundled file whose bytes do not match its digest', () async {
    final bundle = _MemoryAssetBundle({
      'assets/game_package/manifest.json': _manifest,
      'assets/game_package/screens/game_play.jui': 'tampered',
      'assets/game_package/content/economy.json': _economy,
      'assets/game_package/content/upgrades.json': _upgrades,
      'assets/game_package/localization/en_us.json': _locale,
    });

    await expectLater(
      const GamePackageRepository().loadBundledStarter(bundle: bundle),
      throwsFormatException,
    );
  });
}
