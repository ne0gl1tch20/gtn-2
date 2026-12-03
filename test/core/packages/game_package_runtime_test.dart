import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/core/packages/game_package_repository.dart';
import 'package:gtn_2/core/packages/game_package_runtime.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled package Lua entry script returns the bounded host contract', () async {
    final package = await const GamePackageRepository().loadBundledStarter();
    final contract = await const GamePackageRuntime().validateEntryScript(
      package,
    );

    expect(
      contract['packageId'],
      'com.jarrlyyy.guessthenumber.game',
    );
    expect(contract['hostApiVersion'], GamePackageRuntime.hostApiVersion);
    expect(contract['entryScreen'], package.manifest.entryScreen);
    expect(contract['actions'], ['game.submitGuess']);
  });
}
