import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// A single immutable file entry inside a signed GTN2 game-resource package.
class GamePackageFile {
  const GamePackageFile({
    required this.path,
    required this.sizeBytes,
    required this.sha256,
  });

  final String path;
  final int sizeBytes;
  final String sha256;

  factory GamePackageFile.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Package file entry must be an object.');
    }
    final path = value['path'];
    final sizeBytes = value['sizeBytes'];
    final digest = value['sha256'];
    if (path is! String ||
        !_isSafePackagePath(path) ||
        sizeBytes is! int ||
        sizeBytes < 0 ||
        sizeBytes > GamePackageManifest.maxFileBytes ||
        digest is! String ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('Package file entry is invalid.');
    }
    return GamePackageFile(
      path: path,
      sizeBytes: sizeBytes,
      sha256: digest.toLowerCase(),
    );
  }

  Map<String, Object> toJson() => {
    'path': path,
    'sizeBytes': sizeBytes,
    'sha256': sha256,
  };
}

/// Validated metadata for one downloadable GTN2 game-resource package.
///
/// The manifest bytes are signed exactly as downloaded. Do not parse and
/// re-serialize them before signature verification: JSON key ordering and
/// whitespace are part of the signed byte sequence.
class GamePackageManifest {
  const GamePackageManifest({
    required this.schemaVersion,
    required this.packageId,
    required this.packageVersion,
    required this.minimumHostVersion,
    required this.hostApiVersion,
    required this.juiApiVersion,
    required this.luaApiVersion,
    required this.entryScreen,
    required this.totalSizeBytes,
    required this.files,
  });

  static const int supportedSchemaVersion = 1;
  static const int maxFiles = 10000;
  static const int maxFileBytes = 256 * 1024 * 1024;
  static const int maxPackageBytes = 2 * 1024 * 1024 * 1024;

  final int schemaVersion;
  final String packageId;
  final String packageVersion;
  final String minimumHostVersion;
  final int hostApiVersion;
  final int juiApiVersion;
  final int luaApiVersion;
  final String entryScreen;
  final int totalSizeBytes;
  final List<GamePackageFile> files;

  factory GamePackageManifest.fromBytes(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > 1024 * 1024) {
      throw const FormatException('Package manifest size is invalid.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    return GamePackageManifest.fromJson(decoded);
  }

  factory GamePackageManifest.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Package manifest must be an object.');
    }
    final schemaVersion = value['schemaVersion'];
    final packageId = value['packageId'];
    final packageVersion = value['packageVersion'];
    final minimumHostVersion = value['minimumHostVersion'];
    final hostApiVersion = value['hostApiVersion'];
    final juiApiVersion = value['juiApiVersion'];
    final luaApiVersion = value['luaApiVersion'];
    final entryScreen = value['entryScreen'];
    final totalSizeBytes = value['totalSizeBytes'];
    final rawFiles = value['files'];

    if (schemaVersion != supportedSchemaVersion ||
        packageId is! String ||
        !RegExp(r'^[a-z][a-z0-9_.-]{1,63}$').hasMatch(packageId) ||
        packageVersion is! String ||
        !RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][a-zA-Z0-9.-]+)?$')
            .hasMatch(packageVersion) ||
        minimumHostVersion is! String ||
        minimumHostVersion.isEmpty ||
        minimumHostVersion.length > 64 ||
        hostApiVersion is! int ||
        hostApiVersion < 1 ||
        juiApiVersion is! int ||
        juiApiVersion < 1 ||
        luaApiVersion is! int ||
        luaApiVersion < 1 ||
        entryScreen is! String ||
        !_isSafePackagePath(entryScreen) ||
        !entryScreen.startsWith('ui/') ||
        !entryScreen.endsWith('.jui') ||
        totalSizeBytes is! int ||
        totalSizeBytes < 0 ||
        totalSizeBytes > maxPackageBytes ||
        rawFiles is! List ||
        rawFiles.isEmpty ||
        rawFiles.length > maxFiles) {
      throw const FormatException('Package manifest fields are invalid.');
    }

    final files = rawFiles
        .map(GamePackageFile.fromJson)
        .toList(growable: false);
    final paths = <String>{};
    var measuredTotal = 0;
    for (final file in files) {
      if (!paths.add(file.path)) {
        throw const FormatException(
          'Package manifest contains duplicate paths.',
        );
      }
      measuredTotal += file.sizeBytes;
      if (measuredTotal > maxPackageBytes) {
        throw const FormatException('Package contents exceed the size limit.');
      }
    }
    if (measuredTotal != totalSizeBytes || !paths.contains(entryScreen)) {
      throw const FormatException(
        'Package size or entry-screen inventory does not match.',
      );
    }

    return GamePackageManifest(
      schemaVersion: schemaVersion as int,
      packageId: packageId,
      packageVersion: packageVersion,
      minimumHostVersion: minimumHostVersion,
      hostApiVersion: hostApiVersion,
      juiApiVersion: juiApiVersion,
      luaApiVersion: luaApiVersion,
      entryScreen: entryScreen,
      totalSizeBytes: totalSizeBytes,
      files: List.unmodifiable(files),
    );
  }
}

/// Verifies a detached Ed25519 signature over the exact manifest bytes.
class GamePackageSignatureVerifier {
  const GamePackageSignatureVerifier();

  Future<bool> verify({
    required List<int> manifestBytes,
    required String signatureBase64,
    required String publicKeyBase64,
  }) async {
    try {
      final signatureBytes = base64Decode(signatureBase64);
      final publicKeyBytes = base64Decode(publicKeyBase64);
      if (signatureBytes.length != 64 || publicKeyBytes.length != 32) {
        return false;
      }
      final algorithm = Ed25519();
      return await algorithm.verify(
        manifestBytes is Uint8List
            ? manifestBytes
            : Uint8List.fromList(manifestBytes),
        signature: Signature(
          signatureBytes,
          publicKey: SimplePublicKey(
            publicKeyBytes,
            type: KeyPairType.ed25519,
          ),
        ),
      );
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}

bool _isSafePackagePath(String value) {
  if (value.isEmpty ||
      value.length > 240 ||
      value.startsWith('/') ||
      value.startsWith(r'\\') ||
      value.contains(r'\') ||
      value.contains(':') ||
      value.contains('\u0000')) {
    return false;
  }
  final segments = value.split('/');
  return segments.every(
    (segment) =>
        segment.isNotEmpty &&
        segment != '.' &&
        segment != '..' &&
        !segment.startsWith('.'),
  );
}
