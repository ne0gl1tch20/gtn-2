import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_repository.dart';
import 'package:gtn_2/core/packages/game_package_runtime.dart';
import 'package:gtn_2/core/packages/jui_screen_renderer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled package Lua entry script returns the bounded host contract',
    () async {
      final package = await const GamePackageRepository().loadBundledStarter();
      final contract = await const GamePackageRuntime().validateEntryScript(
        package,
      );

      expect(contract['packageId'], 'com.jarrlyyy.guessthenumber.game');
      expect(contract['hostApiVersion'], GamePackageRuntime.hostApiVersion);
      expect(contract['entryScreen'], package.manifest.entryScreen);
      expect(contract['actions'], ['game.submitGuess']);
    },
  );
  testWidgets('renders the downloaded JUI entry screen with host bindings', (
    tester,
  ) async {
    final package = await const GamePackageRepository().loadBundledStarter();
    final controller = TextEditingController();
    final bindings = <String, Object?>{
      'guess.value': '',
      'guess.feedback': 'Make your move.',
      'wallet.money': 'Money: 0',
    };
    String? action;

    await tester.pumpWidget(
      MaterialApp(
        home: JuiScreenRenderer(
          package: package,
          bindings: bindings,
          inputControllers: {'guess.value': controller},
          onBindingChanged: (binding, value) {
            bindings[binding] = value;
          },
          onAction: (value) => action = value,
        ),
      ),
    );

    expect(find.text('Guess the Number'), findsOneWidget);
    expect(find.text('Find the hidden number'), findsOneWidget);
    expect(find.text('Make your move.'), findsOneWidget);
    expect(find.text('Money: 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '42');
    expect(controller.text, '42');
    await tester.tap(find.text('Make a guess'));
    await tester.pump();
    expect(action, 'game.submitGuess');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
