import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart' show SSHCipherType;

/// Version 1: PBKDF2-HMAC-SHA256, two 32-byte subkeys, AES-256-CTR,
/// HMAC-SHA256 over the canonical header and ciphertext. Authenticate first.
abstract final class BackupCrypto {
  static const format = 'vps-tell-you-encrypted-backup';
  static const version = 1;
  static const iterations = 100000;
  static const maxBytes = 10 * 1024 * 1024;
  static const maxEnvelopeBytes = ((maxBytes + 2) ~/ 3) * 4 + 1024;

  static bool isEncrypted(String source) {
    if (source.length > maxEnvelopeBytes) return false;
    try {
      final obj = jsonDecode(source);
      return obj is Map && obj['format'] == format;
    } on FormatException {
      return false;
    }
  }

  static Future<String> encrypt(String plaintext, String password) =>
      Isolate.run(() {
        final bytes = utf8.encode(plaintext);
        if (bytes.length > maxBytes) {
          throw const FormatException('Backup too large');
        }
        final random = Random.secure();
        Uint8List generate() =>
            Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
        final salt = generate(), nonce = generate();
        final (key, macKey) = _derive(password, salt);
        final ciphertext = _crypt(bytes, key, nonce);
        return jsonEncode({
          'format': format,
          'version': version,
          'iterations': iterations,
          'salt': base64Encode(salt),
          'nonce': base64Encode(nonce),
          'ciphertext': base64Encode(ciphertext),
          'mac': base64Encode(_mac(macKey, salt, nonce, ciphertext)),
        });
      });

  static Future<String> decrypt(String source, String password) =>
      Isolate.run(() {
        const invalid = FormatException('Invalid encrypted backup');
        if (source.length > maxEnvelopeBytes) throw invalid;
        final obj = jsonDecode(source);
        if (obj is! Map ||
            obj.length != 7 ||
            obj['format'] != format ||
            obj['version'] is! int ||
            obj['version'] != version ||
            obj['iterations'] is! int ||
            obj['iterations'] != iterations) {
          throw invalid;
        }
        Uint8List read(String field, [int? length]) {
          final text = obj[field];
          if (text is! String) throw invalid;
          final bytes = base64Decode(text);
          if ((length != null && bytes.length != length) ||
              bytes.length > maxBytes ||
              base64Encode(bytes) != text) {
            throw invalid;
          }
          return bytes;
        }

        final salt = read('salt', 16),
            nonce = read('nonce', 16),
            tag = read('mac', 32),
            ciphertext = read('ciphertext');
        final (key, macKey) = _derive(password, salt);
        final expected = _mac(macKey, salt, nonce, ciphertext);
        var difference = 0;
        for (var i = 0; i < 32; i++) {
          difference |= expected[i] ^ tag[i];
        }
        if (difference != 0) {
          throw const FormatException('Backup authentication failed');
        }
        return utf8.decode(_crypt(ciphertext, key, nonce));
      });

  static (Uint8List, Uint8List) _derive(String password, Uint8List salt) {
    if (password.isEmpty) throw ArgumentError('Empty password');
    final prf = Hmac(sha256, utf8.encode(password));
    Uint8List block(int index) {
      var u = prf.convert([...salt, 0, 0, 0, index]).bytes;
      final result = Uint8List.fromList(u);
      for (var iteration = 1; iteration < iterations; iteration++) {
        u = prf.convert(u).bytes;
        for (var i = 0; i < 32; i++) {
          result[i] ^= u[i];
        }
      }
      return result;
    }

    return (block(1), block(2));
  }

  static List<int> _mac(
    Uint8List key,
    Uint8List salt,
    Uint8List nonce,
    Uint8List data,
  ) {
    final input = BytesBuilder(copy: false)
      ..add(utf8.encode('$format:$version:$iterations:'))
      ..add(salt)
      ..add(nonce)
      ..add(data);
    return Hmac(sha256, key).convert(input.takeBytes()).bytes;
  }

  static Uint8List _crypt(Uint8List input, Uint8List key, Uint8List nonce) {
    // Reuse dartssh2's public pure Dart AES-CTR implementation. CTR operates
    // symmetrically; discard unused bytes from the final keystream block.
    final cipher = SSHCipherType.aes256ctr.createCipher(
      key,
      nonce,
      forEncryption: true,
    );
    final buffer = Uint8List((input.length + 15) ~/ 16 * 16)..setAll(0, input);
    for (var offset = 0; offset < buffer.length; offset += 16) {
      cipher.processBlock(buffer, offset, buffer, offset);
    }
    return Uint8List.sublistView(buffer, 0, input.length);
  }
}
