import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/game/game_engine.dart';
import 'package:gtn_2/core/progression/progression_state.dart';
import 'package:gtn_2/home/first_launch_welcome_page.dart';
import 'package:gtn_2/home/incremental_game_page.dart';

void main() {
  testWidgets(
    'first launch welcome introduces the new GTN2 identity',
    (tester) async {
      await tester.view.setPhysicalSize(const Size(390, 844));
      await tester.view.setDevicePixelRatio(1);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: FirstLaunchWelcomePage(onContinue: () {}),
        ),
      );

      expect(find.text('WELCOME TO'), findsOneWidget);
      expect(find.text('GTN2'), findsOneWidget);
      expect(find.text('GET STARTED'), findsOneWidget);
    },
  );


  testWidgets('resource confirmation explains the bundled offline package', (tester) async {
    await tester.view.setPhysicalSize(const Size(390, 844));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var continued = false;

    await tester.pumpWidget(
      MaterialApp(
        home: ResourceDownloadConfirmationPage(
          onContinue: () async => continued = true,
        ),
      ),
    );

    expect(find.text('DOWNLOAD GAME RESOURCES'), findsOneWidget);
    expect(find.text('Bundled starter package · available offline'), findsOneWidget);
    await tester.tap(find.text('VERIFY AND CONTINUE'));
    await tester.pump();
    expect(continued, isTrue);
  });

  testWidgets(
    'incremental play surface exposes the core number loop',
    (tester) async {
      await tester.view.setPhysicalSize(const Size(390, 844));
      await tester.view.setDevicePixelRatio(1);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController();

      await tester.pumpWidget(
        MaterialApp(
          home: IncrementalGamePage(
            game: GameState(secret: 42, attempts: 0, isComplete: false),
            progression: ProgressionState.initial,
            controller: controller,
            onGuess: () {},
            onNewGame: () {},
            onUpgradeShop: () {},
            onPrestige: () {},
            onSettings: () {},
            loading: false,
            message: 'Make your move.',
            playerName: 'Player',
            packageVersion: 1,
          ),
        ),
      );

      expect(find.text('FIND THE NUMBER'), findsOneWidget);
      expect(find.text('1 — 100'), findsOneWidget);
      expect(find.text('MAKE A GUESS'), findsOneWidget);
      expect(find.text('YOUR MONEY'), findsOneWidget);
      expect(find.text('Upgrades'), findsOneWidget);
      expect(find.text('Prestige'), findsOneWidget);
    },
  );
}
