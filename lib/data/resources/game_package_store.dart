import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Metadata for an immutable, already verified package directory.
class InstalledGamePackage {
  const InstalledGamePackage({
    required this.version,
    required this.directoryName,
    required this.manifestSha256,
    required this.installedAtMillis,
    required this.bootSuccessful,
  });

  final String version;
  final String directoryName;
  final String manifestSha256;
  final int installedAtMillis;
  final bool bootSuccessful;

  factory InstalledGamePackage.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Installed package metadata is invalid.');
    }
    final version = value['version'];
    final directoryName = value['directoryName'];
    final digest = value['manifestSha256'];
    final installedAtMillis = value['installedAtMillis'];
    final bootSuccessful = value['bootSuccessful'];
    if (version is! String ||
        version.isEmpty ||
        version.length > 64 ||
        directoryName is! String ||
        !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,79}$')
            .hasMatch(directoryName) ||
        digest is! String ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(digest) ||
        installedAtMillis is! int ||
        installedAtMillis < 0 ||
        bootSuccessful is! bool) {
      throw const FormatException('Installed package metadata is invalid.');
    }
    return InstalledGamePackage(
      version: version,
      directoryName: directoryName,
      manifestSha256: digest.toLowerCase(),
      installedAtMillis: installedAtMillis,
      bootSuccessful: bootSuccessful,
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'directoryName': directoryName,
    'manifestSha256': manifestSha256,
    'installedAtMillis': installedAtMillis,
    'bootSuccessful': bootSuccessful,
  };

  InstalledGamePackage copyWith({bool? bootSuccessful}) =>
      InstalledGamePackage(
        version: version,
        directoryName: directoryName,
        manifestSha256: manifestSha256,
        installedAtMillis: installedAtMillis,
        bootSuccessful: bootSuccessful ?? this.bootSuccessful,
      );
}

class GamePackageStoreState {
  const GamePackageStoreState({
    this.active,
    this.lastKnownGood,
  });

  final InstalledGamePackage? active;
  final InstalledGamePackage? lastKnownGood;
}

/// Durable active/last-known-good package pointer storage.
///
/// Package directories are immutable. This class only changes metadata pointers;
/// the downloader/installer must finish verification and staging before calling
/// activate().
class GamePackageStore {
  GamePackageStore({required Directory root}) : _root = root;

  final Directory _root;

  File get _activeFile =>
      File([_root.path, 'active.json'].join(Platform.pathSeparator));

  File get _lastKnownGoodFile =>
      File([_root.path, 'last-known-good.json'].join(Platform.pathSeparator));

  Future<GamePackageStoreState> load() async {
    final active = await _readMetadata(_activeFile);
    final lastKnownGood = await _readMetadata(_lastKnownGoodFile);
    return GamePackageStoreState(
      active: active,
      lastKnownGood: lastKnownGood,
    );
  }

  Future<Directory?> resolveActiveDirectory() async {
    final state = await load();
    final active = state.active;
    if (active == null) return null;
    final directory = _packageDirectory(active);
    if (!await _isValidInstalledPackage(active)) return null;
    return directory;
  }

  /// Makes a fully staged package active, retaining the previous known-good.
  ///
  /// The new package is not considered known-good until its first successful
  /// runtime boot has been reported through markActiveBootSuccessful().
  Future<void> activate(InstalledGamePackage package) async {
    await _root.create(recursive: true);
    final directory = _packageDirectory(package);
    if (!await _isValidInstalledPackage(package)) {
      throw const FileSystemException(
        'Cannot activate a package without its verified manifest.',
      );
    }

    final previous = await _readMetadata(_activeFile);
    final knownGood = await _readMetadata(_lastKnownGoodFile);
    if (previous != null && previous.bootSuccessful) {
      await _writeMetadata(_lastKnownGoodFile, previous);
    } else if (knownGood != null) {
      await _writeMetadata(_lastKnownGoodFile, knownGood);
    }
    await _writeMetadata(_activeFile, package.copyWith(bootSuccessful: false));
  }

  Future<void> markActiveBootSuccessful() async {
    final active = await _readMetadata(_activeFile);
    if (active == null) {
      throw StateError('There is no active game package to confirm.');
    }
    final confirmed = active.copyWith(bootSuccessful: true);
    await _writeMetadata(_activeFile, confirmed);
    await _writeMetadata(_lastKnownGoodFile, confirmed);
  }

  /// Restores the last known-good pointer without deleting either package.
  Future<bool> rollbackToLastKnownGood() async {
    final knownGood = await _readMetadata(_lastKnownGoodFile);
    if (knownGood == null) return false;
    if (!await _isValidInstalledPackage(knownGood)) return false;
    await _writeMetadata(_activeFile, knownGood);
    return true;
  }

  Directory _packageDirectory(InstalledGamePackage package) => Directory(
    [
      _root.path,
      'versions',
      package.directoryName,
    ].join(Platform.pathSeparator),
  );

  Future<bool> _isValidInstalledPackage(InstalledGamePackage package) async {
    final directory = _packageDirectory(package);
    final manifest = File(
      [directory.path, 'manifest.json'].join(Platform.pathSeparator),
    );
    if (!await directory.exists() || !await manifest.exists()) return false;
    final digest = await sha256.bind(manifest.openRead()).first;
    return digest.toString() == package.manifestSha256;
  }

  Future<InstalledGamePackage?> _readMetadata(File file) async {
    for (final candidate in [
      file,
      File(file.path + '.tmp'),
      File(file.path + '.bak'),
    ]) {
      if (!await candidate.exists()) continue;
      try {
        final decoded = jsonDecode(await candidate.readAsString());
        if (decoded is Map<String, dynamic> && decoded['schemaVersion'] == 1) {
          final package = InstalledGamePackage.fromJson(decoded['package']);
          if (candidate.path != file.path) {
            final recovery = File(file.path + '.recover');
            await recovery.writeAsString(
              await candidate.readAsString(),
              flush: true,
            );
            if (await file.exists()) await file.delete();
            await recovery.rename(file.path);
          }
          return package;
        }
      } on FormatException {
        // Try the next recovery candidate.
      } on FileSystemException {
        // Try the next recovery candidate.
      }
    }
    return null;
  }

  Future<void> _writeMetadata(
    File file,
    InstalledGamePackage package,
  ) async {
    await file.parent.create(recursive: true);
    final temporary = File(file.path + '.tmp');
    final backup = File(file.path + '.bak');
    await temporary.writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'package': package.toJson(),
      }),
      flush: true,
    );

    var backedUp = false;
    try {
      if (await file.exists()) {
        if (await backup.exists()) await backup.delete();
        await file.rename(backup.path);
        backedUp = true;
      }
      await temporary.rename(file.path);
      if (backedUp && await backup.exists()) await backup.delete();
    } on FileSystemException {
      if (backedUp && !await file.exists() && await backup.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
