import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

// These parameters also verify PINs enrolled by earlier releases.
const _iterations = 210000;
const _keyBytes = 32;
const _channel = MethodChannel('emenu/pin');

Future<List<int>> deriveRegisterPin(String pin, List<int> salt) async {
  if (Platform.isWindows) {
    return Isolate.run(() => _deriveWindows(pin, salt));
  }
  if (Platform.isAndroid) {
    try {
      final result = await _channel.invokeMethod<Uint8List>('derive', {
        'pin': pin,
        'salt': Uint8List.fromList(salt),
        'iterations': _iterations,
        'bits': _keyBytes * 8,
      });
      if (result?.length != _keyBytes) {
        throw StateError('Invalid PIN derivation result');
      }
      return result!;
    } on MissingPluginException {
      // Older Android providers may lack PBKDF2WithHmacSHA256.
    }
  }
  return Isolate.run(() async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _iterations,
      bits: _keyBytes * 8,
    ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
    return key.extractBytes();
  });
}

typedef _BCryptNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Uint64,
  Pointer<Uint8>,
  Uint32,
  Uint32,
);
typedef _BCryptDart = int Function(
  Pointer<Void>,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  int,
  Pointer<Uint8>,
  int,
  int,
);

Uint8List _deriveWindows(String pin, List<int> salt) => using((arena) {
  final library = DynamicLibrary.open('bcrypt.dll');
  arena.onReleaseAll(library.close);
  final derive = library.lookupFunction<_BCryptNative, _BCryptDart>(
    'BCryptDeriveKeyPBKDF2',
  );
  // BCRYPT_HMAC_SHA256_ALG_HANDLE is a system-owned Windows CNG pseudo-handle.
  final sha256 = Pointer<Void>.fromAddress(0xb1);
  final password = arena<Uint8>(pin.length);
  final nonce = arena<Uint8>(salt.length);
  final output = arena<Uint8>(_keyBytes);
  try {
    password.asTypedList(pin.length).setAll(0, pin.codeUnits);
    nonce.asTypedList(salt.length).setAll(0, salt);
    final status = derive(
      sha256,
      password,
      pin.length,
      nonce,
      salt.length,
      _iterations,
      output,
      _keyBytes,
      0,
    );
    if (status != 0) {
      throw StateError('Windows PIN derivation failed ($status)');
    }
    return Uint8List.fromList(output.asTypedList(_keyBytes));
  } finally {
    password.asTypedList(pin.length).fillRange(0, pin.length, 0);
    output.asTypedList(_keyBytes).fillRange(0, _keyBytes, 0);
  }
});
