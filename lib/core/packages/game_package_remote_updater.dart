import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:jarrlyyui_language/jarrlyyui_language.dart';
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
       _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
       _manifestUrl = manifestUrl,
       _publicKeyBase64 = publicKeyBase64;

  static const int maxManifestBytes = 256 * 1024;
  static const int maxFileBytes = 5 * 1024 * 1024;
  static const int maxPackageBytes = 20 * 1024 * 1024;
  static const int maxFileCount = 64;

  final HttpClient _httpClient;
  final Future<Directory> Function() _supportDirectory;
  final String _manifestUrl;
  final String _publicKeyBase64;

  Future<GamePackageUpdateResult> refresh({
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
        manifestUri.userInfo.isNotEmpty ||
        manifestUri.hasQuery ||
        manifestUri.hasFragment) {
      throw const FormatException('Package manifest URL must use HTTPS.');
    }

    _httpClient.connectionTimeout = const Duration(seconds: 10);
    final support = await _supportDirectory();
    final root = Directory(
      '${support.path}${Platform.pathSeparator}gtn2-packages',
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
      throw const FormatException(
        'Package exceeds the remote delivery limits.',
      );
    }

    final active = await _readActivePackage(root);
    final highWater = await _readHighWater(root);
    final activeVersionOrder = active == null
        ? 1
        : _compareVersion(
            manifest.packageVersion,
            manifest.revision,
            active.$1,
            active.$2,
          );
    final highWaterOrder = highWater == null
        ? 1
        : _compareVersion(
            manifest.packageVersion,
            manifest.revision,
            highWater.$1,
            highWater.$2,
          );
    if (activeVersionOrder < 0 || highWaterOrder < 0) {
      throw const FormatException('Package downgrade rejected.');
    }
    if (activeVersionOrder == 0 && highWaterOrder == 0) {
      return GamePackageUpdateResult(
        updated: false,
        packageVersion: manifest.packageVersion,
        revision: manifest.revision,
        packageDirectory: Directory(active!.$3),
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
      await File(
        '${staging.path}${Platform.pathSeparator}signed_manifest.json',
      ).writeAsBytes(envelopeBytes, flush: true);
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
            onProgress?.call(receivedTotal, manifest.totalBytes, file.path);
          },
        );
        if (bytes.length != file.bytes || _sha256(bytes) != file.sha256) {
          throw FormatException(
            'Package integrity check failed for ${file.path}.',
          );
        }
        final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
        final target = File(
          '${staging.path}${Platform.pathSeparator}$relativePath',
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

      // Immutable pointer/high-water records avoid replacing a live pointer.
      // A partially written new record is ignored on the next startup.
      await _writeImmutableRecord(
        root,
        'high-water-${manifest.packageVersion}-${manifest.revision}.txt',
        '${manifest.packageVersion}:${manifest.revision}',
      );
      await _writeImmutableRecord(
        root,
        'active-${manifest.packageVersion}-${manifest.revision}.json',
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

  Future<(int, int, String)?> _readActivePackage(Directory root) async {
    final files = await root
        .list()
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    final candidates = <(int, int, String)>[];
    for (final file in files) {
      final match = RegExp(r'^active-(\d+)-(\d+)\.json
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      try {
        final value = jsonDecode(await file.readAsString());
        if (value is! Map<String, dynamic> ||
            value['packageVersion'] != version ||
            value['revision'] != revision ||
            value['directory'] != 'package-$version-$revision') {
          continue;
        }
        final directory = Directory(
          '${root.path}${Platform.pathSeparator}package-$version-$revision',
        );
        if (!await directory.exists()) continue;
        final manifestFile = File(
          '${directory.path}${Platform.pathSeparator}signed_manifest.json',
        );
        if (!await manifestFile.exists()) continue;
        if (await manifestFile.length() > maxManifestBytes) continue;
        final envelope = _decodeEnvelope(await manifestFile.readAsBytes());
        final payload = base64.decode(envelope.payloadBase64);
        await _verifySignature(payload, envelope.signatureBase64);
        final decoded = jsonDecode(utf8.decode(payload));
        if (decoded is! Map<String, dynamic>) continue;
        final manifest = GamePackageManifest.fromJson(decoded);
        if (manifest.packageVersion != version ||
            manifest.revision != revision) {
          continue;
        }
        await _validateStagedPackage(directory, manifest);
        candidates.add((version, revision, directory.path));
      } catch (_) {
        // Ignore corrupt pointers and fall back to the previous verified one.
      }
    }
    candidates.sort(
      (a, b) => _compareVersion(b.$1, b.$2, a.$1, a.$2),
    );
    return candidates.isEmpty ? null : candidates.first;
  }

  Future<(int, int)?> _readHighWater(Directory root) async {
    final files = await root
        .list()
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    (int, int)? highest;
    for (final file in files) {
      final match = RegExp(r'^high-water-(\d+)-(\d+)\.txt
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      if (highest == null ||
          _compareVersion(version, revision, highest.$1, highest.$2) > 0) {
        highest = (version, revision);
      }
    }
    return highest;
  }

  Future<void> _writeImmutableRecord(
    Directory root,
    String fileName,
    String contents,
  ) async {
    final destination = File(
      '${root.path}${Platform.pathSeparator}$fileName',
    );
    if (await destination.exists()) {
      if (await destination.readAsString() == contents) return;
      await destination.delete();
    }
    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  }

  Future<void> _validateStagedPackage(
    Directory directory,
    GamePackageManifest manifest,
  ) async {
    var entryFound = false;
    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final path = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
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
    final response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Package server returned HTTP ${response.statusCode}.',
      );
    }
    if (response.contentLength > maxBytes) {
      throw const FormatException('Package response exceeds its size limit.');
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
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
        value.length != 2 ||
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
    final outer = _DerReader(reader.readElement(0x30));
    final algorithm = _DerReader(outer.readElement(0x30));
    final algorithmOid = algorithm.readElement(0x06);
    const rsaEncryptionOid = [
      0x2a,
      0x86,
      0x48,
      0x86,
      0xf7,
      0x0d,
      0x01,
      0x01,
      0x01,
    ];
    if (!_bytesEqual(algorithmOid, rsaEncryptionOid)) {
      throw const FormatException('Package signing key is not an RSA key.');
    }
    final bitString = outer.readElement(0x03);
    if (bitString.isEmpty || bitString.first != 0) {
      throw const FormatException('Invalid RSA public key bit string.');
    }
    final rsaSequence = _DerReader(
      _DerReader(bitString.sublist(1)).readElement(0x30),
    );
    final modulus = rsaSequence.readElement(0x02);
    final exponent = rsaSequence.readElement(0x02);
    if (modulus.length < 256 ||
        modulus.length > 1025 ||
        exponent.isEmpty ||
        exponent.length > 8) {
      throw const FormatException('RSA package public key is invalid.');
    }
    return RsaPublicKey(
      n: _unsignedInteger(modulus),
      e: _unsignedInteger(exponent),
    );
  }

  static bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static List<int> _unsignedInteger(List<int> value) {
    var start = 0;
    while (start < value.length - 1 && value[start] == 0) {
      start++;
    }
    return value.sublist(start);
  }

  static int _compareVersion(int av, int ar, int bv, int br) {
    final versionOrder = av.compareTo(bv);
    return versionOrder == 0 ? ar.compareTo(br) : versionOrder;
  }

  static String _sha256(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString();
}

class _SignedEnvelope {
  const _SignedEnvelope({
    required this.payloadBase64,
    required this.signatureBase64,
  });

  final String payloadBase64;
  final String signatureBase64;
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  int _offset = 0;

  List<int> readElement(int expectedTag) {
    if (_offset + 2 > bytes.length || bytes[_offset++] != expectedTag) {
      throw const FormatException('Invalid DER public key structure.');
    }
    var length = bytes[_offset++];
    if ((length & 0x80) != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || _offset + count > bytes.length) {
        throw const FormatException('Invalid DER length.');
      }
      length = 0;
      for (var index = 0; index < count; index++) {
        length = (length << 8) | bytes[_offset++];
      }
    }
    if (length < 0 || _offset + length > bytes.length) {
      throw const FormatException('Truncated DER public key.');
    }
    final result = bytes.sublist(_offset, _offset + length);
    _offset += length;
    return result;
  }
}
).firstMatch(
        file.uri.pathSegments.last,
      );
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      try {
        final value = jsonDecode(await file.readAsString());
        if (value is! Map<String, dynamic> ||
            value['packageVersion'] != version ||
            value['revision'] != revision ||
            value['directory'] != 'package-$version-$revision') {
          continue;
        }
        final directory = Directory(
          '${root.path}${Platform.pathSeparator}package-$version-$revision',
        );
        if (!await directory.exists()) continue;
        final manifestFile = File(
          '${directory.path}${Platform.pathSeparator}signed_manifest.json',
        );
        if (!await manifestFile.exists()) continue;
        if (await manifestFile.length() > maxManifestBytes) continue;
        final envelope = _decodeEnvelope(await manifestFile.readAsBytes());
        final payload = base64.decode(envelope.payloadBase64);
        await _verifySignature(payload, envelope.signatureBase64);
        final decoded = jsonDecode(utf8.decode(payload));
        if (decoded is! Map<String, dynamic>) continue;
        final manifest = GamePackageManifest.fromJson(decoded);
        if (manifest.packageVersion != version ||
            manifest.revision != revision) {
          continue;
        }
        await _validateStagedPackage(directory, manifest);
        candidates.add((version, revision, directory.path));
      } catch (_) {
        // Ignore corrupt pointers and fall back to the previous verified one.
      }
    }
    candidates.sort(
      (a, b) => _compareVersion(b.$1, b.$2, a.$1, a.$2),
    );
    return candidates.isEmpty ? null : candidates.first;
  }

  Future<(int, int)?> _readHighWater(Directory root) async {
    final files = await root
        .list()
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    (int, int)? highest;
    for (final file in files) {
      final match = RegExp(r'^high-water-(\d+)-(\d+)\.txt$')
          .firstMatch(file.uri.pathSegments.last);
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      if (highest == null ||
          _compareVersion(version, revision, highest.$1, highest.$2) > 0) {
        highest = (version, revision);
      }
    }
    return highest;
  }

  Future<void> _writeImmutableRecord(
    Directory root,
    String fileName,
    String contents,
  ) async {
    final destination = File(
      '${root.path}${Platform.pathSeparator}$fileName',
    );
    if (await destination.exists()) {
      if (await destination.readAsString() == contents) return;
      await destination.delete();
    }
    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  }

  Future<void> _validateStagedPackage(
    Directory directory,
    GamePackageManifest manifest,
  ) async {
    var entryFound = false;
    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final path = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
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
    final response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Package server returned HTTP ${response.statusCode}.',
      );
    }
    if (response.contentLength > maxBytes) {
      throw const FormatException('Package response exceeds its size limit.');
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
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
        value.length != 2 ||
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
    final outer = _DerReader(reader.readElement(0x30));
    final algorithm = _DerReader(outer.readElement(0x30));
    final algorithmOid = algorithm.readElement(0x06);
    const rsaEncryptionOid = [
      0x2a,
      0x86,
      0x48,
      0x86,
      0xf7,
      0x0d,
      0x01,
      0x01,
      0x01,
    ];
    if (!_bytesEqual(algorithmOid, rsaEncryptionOid)) {
      throw const FormatException('Package signing key is not an RSA key.');
    }
    final bitString = outer.readElement(0x03);
    if (bitString.isEmpty || bitString.first != 0) {
      throw const FormatException('Invalid RSA public key bit string.');
    }
    final rsaSequence = _DerReader(
      _DerReader(bitString.sublist(1)).readElement(0x30),
    );
    final modulus = rsaSequence.readElement(0x02);
    final exponent = rsaSequence.readElement(0x02);
    if (modulus.length < 256 ||
        modulus.length > 1025 ||
        exponent.isEmpty ||
        exponent.length > 8) {
      throw const FormatException('RSA package public key is invalid.');
    }
    return RsaPublicKey(
      n: _unsignedInteger(modulus),
      e: _unsignedInteger(exponent),
    );
  }

  static bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static List<int> _unsignedInteger(List<int> value) {
    var start = 0;
    while (start < value.length - 1 && value[start] == 0) {
      start++;
    }
    return value.sublist(start);
  }

  static int _compareVersion(int av, int ar, int bv, int br) {
    final versionOrder = av.compareTo(bv);
    return versionOrder == 0 ? ar.compareTo(br) : versionOrder;
  }

  static String _sha256(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString();
}

class _SignedEnvelope {
  const _SignedEnvelope({
    required this.payloadBase64,
    required this.signatureBase64,
  });

  final String payloadBase64;
  final String signatureBase64;
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  int _offset = 0;

  List<int> readElement(int expectedTag) {
    if (_offset + 2 > bytes.length || bytes[_offset++] != expectedTag) {
      throw const FormatException('Invalid DER public key structure.');
    }
    var length = bytes[_offset++];
    if ((length & 0x80) != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || _offset + count > bytes.length) {
        throw const FormatException('Invalid DER length.');
      }
      length = 0;
      for (var index = 0; index < count; index++) {
        length = (length << 8) | bytes[_offset++];
      }
    }
    if (length < 0 || _offset + length > bytes.length) {
      throw const FormatException('Truncated DER public key.');
    }
    final result = bytes.sublist(_offset, _offset + length);
    _offset += length;
    return result;
  }
}
).firstMatch(
        file.uri.pathSegments.last,
      );
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      if (highest == null ||
          _compareVersion(version, revision, highest.$1, highest.$2) > 0) {
        highest = (version, revision);
      }
    }
    return highest;
  }

  Future<void> _writeImmutableRecord(
    Directory root,
    String fileName,
    String contents,
  ) async {
    final destination = File(
      '${root.path}${Platform.pathSeparator}$fileName',
    );
    if (await destination.exists()) {
      if (await destination.readAsString() == contents) return;
      await destination.delete();
    }
    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  }

  Future<void> _validateStagedPackage(
    Directory directory,
    GamePackageManifest manifest,
  ) async {
    var entryFound = false;
    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final path = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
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
    final response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Package server returned HTTP ${response.statusCode}.',
      );
    }
    if (response.contentLength > maxBytes) {
      throw const FormatException('Package response exceeds its size limit.');
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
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
        value.length != 2 ||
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
    final outer = _DerReader(reader.readElement(0x30));
    final algorithm = _DerReader(outer.readElement(0x30));
    final algorithmOid = algorithm.readElement(0x06);
    const rsaEncryptionOid = [
      0x2a,
      0x86,
      0x48,
      0x86,
      0xf7,
      0x0d,
      0x01,
      0x01,
      0x01,
    ];
    if (!_bytesEqual(algorithmOid, rsaEncryptionOid)) {
      throw const FormatException('Package signing key is not an RSA key.');
    }
    final bitString = outer.readElement(0x03);
    if (bitString.isEmpty || bitString.first != 0) {
      throw const FormatException('Invalid RSA public key bit string.');
    }
    final rsaSequence = _DerReader(
      _DerReader(bitString.sublist(1)).readElement(0x30),
    );
    final modulus = rsaSequence.readElement(0x02);
    final exponent = rsaSequence.readElement(0x02);
    if (modulus.length < 256 ||
        modulus.length > 1025 ||
        exponent.isEmpty ||
        exponent.length > 8) {
      throw const FormatException('RSA package public key is invalid.');
    }
    return RsaPublicKey(
      n: _unsignedInteger(modulus),
      e: _unsignedInteger(exponent),
    );
  }

  static bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static List<int> _unsignedInteger(List<int> value) {
    var start = 0;
    while (start < value.length - 1 && value[start] == 0) {
      start++;
    }
    return value.sublist(start);
  }

  static int _compareVersion(int av, int ar, int bv, int br) {
    final versionOrder = av.compareTo(bv);
    return versionOrder == 0 ? ar.compareTo(br) : versionOrder;
  }

  static String _sha256(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString();
}

class _SignedEnvelope {
  const _SignedEnvelope({
    required this.payloadBase64,
    required this.signatureBase64,
  });

  final String payloadBase64;
  final String signatureBase64;
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  int _offset = 0;

  List<int> readElement(int expectedTag) {
    if (_offset + 2 > bytes.length || bytes[_offset++] != expectedTag) {
      throw const FormatException('Invalid DER public key structure.');
    }
    var length = bytes[_offset++];
    if ((length & 0x80) != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || _offset + count > bytes.length) {
        throw const FormatException('Invalid DER length.');
      }
      length = 0;
      for (var index = 0; index < count; index++) {
        length = (length << 8) | bytes[_offset++];
      }
    }
    if (length < 0 || _offset + length > bytes.length) {
      throw const FormatException('Truncated DER public key.');
    }
    final result = bytes.sublist(_offset, _offset + length);
    _offset += length;
    return result;
  }
}
).firstMatch(
        file.uri.pathSegments.last,
      );
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      try {
        final value = jsonDecode(await file.readAsString());
        if (value is! Map<String, dynamic> ||
            value['packageVersion'] != version ||
            value['revision'] != revision ||
            value['directory'] != 'package-$version-$revision') {
          continue;
        }
        final directory = Directory(
          '${root.path}${Platform.pathSeparator}package-$version-$revision',
        );
        if (!await directory.exists()) continue;
        final manifestFile = File(
          '${directory.path}${Platform.pathSeparator}signed_manifest.json',
        );
        if (!await manifestFile.exists()) continue;
        if (await manifestFile.length() > maxManifestBytes) continue;
        final envelope = _decodeEnvelope(await manifestFile.readAsBytes());
        final payload = base64.decode(envelope.payloadBase64);
        await _verifySignature(payload, envelope.signatureBase64);
        final decoded = jsonDecode(utf8.decode(payload));
        if (decoded is! Map<String, dynamic>) continue;
        final manifest = GamePackageManifest.fromJson(decoded);
        if (manifest.packageVersion != version ||
            manifest.revision != revision) {
          continue;
        }
        await _validateStagedPackage(directory, manifest);
        candidates.add((version, revision, directory.path));
      } catch (_) {
        // Ignore corrupt pointers and fall back to the previous verified one.
      }
    }
    candidates.sort(
      (a, b) => _compareVersion(b.$1, b.$2, a.$1, a.$2),
    );
    return candidates.isEmpty ? null : candidates.first;
  }

  Future<(int, int)?> _readHighWater(Directory root) async {
    final files = await root
        .list()
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    (int, int)? highest;
    for (final file in files) {
      final match = RegExp(r'^high-water-(\d+)-(\d+)\.txt$')
          .firstMatch(file.uri.pathSegments.last);
      if (match == null) continue;
      final version = int.tryParse(match.group(1)!);
      final revision = int.tryParse(match.group(2)!);
      if (version == null || revision == null) continue;
      if (highest == null ||
          _compareVersion(version, revision, highest.$1, highest.$2) > 0) {
        highest = (version, revision);
      }
    }
    return highest;
  }

  Future<void> _writeImmutableRecord(
    Directory root,
    String fileName,
    String contents,
  ) async {
    final destination = File(
      '${root.path}${Platform.pathSeparator}$fileName',
    );
    if (await destination.exists()) {
      if (await destination.readAsString() == contents) return;
      await destination.delete();
    }
    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  }

  Future<void> _validateStagedPackage(
    Directory directory,
    GamePackageManifest manifest,
  ) async {
    var entryFound = false;
    for (final file in manifest.files) {
      final relativePath = file.path.replaceAll('/', Platform.pathSeparator);
      final path = File(
        '${directory.path}${Platform.pathSeparator}$relativePath',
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
    final response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Package server returned HTTP ${response.statusCode}.',
      );
    }
    if (response.contentLength > maxBytes) {
      throw const FormatException('Package response exceeds its size limit.');
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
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
        value.length != 2 ||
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
    final outer = _DerReader(reader.readElement(0x30));
    final algorithm = _DerReader(outer.readElement(0x30));
    final algorithmOid = algorithm.readElement(0x06);
    const rsaEncryptionOid = [
      0x2a,
      0x86,
      0x48,
      0x86,
      0xf7,
      0x0d,
      0x01,
      0x01,
      0x01,
    ];
    if (!_bytesEqual(algorithmOid, rsaEncryptionOid)) {
      throw const FormatException('Package signing key is not an RSA key.');
    }
    final bitString = outer.readElement(0x03);
    if (bitString.isEmpty || bitString.first != 0) {
      throw const FormatException('Invalid RSA public key bit string.');
    }
    final rsaSequence = _DerReader(
      _DerReader(bitString.sublist(1)).readElement(0x30),
    );
    final modulus = rsaSequence.readElement(0x02);
    final exponent = rsaSequence.readElement(0x02);
    if (modulus.length < 256 ||
        modulus.length > 1025 ||
        exponent.isEmpty ||
        exponent.length > 8) {
      throw const FormatException('RSA package public key is invalid.');
    }
    return RsaPublicKey(
      n: _unsignedInteger(modulus),
      e: _unsignedInteger(exponent),
    );
  }

  static bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static List<int> _unsignedInteger(List<int> value) {
    var start = 0;
    while (start < value.length - 1 && value[start] == 0) {
      start++;
    }
    return value.sublist(start);
  }

  static int _compareVersion(int av, int ar, int bv, int br) {
    final versionOrder = av.compareTo(bv);
    return versionOrder == 0 ? ar.compareTo(br) : versionOrder;
  }

  static String _sha256(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString();
}

class _SignedEnvelope {
  const _SignedEnvelope({
    required this.payloadBase64,
    required this.signatureBase64,
  });

  final String payloadBase64;
  final String signatureBase64;
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  int _offset = 0;

  List<int> readElement(int expectedTag) {
    if (_offset + 2 > bytes.length || bytes[_offset++] != expectedTag) {
      throw const FormatException('Invalid DER public key structure.');
    }
    var length = bytes[_offset++];
    if ((length & 0x80) != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || _offset + count > bytes.length) {
        throw const FormatException('Invalid DER length.');
      }
      length = 0;
      for (var index = 0; index < count; index++) {
        length = (length << 8) | bytes[_offset++];
      }
    }
    if (length < 0 || _offset + length > bytes.length) {
      throw const FormatException('Truncated DER public key.');
    }
    final result = bytes.sublist(_offset, _offset + length);
    _offset += length;
    return result;
  }
}
