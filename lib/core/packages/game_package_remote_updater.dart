import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import 'game_package_repository.dart';

typedef GamePackageDownloadProgress = void Function(
  int receivedBytes,
  int totalBytes,
  String currentFile,
);

class GamePackageUpdateResult {
  const GamePackageUpdateResult({
    required this.updated,
    required this.packageVersion,
    required this.revision,
    required this.packageDirectory,
  });

  final bool updated;
  final int packageVersion;
  final int revision;
  final Directory packageDirectory;
}

/// Downloads signed declarative content only. It never loads executable code.
///
/// Configure both values at build time. An absent key or URL fails closed and
/// leaves the bundled starter package untouched.
class GamePackageRemoteUpdater {
  GamePackageRemoteUpdater({
    HttpClient? httpClient,
    Future<Directory> Function()? supportDirectory,
    String manifestUrl = const String.fromEnvironment(
      'GTN2_GAME_PACKAGE_MANIFEST_URL',
    ),
    String publicKeyBase64 = const String.fromEnvironment(
      'GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64',
    ),
  }) : _httpClient = httpClient ?? HttpClient(),
       _supportDirectory =
           supportDirectory ?? getApplicationSupportDirectory,
       _manifestUrl = manifestUrl,
       _publicKeyBase64 = publicKeyBase64;

  static const int maxManifestBytes = 256 * 1024;
  static const int maxFileBytes = 8 * 1024 * 1024;
  static const int maxPackageBytes = 64 * 1024 * 1024;
  static const int maxFileCount = 64;

  final HttpClient _httpClient;
  final Future<Directory> Function() _supportDirectory;
  final String _manifestUrl;
  final String _publicKeyBase64;

  Future<GamePackageUpdateResult?> refresh({
    GamePackageDownloadProgress? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_manifestUrl.isEmpty || _publicKeyBase64.isEmpty) {
      throw StateError(
        'Remote game packages are not configured. The bundled starter remains available.',
      );
    }

    final manifestUri = Uri.tryParse(_manifestUrl);
    if (manifestUri == null ||
        manifestUri.scheme != 'https' ||
        manifestUri.host.isEmpty ||
        manifestUri.userInfo.isNotEmpty) {
      throw const FormatException('Package manifest URL must use HTTPS.');
    }

    final root = Directory(
      '${(await _supportDirectory()).path}${Platform.pathSeparator}gtn2-packages',
    );
    await root.create(recursive: true);
    final envelopeBytes = await _readResponse(
      manifestUri,
      maxBytes: maxManifestBytes,
      isCancelled: isCancelled,
    );
    final envelope = _decodeEnvelope(envelopeBytes);
    final payloadBytes = base64.decode(envelope.payloadBase64);
    await _verifySignature(payloadBytes, envelope.signatureBase64);
    final decoded = jsonDecode(utf8.decode(payloadBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Signed package payload must be an object.');
    }
    final manifest = GamePackageManifest.fromJson(decoded);
    if (manifest.files.length > maxFileCount ||
        manifest.files.any((file) => file.bytes > maxFileBytes) ||
        manifest.totalBytes > maxPackageBytes) {
      throw const FormatException('Package exceeds the remote delivery limits.');
    }

    final active = await _readPointer(root);
    final highestVersion = await _readHighWater(root);
    final incoming = _versionKey(manifest.packageVersion, manifest.revision);
    final activeKey = active == null
        ? 0
        : _versionKey(active.$1, active.$2);
    if (incoming < activeKey || incoming < highestVersion) {
      throw const FormatException('Package downgrade rejected.');
    }
    if (incoming == activeKey && incoming == highestVersion) {
      return GamePackageUpdateResult(
        updated: false,
        packageVersion: manifest.packageVersion,
        revision: manifest.revision,
        packageDirectory: Directory(active!. $3),
      );
    }

    final packageName =
        'package-${manifest.packageVersion}-${manifest.revision}';
    final staging = Directory(
      '${root.path}${Platform.pathSeparator}$packageName.staging',
    );
    final destination = Directory(
      '${root.path}${Platform.pathSeparator}$packageName',
    );
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);

    var receivedTotal = 0;
    try {
      final baseUri = manifestUri.resolve('./');
      for (final file in manifest.files) {
        if (isCancelled?.call() ?? false) {
          throw const _DownloadCancelled();
        }
        final fileUri = baseUri.resolve(file.path);
        if (fileUri.scheme != 'https' ||
            fileUri.host != manifestUri.host ||
            fileUri.port != manifestUri.port ||
            fileUri.userInfo.isNotEmpty) {
          throw const FormatException(
            'Package file URL escaped the configured HTTPS origin.',
          );
        }
        final bytes = await _readResponse(
          fileUri,
          maxBytes: file.bytes,
          isCancelled: isCancelled,
          onChunk: (count) {
            receivedTotal += count;
            onProgress?.call(
              receivedTotal,
              manifest.totalBytes,
              file.path,
            );
          },
        );
        if (bytes.length != file.bytes ||
            _sha256(bytes) != file.sha256) {
          throw FormatException(
            'Package integrity check failed for ${file.path}.',
          );
        }
        final target = File(
          '${staging.path}${Platform.pathSeparator}${file.path.replaceAll('/', Platform.pathSeparator)}',
        );
        await target.parent.create(recursive: true);
        await target.writeAsBytes(bytes, flush: true);
      }

      await _validateStagedPackage(staging, manifest);
      if (isCancelled?.call() ?? false) {
        throw const _DownloadCancelled();
      }
      if (await destination.exists()) {
        await destination.delete(recursive: true);
      }
      await staging.rename(destination.path);
      await _writeAtomically(
        File('${root.path}${Platform.pathSeparator}highest_version.txt'),
        incoming.toString(),
      );
      await _writeAtomically(
        File('${root.path}${Platform.pathSeparator}active_package.json'),
        jsonEncode({
          'packageVersion': manifest.packageVersion,
          'revision': manifest.revision,
          'directory': packageName,
        }),
      );
      return GamePackageUpdateResult(
        updated: true,
        packageVersion: manifest.packageVersion,
        revision: manifest.revision,
        packageDirectory: destination,
      );
    } catch (_) {
      if (await staging.exists()) {
        await staging.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<void> _validateStagedPackage(
    Directory directory,
    GamePackageManifest manifest,
  ) async {
    var entryFound = false;
    for (final file in manifest.files) {
      final path = File(
        '${directory.path}${Platform.pathSeparator}${file.path.replaceAll('/', Platform.pathSeparator)}',
      );
      if (!await path.exists() || await path.length() != file.bytes) {
        throw FormatException('Staged package is missing ${file.path}.');
      }
      final bytes = await path.readAsBytes();
      if (_sha256(bytes) != file.sha256) {
        throw FormatException('Staged package hash mismatch: ${file.path}.');
      }
      if (file.kind == GamePackageFileKind.ui) {
        final parsed = JuiParser().parse(utf8.decode(bytes));
        if (!parsed.isSuccess || parsed.document == null) {
          throw FormatException('Invalid JUI screen: ${file.path}.');
        }
        if (parsed.document!.id == manifest.entryScreen) {
          entryFound = true;
        }
      } else if (file.kind == GamePackageFileKind.catalog ||
          file.kind == GamePackageFileKind.localization) {
        final json = jsonDecode(utf8.decode(bytes));
        if (json is! Map<String, dynamic> || json['schemaVersion'] != 1) {
          throw FormatException('Invalid package JSON: ${file.path}.');
        }
      }
    }
    if (!entryFound) {
      throw const FormatException('Package entry screen was not found.');
    }
  }

  Future<Uint8List> _readResponse(
    Uri uri, {
    required int maxBytes,
    bool Function()? isCancelled,
    void Function(int count)? onChunk,
  }) async {
    final request = await _httpClient.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json, */*');
    request.headers.set(HttpHeaders.userAgentHeader, 'GTN2-GamePackage/1');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Package server returned HTTP ${response.statusCode}.');
    }
    if (response.contentLength > maxBytes) {
      throw const FormatException('Package response exceeds its size limit.');
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response) {
      if (isCancelled?.call() ?? false) {
        throw const _DownloadCancelled();
      }
      received += chunk.length;
      if (received > maxBytes) {
        throw const FormatException('Package response exceeds its size limit.');
      }
      builder.add(chunk);
      onChunk?.call(chunk.length);
    }
    return builder.takeBytes();
  }

  Future<void> _verifySignature(
    List<int> payload,
    String signatureBase64,
  ) async {
    final encodedKey = base64.decode(_publicKeyBase64);
    final key = _parseSubjectPublicKeyInfo(encodedKey);
    final algorithm = RsaSsaPkcs1v15(Sha256());
    final valid = await algorithm.verify(
      payload,
      signature: Signature(
        base64.decode(signatureBase64),
        publicKey: key,
      ),
    );
    if (!valid) {
      throw const FormatException('Package manifest signature is invalid.');
    }
  }

  static _SignedEnvelope _decodeEnvelope(List<int> bytes) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(
          {'payloadBase64', 'signatureBase64'},
        ).isNotEmpty ||
        value['payloadBase64'] is! String ||
        value['signatureBase64'] is! String) {
      throw const FormatException('Malformed signed package envelope.');
    }
    return _SignedEnvelope(
      payloadBase64: value['payloadBase64'] as String,
      signatureBase64: value['signatureBase64'] as String,
    );
  }

  static RsaPublicKey _parseSubjectPublicKeyInfo(List<int> der) {
    final reader = _DerReader(der);
    final outer = reader.readElement(0x30);
    final sequence = _DerReader(outer);
    sequence.readElement(0x30); // RSA algorithm identifier.
    final bitString = sequence.readElement(0x03);
    if (bitString.isEmpty || bitString.first != 0) {
      throw const FormatException('Invalid RSA public key bit string.');
    }
    final rsaReader = _DerReader(bitString.sublist(1));
    final rsaSequence = _DerReader(rsaReader.readElement(0x30));
    final modulus = rsaSequence.readElement(0x02);
    final exponent = rsaSequence.readElement(0x02);
    if (modulus.isEmpty ||
        exponent.isEmpty ||
        modulus.length < 256 ||
        modulus.length > 1025 ||
        exponent.length > 8) {
      throw const FormatException('RSA package public key is invalid.');
    }
    return RsaPublicKey(
      n: _unsignedInteger(modulus),
      e: _unsignedInteger(exponent),
    );
  }

  static List<int> _unsignedInteger(List<int> value) {
    var start = 0;
    while (start < value.length - 1 && value[start] == 0) {
      start++;
    }
    return value.sublist(start);
  }

  static String _sha256(List<int> bytes) =>
      Sha256().hash(bytes).then((hash) => hash.bytes).toString();
}
