import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_repository.dart';
import 'package:gtn_2/core/packages/game_package_runtime.dart';
import 'package:gtn_2/core/packages/jui_screen_renderer.dart';
import 'package:material_ui/material_ui.dart';

const _screen = '''screen "game.play" version 1 {
  scroll id "play.scroll" gap 16 {
    column id "play.root" gap 14 {
      row id "play.header" gap 10 {
        icon asset "guess" style "guess"
        text id "play.title" key "game.title" style "headline"
      }
      panel id "play.wallet" gap 8 {
        row gap 8 {
          icon asset "money" style "money"
          text key "wallet.label" style "label"
        }
        text id "play.money" bind "wallet.money" style "value"
        text id "play.reward" bind "guess.reward" style "body"
      }
      panel id "play.round" gap 12 {
        text id "play.range" bind "guess.range" style "title"
        text id "play.prompt" key "game.prompt" style "body"
        input id "play.guess" bind "guess.value" type integer label "Your guess"
        button id "play.submit" key "game.guess" action "game.submitGuess"
        text id "play.feedback" bind "guess.feedback" style "body"
      }
      row id "play.streak" gap 12 {
        panel id "play.streak.panel" gap 4 {
          text key "stats.streak" style "label"
          text bind "guess.streak" style "value"
        }
        panel id "play.correct.panel" gap 4 {
          text key "stats.correct" style "label"
          text bind "guess.correct" style "value"
        }
        panel id "play.total.panel" gap 4 {
          text key "stats.total" style "label"
          text bind "guess.total" style "value"
        }
      }
    }
  }
}
''';
const _economy =
    '{"schemaVersion":1,"currency":{"id":"money","displayName":"Money"},"guessing":{"minimum":1,"maximum":100,"baseReward":10,"streakBonusPerLevel":0.05},"automation":{"enabled":false}}\n';
const _upgrades =
    '{"schemaVersion":1,"upgrades":[{"id":"reward_multiplier","name":"Reward Multiplier","description":"Earn more Money for each correct guess.","maxLevel":100,"baseCost":25,"costMultiplier":1.35,"effectPerLevel":0.1},{"id":"range_mastery","name":"Range Mastery","description":"Unlock larger number ranges and bigger rewards.","maxLevel":10,"baseCost":250,"costMultiplier":2.0,"effectPerLevel":10},{"id":"auto_guesser","name":"Auto Guesser","description":"Unlock a helper that makes progress between visits.","maxLevel":20,"baseCost":1000,"costMultiplier":1.8,"effectPerLevel":1}]}\n';
const _locale = '{"schemaVersion":1,"strings":{"game.title":"Guess the Number","game.prompt":"Find the hidden number. Every correct guess earns Money.","game.guess":"MAKE A GUESS","wallet.label":"YOUR MONEY","stats.streak":"STREAK","stats.correct":"CORRECT","stats.total":"GUESSES"}}\n';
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
  "revision": 2,
  "minRuntimeApi": 1,
  "maxRuntimeApi": 1,
  "entryScreen": "game.play",
  "totalBytes": 2656,
  "files": [
    {"path":"screens/game_play.jui","kind":"ui","bytes":1444,"sha256":"2b1e014708c43aa825c954541df8057ad44f05cd24b81d07e9360f70e31d48a0"},
    {"path":"content/economy.json","kind":"catalog","bytes":181,"sha256":"aa53fc086da4f9d52d9154547e9aaec470b4f91ccabd5c1dba4de56b46536557"},
    {"path":"content/upgrades.json","kind":"catalog","bytes":577,"sha256":"54e4d46e96fe4839596cc3ca99f6012f0d50042ee73334cb8908e9b07c8f504a"},
    {"path":"localization/en_us.json","kind":"localization","bytes":267,"sha256":"e87ade343d9c8c3c04ca9ac606c9a9a7959efabdfcf70288db40e72b7f6a7c6a"},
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

  testWidgets(
    'renders the bundled JUI entry screen with host bindings',
    (tester) async {
      // Lua validation uses an isolate; run it outside the widget test's fake-async zone.
      final package = await tester.runAsync(_loadFixturePackage);
      expect(package, isNotNull);
      final loadedPackage = package!;
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final bindings = <String, Object?>{
        'guess.value': '',
        'guess.feedback': 'Make your move.',
        'wallet.money': '0',
        'guess.range': '1–100',
        'guess.reward': '+100 Money on a correct guess',
        'guess.streak': 0,
        'guess.correct': 0,
        'guess.total': 0,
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
      expect(
        find.text('Find the hidden number. Every correct guess earns Money.'),
        findsOneWidget,
      );
      expect(find.text('YOUR MONEY'), findsOneWidget);
      expect(find.text('+100 Money on a correct guess'), findsOneWidget);
      expect(find.text('STREAK'), findsOneWidget);
      expect(find.text('Make your move.'), findsOneWidget);
      expect(find.text('0'), findsWidgets);
      controller.text = '42';
      final input = tester.widget<TextField>(find.byType(TextField));
      input.onChanged?.call('42');
      expect(controller.text, '42');
      expect(bindings['guess.value'], 42);

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      button.onPressed?.call();
      expect(action, 'game.submitGuess');
    },
  );
}
