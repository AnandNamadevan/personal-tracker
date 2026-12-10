import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Encrypts every Hive box at rest with a single AES-256 key generated on
/// first run and held in the Android Keystore / iOS Keychain via
/// [FlutterSecureStorage] — never written to app storage in the clear.
///
/// [openBox] is a drop-in replacement for [Hive.openBox] that also migrates
/// a box still holding plaintext data from before encryption was added: the
/// first time it's asked for a given box name, it reads that box as-is,
/// rewrites it under the cipher, and remembers (in a small unencrypted
/// marker box) that the migration is done so it's never repeated.
class HiveEncryption {
  HiveEncryption._();

  static const _storage = FlutterSecureStorage();
  static const _keyStorageKey = 'hive_encryption_key_v1';
  static const _migratedBoxName = 'hive_encryption_migrated';

  static List<int>? _cachedKey;
  static Box? _migrated;

  static Future<HiveAesCipher> _cipher() async {
    if (_cachedKey == null) {
      final existing = await _storage.read(key: _keyStorageKey);
      if (existing != null) {
        _cachedKey = base64Decode(existing);
      } else {
        final key = Hive.generateSecureKey();
        await _storage.write(key: _keyStorageKey, value: base64Encode(key));
        _cachedKey = key;
      }
    }
    return HiveAesCipher(_cachedKey!);
  }

  static Future<Box> _migrationMarker() async {
    _migrated ??= await Hive.openBox(_migratedBoxName);
    return _migrated!;
  }

  /// Open [name] encrypted, migrating any pre-existing plaintext data in
  /// place the first time this runs on a given install.
  static Future<Box<T>> openBox<T>(String name) async {
    final cipher = await _cipher();
    final marker = await _migrationMarker();
    if (marker.get(name) != true) {
      await _migratePlaintext<T>(name, cipher);
      await marker.put(name, true);
    }
    return Hive.openBox<T>(name, encryptionCipher: cipher);
  }

  static Future<void> _migratePlaintext<T>(
      String name, HiveAesCipher cipher) async {
    if (!await Hive.boxExists(name)) return;
    final plain = await Hive.openBox<T>(name);
    final entries = Map<dynamic, T>.from(plain.toMap());
    await plain.close();
    // Always recreate the box file under the cipher — even when empty —
    // since a leftover plaintext file can't later be opened with one.
    await Hive.deleteBoxFromDisk(name);
    if (entries.isEmpty) return;
    final encrypted = await Hive.openBox<T>(name, encryptionCipher: cipher);
    await encrypted.putAll(entries);
    await encrypted.close();
  }
}
