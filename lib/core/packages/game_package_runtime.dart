import '../scripting/lua_sandbox.dart';
import 'game_package_repository.dart';

/// Executes package scripts in the existing isolate-backed Lua sandbox.
/// Scripts return data only; the Flutter host validates every result.
class GamePackageRuntime {
  const GamePackageRuntime({LuaSandbox sandbox = const LuaSandbox()})
    : _sandbox = sandbox;

  final LuaSandbox _sandbox;

  static const int hostApiVersion = 1;
  static const Set<String> _allowedActions = {'game.submitGuess'};

  Future<Map<String, Object?>> validateEntryScript(
    LoadedGamePackage package,
  ) async {
    GamePackageFile? entryScript;
    for (final file in package.manifest.files) {
      if (file.kind == GamePackageFileKind.lua &&
          file.path == 'scripts/game_package.lua') {
        entryScript = file;
        break;
      }
    }
    if (entryScript == null) {
      throw const FormatException('Game package entry script is missing.');
    }
    final source = package.files[entryScript.path];
    if (source == null) {
      throw const FormatException('Game package entry script was not loaded.');
    }

    final execution = await _sandbox.execute(
      scriptId: entryScript.path,
      source: source,
      capabilities: const {},
    );
    final value = execution.value;
    if (value is! Map) {
      throw const FormatException(
        'Game package entry script must return a table.',
      );
    }
    final contract = Map<String, Object?>.from(value);
    final actions = contract['actions'];
    if (contract['packageId'] != package.manifest.packageId ||
        contract['hostApiVersion'] != hostApiVersion ||
        contract['entryScreen'] != package.manifest.entryScreen ||
        actions is! List ||
        actions.any(
          (action) => action is! String || !_allowedActions.contains(action),
        )) {
      throw const FormatException('Game package script contract is invalid.');
    }
    return Map.unmodifiable(contract);
  }
}
