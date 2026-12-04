import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_repository.dart';
import 'package:gtn_2/core/packages/game_package_runtime.dart';
import 'package:gtn_2/core/packages/jui_screen_renderer.dart';
import 'package:material_ui/material_ui.dart';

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
const _lua = '''-- GTN2 game package script contract v1
return {
  packageId = "com.jarrlyyy.guessthenumber.game",
  hostApiVersion = 1,
  entryScreen = "game.play",
  actions = { "game.submitGuess" }
}
''';

const _manifest = '''
{
  "schemaVersion": 1,
  "packageId": "com.jarrlyyy.guessthenumber.game",
  "packageVersion": 1,
  "revision": 1,
  "minRuntimeApi": 1,
  "maxRuntimeApi": 1,
  "entryScreen": "game.play",
  "totalBytes": 1533,
  "files": [
    {"path":"screens/game_play.jui","kind":"ui","bytes":435,"sha256":"024f2a9ff29ba0fd0c8e4961f389f4870f13a043000a183d1821b8bb041ca9d0"},
    {"path":"content/economy.json","kind":"catalog","bytes":181,"sha256":"aa53fc086da4f9d52d9154547e9aaec470b4f91ccabd5c1dba4de56b46536557"},
    {"path":"content/upgrades.json","kind":"catalog","bytes":577,"sha256":"54e4d46e96fe4839596cc3ca99f6012f0d50042ee73334cb8908e9b07c8f504a"},
    {"path":"localization/en_us.json","kind":"localization","bytes":153,"sha256":"418ed787ded263a457989f2eac8bd9868d5b2b25fb4d721f0ce7c505c24c7e6c"},
    {"path":"scripts/game_package.lua","kind":"lua","bytes":187,"sha256":"6c60ffb9cbe7635fd949a8632d86f6e7441e8c25619628e8d024a2f9f9b91dce"}
  ]
}
''';

class _MemoryAssetBundle extends CachingAssetBundle {
  _MemoryAssetBundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final content = assets[key];
    if (content == null) throw StateError('Missing test asset: $key');
    final bytes = Uint8List.fromList(utf8.encode(content));
    return ByteData.sublistView(bytes);
  }
}

Future<LoadedGamePackage> _loadFixturePackage() {
  final bundle = _MemoryAssetBundle({
    'assets/game_package/manifest.json': _manifest,
    'assets/game_package/screens/game_play.jui': _screen,
    'assets/game_package/content/economy.json': _economy,
    'assets/game_package/content/upgrades.json': _upgrades,
    'assets/game_package/localization/en_us.json': _locale,
    'assets/game_package/scripts/game_package.lua': _lua,
  });
  return const GamePackageRepository().loadBundledStarter(bundle: bundle);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled package Lua entry script returns the bounded host contract',
    () async {
      final package = await _loadFixturePackage();
      final contract = await const GamePackageRuntime().validateEntryScript(
        package,
      );

      expect(contract['packageId'], 'com.jarrlyyy.guessthenumber.game');
      expect(contract['hostApiVersion'], GamePackageRuntime.hostApiVersion);
      expect(contract['entryScreen'], package.manifest.entryScreen);
      expect(contract['actions'], ['game.submitGuess']);
    },
  );

  testWidgets('renders the bundled JUI entry screen with host bindings', (
    tester,
  ) async {
    // Lua validation uses an isolate; run it outside the widget test's fake-async zone.
    final package = await tester.runAsync(_loadFixturePackage);
    expect(package, isNotNull);
    final loadedPackage = package!;
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final bindings = <String, Object?>{
      'guess.value': '',
      'guess.feedback': 'Make your move.',
      'wallet.money': 'Money: 0',
    };
    String? action;

    await tester.pumpWidget(
      MaterialApp(
        home: JuiScreenRenderer(
          package: loadedPackage,
          bindings: bindings,
          inputControllers: {'guess.value': controller},
          onBindingChanged: (binding, value) => bindings[binding] = value,
          onAction: (value) => action = value,
        ),
      ),
    );

    expect(find.text('Guess the Number'), findsOneWidget);
    expect(find.text('Find the hidden number'), findsOneWidget);
    expect(find.text('Make your move.'), findsOneWidget);
    expect(find.text('Money: 0'), findsOneWidget);
    controller.text = '42';
    final input = tester.widget<TextField>(find.byType(TextField));
    input.onChanged?.call('42');
    expect(controller.text, '42');
    expect(bindings['guess.value'], 42);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    button.onPressed?.call();
    expect(action, 'game.submitGuess');
  });
}
