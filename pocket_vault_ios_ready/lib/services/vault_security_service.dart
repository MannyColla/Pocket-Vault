import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class VaultSecurityService {
  static const _keyStorageName = 'vault_aes256_master_key';
  final LocalAuthentication _auth = LocalAuthentication();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(migrateOnAlgorithmChange: true),
  );

  Future<bool> authenticateUser() async {
    final canCheck = await _auth.canCheckBiometrics;
    final isSupported = await _auth.isDeviceSupported();
    if (!canCheck && !isSupported) return true;

    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock your encrypted document vault',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<String> getOrCreateMasterKey() async {
    String? base64Key = await _secureStorage.read(key: _keyStorageName);
    if (base64Key == null) {
      final random = Random.secure();
      final bytes = Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
      base64Key = base64UrlEncode(bytes);
      await _secureStorage.write(key: _keyStorageName, value: base64Key);
    }
    return base64Key;
  }

  Future<Uint8List> encryptBytes(Uint8List plainBytes) async {
    final keyString = await getOrCreateMasterKey();
    final key = enc.Key.fromBase64(keyString);
    final iv = enc.IV.fromSecureRandom(16);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));

    final encrypted = encrypter.encryptBytes(plainBytes, iv: iv);
    return Uint8List.fromList([...iv.bytes, ...encrypted.bytes]);
  }

  Future<Uint8List> decryptBytes(Uint8List cipherWithIv) async {
    final keyString = await getOrCreateMasterKey();
    final key = enc.Key.fromBase64(keyString);
    final iv = enc.IV(cipherWithIv.sublist(0, 16));
    final cipherBytes = cipherWithIv.sublist(16);

    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    return Uint8List.fromList(
      encrypter.decryptBytes(enc.Encrypted(cipherBytes), iv: iv),
    );
  }
}
