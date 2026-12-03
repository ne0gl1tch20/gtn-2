import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:jarrlyyui_language/jarrlyyui_language.dart';

import '../scripting/lua_sandbox.dart';

const String gtn2GamePackageId = 'com.jarrlyyy.guessthenumber.game';
const int gtn2RuntimeApi = 1;
const int _maxPackageBytes = 20 * 1024 * 1024;
const int _maxFileBytes = 5 * 1024 * 1024;
const String _assetRoot = 'assets/game_package/';

enum GamePackageFileKind { ui, catalog, localization, lua, image, audio, font }

class GamePackageFile {
  const GamePackageFile({
    required this.path,
    required this.kind,
    required this.bytes,
    required this.sha256,
    this.assetName,
  });

  final String path;
  final GamePackageFileKind kind;
  final int bytes;
  final String sha256;
  final String? assetName;

  factory GamePackageFile.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Package file entry must be an object.');
    }
    final path = value['path'];
    final kindName = value['kind'];
    final bytes = value['bytes'];
    final digest = value['sha256'];
    final assetName = value['assetName'];
    GamePackageFileKind? kind;
    for (final candidate in GamePackageFileKind.values) {
      if (candidate.name == kindName) {
        kind = candidate;
        break;
      }
    }

    if (path is! String ||
        !_isSafePackagePath(path) ||
        kind == null ||
        bytes is! int ||
        bytes < 0 ||
        bytes > _maxFileBytes ||
        digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        (assetName != null &&
            (assetName is! String ||
                assetName.length > 180 ||
                !RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(assetName)))) {
      throw const FormatException('Package file entry is invalid.');
    }
    return GamePackageFile(
      path: path,
      kind: kind,
      bytes: bytes,
      sha256: digest,
      assetName: assetName as String?,
    );
  }
}

class GamePackageManifest {
  const GamePackageManifest({
    required this.packageId,
    required this.packageVersion,
    required this.revision,
    required this.minRuntimeApi,
    required this.maxRuntimeApi,
    required this.entryScreen,
    required this.totalBytes,
    required this.files,
  });

  final String packageId;
  final int packageVersion;
  final int revision;
  final int minRuntimeApi;
  final int maxRuntimeApi;
  final String entryScreen;
  final int totalBytes;
  final List<GamePackageFile> files;

  factory GamePackageManifest.fromJson(
    Map<String, dynamic> json, {
    int runtimeApi = gtn2RuntimeApi,
  }) {
    if (json['schemaVersion'] != 1 ||
        json['packageId'] != gtn2GamePackageId ||
        json['packageVersion'] is! int ||
        json['revision'] is! int ||
        json['minRuntimeApi'] is! int ||
        json['maxRuntimeApi'] is! int ||
        json['entryScreen'] is! String ||
        json['totalBytes'] is! int ||
        json['files'] is! List) {
      throw const FormatException(
        'Unsupported or malformed game package manifest.',
      );
    }

    final files = (json['files'] as List)
        .map(GamePackageFile.fromJson)
        .toList(growable: false);
    final paths = files.map((file) => file.path).toSet();
    final assetNames = files
        .where((file) => file.assetName != null)
        .map((file) => file.assetName)
        .toSet();
    final computedBytes = files.fold<int>(0, (sum, file) => sum + file.bytes);
    final minApi = json['minRuntimeApi'] as int;
    final maxApi = json['maxRuntimeApi'] as int;
    final version = json['packageVersion'] as int;
    final revision = json['revision'] as int;
    final totalBytes = json['totalBytes'] as int;
    final entryScreen = json['entryScreen'] as String;

    if (version < 1 ||
        revision < 1 ||
        minApi < 1 ||
        maxApi < minApi ||
        runtimeApi < minApi ||
        runtimeApi > maxApi ||
        totalBytes < 0 ||
        totalBytes > _maxPackageBytes ||
        computedBytes != totalBytes ||
        paths.length != files.length ||
        assetNames.length !=
            files.where((file) => file.assetName != null).length ||
        !RegExp(r'^[a-zA-Z0-9_.-]+(?:\.[a-zA-Z0-9_.-]+)*$')
            .hasMatch(entryScreen) ||
        !files.any((file) => file.kind == GamePackageFileKind.ui)) {
      throw const FormatException('Game package manifest failed validation.');
    }

    return GamePackageManifest(
      packageId: gtn2GamePackageId,
      packageVersion: version,
      revision: revision,
      minRuntimeApi: minApi,
      maxRuntimeApi: maxApi,
      entryScreen: entryScreen,
      totalBytes: totalBytes,
      files: files,
    );
  }
}

class LoadedGamePackage {
  const LoadedGamePackage({
    required this.manifest,
    required this.files,
    required this.binaryFiles,
    required this.entryScreen,
    this.isBundledStarter = true,
    this.packageDirectory,
  });

  final GamePackageManifest manifest;
  final Map<String, String> files;
  final Map<String, Uint8List> binaryFiles;
  final JuiDocument entryScreen;
  final bool isBundledStarter;
  final Directory? packageDirectory;
}

class GamePackageRepository {
  const GamePackageRepository();

  Future<LoadedGamePackage> loadBundledStarter({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final manifestText = await assets.loadString('${_assetRoot}manifest.json');
    final decoded = jsonDecode(manifestText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Bundled package manifest must be an object.',
      );
    }
    final manifest = GamePackageManifest.fromJson(decoded);
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final assetPath = '$_assetRoot${file.path}';
      if (file.kind == GamePackageFileKind.image ||
          file.kind == GamePackageFileKind.audio ||
          file.kind == GamePackageFileKind.font) {
        final data = await assets.load(assetPath);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (bytes.length != file.bytes ||
            sha256.convert(bytes).toString() != file.sha256) {
          throw FormatException(
            'Bundled package file failed integrity check: ${file.path}',
          );
        }
        binaryFiles[file.path] = Uint8List.fromList(bytes);
        continue;
      }
      final content = await assets.loadString(assetPath);
      final bytes = utf8.encode(content);
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Bundled package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          break;
        case GamePackageFileKind.lua:
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          break;
      }
      loadedFiles[file.path] = content;
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
    );
  }

  Future<LoadedGamePackage> loadInstalledPackage({
    required Directory directory,
    required GamePackageManifest manifest,
  }) async {
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final target = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
      );
      final bytes = await target.readAsBytes();
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Installed package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final content = utf8.decode(bytes);
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final content = utf8.decode(bytes);
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.lua:
          final content = utf8.decode(bytes);
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          binaryFiles[file.path] = Uint8List.fromList(bytes);
          break;
      }
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
      isBundledStarter: false,
      packageDirectory: directory,
    );
  }
}

bool _isSafePackagePath(String path) {
  if (path.isEmpty ||
      path.startsWith('/') ||
      path.contains('\\') ||
      path.contains(':') ||
      path
          .split('/')
          .any(
            (segment) => segment.isEmpty || segment == '.' || segment == '..',
          )) {
    return false;
  }
  return RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(path);
}
).hasMatch(digest) ||
        (assetName != null &&
            (assetName is! String ||
                assetName.length > 180 ||
                !RegExp(r'^[a-zA-Z0-9_.-]+ {
      throw const FormatException('Package file entry is invalid.');
    }
    return GamePackageFile(
      path: path,
      kind: kind,
      bytes: bytes,
      sha256: digest,
    );
  }
}

class GamePackageManifest {
  const GamePackageManifest({
    required this.packageId,
    required this.packageVersion,
    required this.revision,
    required this.minRuntimeApi,
    required this.maxRuntimeApi,
    required this.entryScreen,
    required this.totalBytes,
    required this.files,
  });

  final String packageId;
  final int packageVersion;
  final int revision;
  final int minRuntimeApi;
  final int maxRuntimeApi;
  final String entryScreen;
  final int totalBytes;
  final List<GamePackageFile> files;

  factory GamePackageManifest.fromJson(
    Map<String, dynamic> json, {
    int runtimeApi = gtn2RuntimeApi,
  }) {
    if (json['schemaVersion'] != 1 ||
        json['packageId'] != gtn2GamePackageId ||
        json['packageVersion'] is! int ||
        json['revision'] is! int ||
        json['minRuntimeApi'] is! int ||
        json['maxRuntimeApi'] is! int ||
        json['entryScreen'] is! String ||
        json['totalBytes'] is! int ||
        json['files'] is! List) {
      throw const FormatException(
        'Unsupported or malformed game package manifest.',
      );
    }

    final files = (json['files'] as List)
        .map(GamePackageFile.fromJson)
        .toList(growable: false);
    final paths = files.map((file) => file.path).toSet();
    final computedBytes = files.fold<int>(0, (sum, file) => sum + file.bytes);
    final minApi = json['minRuntimeApi'] as int;
    final maxApi = json['maxRuntimeApi'] as int;
    final version = json['packageVersion'] as int;
    final revision = json['revision'] as int;
    final totalBytes = json['totalBytes'] as int;
    final entryScreen = json['entryScreen'] as String;

    if (version < 1 ||
        revision < 1 ||
        minApi < 1 ||
        maxApi < minApi ||
        runtimeApi < minApi ||
        runtimeApi > maxApi ||
        totalBytes < 0 ||
        totalBytes > _maxPackageBytes ||
        computedBytes != totalBytes ||
        paths.length != files.length ||
        !RegExp(r'^[a-zA-Z0-9_.-]+(?:\.[a-zA-Z0-9_.-]+)*$')
            .hasMatch(entryScreen) ||
        !files.any((file) => file.kind == GamePackageFileKind.ui)) {
      throw const FormatException('Game package manifest failed validation.');
    }

    return GamePackageManifest(
      packageId: gtn2GamePackageId,
      packageVersion: version,
      revision: revision,
      minRuntimeApi: minApi,
      maxRuntimeApi: maxApi,
      entryScreen: entryScreen,
      totalBytes: totalBytes,
      files: files,
    );
  }
}

class LoadedGamePackage {
  const LoadedGamePackage({
    required this.manifest,
    required this.files,
    required this.binaryFiles,
    required this.entryScreen,
    this.isBundledStarter = true,
    this.packageDirectory,
  });

  final GamePackageManifest manifest;
  final Map<String, String> files;
  final Map<String, Uint8List> binaryFiles;
  final JuiDocument entryScreen;
  final bool isBundledStarter;
  final Directory? packageDirectory;
}

class GamePackageRepository {
  const GamePackageRepository();

  Future<LoadedGamePackage> loadBundledStarter({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final manifestText = await assets.loadString('${_assetRoot}manifest.json');
    final decoded = jsonDecode(manifestText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Bundled package manifest must be an object.',
      );
    }
    final manifest = GamePackageManifest.fromJson(decoded);
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final assetPath = '$_assetRoot${file.path}';
      if (file.kind == GamePackageFileKind.image ||
          file.kind == GamePackageFileKind.audio ||
          file.kind == GamePackageFileKind.font) {
        final data = await assets.load(assetPath);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (bytes.length != file.bytes ||
            sha256.convert(bytes).toString() != file.sha256) {
          throw FormatException(
            'Bundled package file failed integrity check: ${file.path}',
          );
        }
        binaryFiles[file.path] = Uint8List.fromList(bytes);
        continue;
      }
      final content = await assets.loadString(assetPath);
      final bytes = utf8.encode(content);
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Bundled package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          break;
        case GamePackageFileKind.lua:
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          break;
      }
      loadedFiles[file.path] = content;
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
    );
  }

  Future<LoadedGamePackage> loadInstalledPackage({
    required Directory directory,
    required GamePackageManifest manifest,
  }) async {
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final target = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
      );
      final bytes = await target.readAsBytes();
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Installed package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final content = utf8.decode(bytes);
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final content = utf8.decode(bytes);
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.lua:
          final content = utf8.decode(bytes);
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          binaryFiles[file.path] = Uint8List.fromList(bytes);
          break;
      }
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
      isBundledStarter: false,
      packageDirectory: directory,
    );
  }
}

bool _isSafePackagePath(String path) {
  if (path.isEmpty ||
      path.startsWith('/') ||
      path.contains('\\') ||
      path.contains(':') ||
      path
          .split('/')
          .any(
            (segment) => segment.isEmpty || segment == '.' || segment == '..',
          )) {
    return false;
  }
  return RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(path);
}
).hasMatch(assetName)))) {
      throw const FormatException('Package file entry is invalid.');
    }
    return GamePackageFile(
      path: path,
      kind: kind,
      bytes: bytes,
      sha256: digest,
    );
  }
}

class GamePackageManifest {
  const GamePackageManifest({
    required this.packageId,
    required this.packageVersion,
    required this.revision,
    required this.minRuntimeApi,
    required this.maxRuntimeApi,
    required this.entryScreen,
    required this.totalBytes,
    required this.files,
  });

  final String packageId;
  final int packageVersion;
  final int revision;
  final int minRuntimeApi;
  final int maxRuntimeApi;
  final String entryScreen;
  final int totalBytes;
  final List<GamePackageFile> files;

  factory GamePackageManifest.fromJson(
    Map<String, dynamic> json, {
    int runtimeApi = gtn2RuntimeApi,
  }) {
    if (json['schemaVersion'] != 1 ||
        json['packageId'] != gtn2GamePackageId ||
        json['packageVersion'] is! int ||
        json['revision'] is! int ||
        json['minRuntimeApi'] is! int ||
        json['maxRuntimeApi'] is! int ||
        json['entryScreen'] is! String ||
        json['totalBytes'] is! int ||
        json['files'] is! List) {
      throw const FormatException(
        'Unsupported or malformed game package manifest.',
      );
    }

    final files = (json['files'] as List)
        .map(GamePackageFile.fromJson)
        .toList(growable: false);
    final paths = files.map((file) => file.path).toSet();
    final computedBytes = files.fold<int>(0, (sum, file) => sum + file.bytes);
    final minApi = json['minRuntimeApi'] as int;
    final maxApi = json['maxRuntimeApi'] as int;
    final version = json['packageVersion'] as int;
    final revision = json['revision'] as int;
    final totalBytes = json['totalBytes'] as int;
    final entryScreen = json['entryScreen'] as String;

    if (version < 1 ||
        revision < 1 ||
        minApi < 1 ||
        maxApi < minApi ||
        runtimeApi < minApi ||
        runtimeApi > maxApi ||
        totalBytes < 0 ||
        totalBytes > _maxPackageBytes ||
        computedBytes != totalBytes ||
        paths.length != files.length ||
        !RegExp(r'^[a-zA-Z0-9_.-]+(?:\.[a-zA-Z0-9_.-]+)*$')
            .hasMatch(entryScreen) ||
        !files.any((file) => file.kind == GamePackageFileKind.ui)) {
      throw const FormatException('Game package manifest failed validation.');
    }

    return GamePackageManifest(
      packageId: gtn2GamePackageId,
      packageVersion: version,
      revision: revision,
      minRuntimeApi: minApi,
      maxRuntimeApi: maxApi,
      entryScreen: entryScreen,
      totalBytes: totalBytes,
      files: files,
    );
  }
}

class LoadedGamePackage {
  const LoadedGamePackage({
    required this.manifest,
    required this.files,
    required this.binaryFiles,
    required this.entryScreen,
    this.isBundledStarter = true,
    this.packageDirectory,
  });

  final GamePackageManifest manifest;
  final Map<String, String> files;
  final Map<String, Uint8List> binaryFiles;
  final JuiDocument entryScreen;
  final bool isBundledStarter;
  final Directory? packageDirectory;
}

class GamePackageRepository {
  const GamePackageRepository();

  Future<LoadedGamePackage> loadBundledStarter({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final manifestText = await assets.loadString('${_assetRoot}manifest.json');
    final decoded = jsonDecode(manifestText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Bundled package manifest must be an object.',
      );
    }
    final manifest = GamePackageManifest.fromJson(decoded);
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final assetPath = '$_assetRoot${file.path}';
      if (file.kind == GamePackageFileKind.image ||
          file.kind == GamePackageFileKind.audio ||
          file.kind == GamePackageFileKind.font) {
        final data = await assets.load(assetPath);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (bytes.length != file.bytes ||
            sha256.convert(bytes).toString() != file.sha256) {
          throw FormatException(
            'Bundled package file failed integrity check: ${file.path}',
          );
        }
        binaryFiles[file.path] = Uint8List.fromList(bytes);
        continue;
      }
      final content = await assets.loadString(assetPath);
      final bytes = utf8.encode(content);
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Bundled package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          break;
        case GamePackageFileKind.lua:
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          break;
      }
      loadedFiles[file.path] = content;
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
    );
  }

  Future<LoadedGamePackage> loadInstalledPackage({
    required Directory directory,
    required GamePackageManifest manifest,
  }) async {
    final loadedFiles = <String, String>{};
    final binaryFiles = <String, Uint8List>{};
    JuiDocument? entryScreen;

    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final target = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
      );
      final bytes = await target.readAsBytes();
      if (bytes.length != file.bytes ||
          sha256.convert(bytes).toString() != file.sha256) {
        throw FormatException(
          'Installed package file failed integrity check: ${file.path}',
        );
      }

      switch (file.kind) {
        case GamePackageFileKind.ui:
          final content = utf8.decode(bytes);
          final parsed = JuiParser().parse(content);
          if (!parsed.isSuccess || parsed.document == null) {
            throw FormatException('Invalid declarative screen: ${file.path}');
          }
          if (parsed.document!.id == manifest.entryScreen) {
            entryScreen = parsed.document;
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.catalog:
        case GamePackageFileKind.localization:
          final content = utf8.decode(bytes);
          final data = jsonDecode(content);
          if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
            throw FormatException(
              'Invalid package JSON document: ${file.path}',
            );
          }
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.lua:
          final content = utf8.decode(bytes);
          await const LuaSandbox().validate(
            scriptId: file.path,
            source: content,
          );
          loadedFiles[file.path] = content;
          break;
        case GamePackageFileKind.image:
        case GamePackageFileKind.audio:
        case GamePackageFileKind.font:
          binaryFiles[file.path] = Uint8List.fromList(bytes);
          break;
      }
    }

    if (entryScreen == null) {
      throw const FormatException('Package entry screen is missing.');
    }
    return LoadedGamePackage(
      manifest: manifest,
      files: Map.unmodifiable(loadedFiles),
      binaryFiles: Map.unmodifiable(binaryFiles),
      entryScreen: entryScreen,
      isBundledStarter: false,
      packageDirectory: directory,
    );
  }
}

bool _isSafePackagePath(String path) {
  if (path.isEmpty ||
      path.startsWith('/') ||
      path.contains('\\') ||
      path.contains(':') ||
      path
          .split('/')
          .any(
            (segment) => segment.isEmpty || segment == '.' || segment == '..',
          )) {
    return false;
  }
  return RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(path);
}
