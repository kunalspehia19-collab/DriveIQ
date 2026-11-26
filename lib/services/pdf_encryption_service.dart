import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/src/pdf/format/num.dart'; // ignore: implementation_imports
import 'package:pdf/src/pdf/format/object_base.dart'; // ignore: implementation_imports
import 'package:pdf/src/pdf/format/string.dart'; // ignore: implementation_imports

/// ISO 32000-1 Standard Security Handler (Revision 3, RC4 128-bit)
/// for password-protecting exported DriveIQ PDF documents.
class PdfStandardEncryption extends PdfEncryption {
  PdfStandardEncryption(
    super.pdfDocument, {
    required String userPassword,
    String? ownerPassword,
    int permissions = -4,
  })  : _userPassword = userPassword,
        _ownerPassword = ownerPassword ?? '${userPassword}_driveiq_owner',
        _permissions = permissions;

  final String _userPassword;
  final String _ownerPassword;
  final int _permissions;
  late final Uint8List _encryptionKey;

  static const List<int> _padding = <int>[
    0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41,
    0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08,
    0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80,
    0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
  ];

  @override
  void prepare() {
    super.prepare();
    final documentId = pdfDocument.documentID;
    final oValue = computeOwnerValue(_ownerPassword, _userPassword);
    _encryptionKey = computeEncryptionKey(
      userPassword: _userPassword,
      oValue: oValue,
      permissions: _permissions,
      documentId: documentId,
    );
    final uValue = computeUserValue(
      encryptionKey: _encryptionKey,
      documentId: documentId,
    );

    params['/Filter'] = const PdfName('/Standard');
    params['/V'] = const PdfNum(2);
    params['/R'] = const PdfNum(3);
    params['/Length'] = const PdfNum(128);
    params['/P'] = PdfNum(_permissions);
    params['/O'] = PdfString(
      oValue,
      format: PdfStringFormat.binary,
      encrypted: false,
    );
    params['/U'] = PdfString(
      uValue,
      format: PdfStringFormat.binary,
      encrypted: false,
    );
  }

  @override
  Uint8List encrypt(Uint8List input, PdfObjectBase object) {
    if (object.objser == objser && object.objgen == objgen) {
      return input;
    }
    final objKey = _computeObjectKey(_encryptionKey, object.objser, object.objgen);
    return rc4(objKey, input);
  }

  static Uint8List _padPassword(String password) {
    final encoded = utf8.encode(password);
    final out = Uint8List(32);
    final copyLen = math.min(encoded.length, 32);
    for (int i = 0; i < copyLen; i++) {
      out[i] = encoded[i];
    }
    for (int i = copyLen; i < 32; i++) {
      out[i] = _padding[i - copyLen];
    }
    return out;
  }

  static Uint8List computeOwnerValue(String ownerPassword, String userPassword) {
    final paddedOwner = _padPassword(ownerPassword);
    var digest = Uint8List.fromList(md5.convert(paddedOwner).bytes);
    for (int i = 0; i < 50; i++) {
      digest = Uint8List.fromList(md5.convert(digest).bytes);
    }
    var result = _padPassword(userPassword);
    result = rc4(digest, result);
    final tempKey = Uint8List(16);
    for (int i = 1; i <= 19; i++) {
      for (int j = 0; j < 16; j++) {
        tempKey[j] = digest[j] ^ i;
      }
      result = rc4(tempKey, result);
    }
    return result;
  }

  static Uint8List computeEncryptionKey({
    required String userPassword,
    required Uint8List oValue,
    required int permissions,
    required Uint8List documentId,
  }) {
    final paddedUser = _padPassword(userPassword);
    final pBytes = Uint8List(4);
    pBytes[0] = permissions & 0xFF;
    pBytes[1] = (permissions >> 8) & 0xFF;
    pBytes[2] = (permissions >> 16) & 0xFF;
    pBytes[3] = (permissions >> 24) & 0xFF;

    final buffer = <int>[
      ...paddedUser,
      ...oValue,
      ...pBytes,
      ...documentId,
    ];

    var digest = Uint8List.fromList(md5.convert(buffer).bytes);
    for (int i = 0; i < 50; i++) {
      digest = Uint8List.fromList(md5.convert(digest.sublist(0, 16)).bytes);
    }
    return Uint8List.fromList(digest.sublist(0, 16));
  }

  static Uint8List computeUserValue({
    required Uint8List encryptionKey,
    required Uint8List documentId,
  }) {
    final buffer = <int>[
      ..._padding,
      ...documentId,
    ];
    var hash = Uint8List.fromList(md5.convert(buffer).bytes);
    hash = rc4(encryptionKey, hash);
    final tempKey = Uint8List(16);
    for (int i = 1; i <= 19; i++) {
      for (int j = 0; j < 16; j++) {
        tempKey[j] = encryptionKey[j] ^ i;
      }
      hash = rc4(tempKey, hash);
    }

    final rnd = math.Random.secure();
    final out = Uint8List(32);
    for (int i = 0; i < 16; i++) {
      out[i] = hash[i];
      out[16 + i] = rnd.nextInt(256);
    }
    return out;
  }

  static Uint8List _computeObjectKey(Uint8List baseKey, int objSer, int objGen) {
    final input = Uint8List(baseKey.length + 5);
    input.setRange(0, baseKey.length, baseKey);
    input[baseKey.length] = objSer & 0xFF;
    input[baseKey.length + 1] = (objSer >> 8) & 0xFF;
    input[baseKey.length + 2] = (objSer >> 16) & 0xFF;
    input[baseKey.length + 3] = objGen & 0xFF;
    input[baseKey.length + 4] = (objGen >> 8) & 0xFF;

    final digest = md5.convert(input).bytes;
    final keyLen = math.min(baseKey.length + 5, 16);
    return Uint8List.fromList(digest.sublist(0, keyLen));
  }

  static Uint8List rc4(Uint8List key, Uint8List data) {
    final s = List<int>.generate(256, (i) => i);
    int j = 0;
    for (int i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xFF;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
    }

    final out = Uint8List(data.length);
    int i = 0;
    j = 0;
    for (int k = 0; k < data.length; k++) {
      i = (i + 1) & 0xFF;
      j = (j + s[i]) & 0xFF;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
      final keyByte = s[(s[i] + s[j]) & 0xFF];
      out[k] = data[k] ^ keyByte;
    }
    return out;
  }
}

/// Helper to cryptographically verify whether a candidate password unlocks an
/// encrypted PDF generated with Standard Security Handler R=3.
class PdfEncryptionHelper {
  static bool verifyPdfPassword(Uint8List pdfBytes, String candidatePassword) {
    try {
      final raw = latin1.decode(pdfBytes, allowInvalid: true);

      final oHexMatch = RegExp(r'/O\s*<([0-9a-fA-F]+)>').firstMatch(raw);
      final uHexMatch = RegExp(r'/U\s*<([0-9a-fA-F]+)>').firstMatch(raw);
      final pMatch = RegExp(r'/P\s+(-?\d+)').firstMatch(raw);
      final idMatch = RegExp(r'/ID\s*\[\s*<([0-9a-fA-F]+)>').firstMatch(raw);

      if (oHexMatch == null ||
          uHexMatch == null ||
          pMatch == null ||
          idMatch == null) {
        return false;
      }

      final oBytes = _hexToBytes(oHexMatch.group(1)!);
      final uBytes = _hexToBytes(uHexMatch.group(1)!);
      final permissions = int.parse(pMatch.group(1)!);
      final docId = _hexToBytes(idMatch.group(1)!);

      if (oBytes.length < 32 || uBytes.length < 32) {
        return false;
      }

      final key = PdfStandardEncryption.computeEncryptionKey(
        userPassword: candidatePassword,
        oValue: oBytes.sublist(0, 32),
        permissions: permissions,
        documentId: docId,
      );

      final computedU = PdfStandardEncryption.computeUserValue(
        encryptionKey: key,
        documentId: docId,
      );

      for (int i = 0; i < 16; i++) {
        if (computedU[i] != uBytes[i]) {
          return false;
        }
      }
      return true;
    } catch (e) {
      debugPrint('PDF password verification error: $e');
      return false;
    }
  }

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.trim();
    final out = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

class PasswordVerificationResult {
  final bool isValid;
  final String? errorMessage;

  const PasswordVerificationResult({
    required this.isValid,
    this.errorMessage,
  });
}

/// Manages secure storage & verification of the user's email password
/// used to encrypt and unlock exported DriveIQ PDF backups.
class UserPdfPasswordService {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static String _pwKey(String uid) => 'driveiq_pdf_pw_$uid';
  static String _hashKey(String uid) => 'driveiq_pdf_hash_$uid';
  static String _saltKey(String uid) => 'driveiq_pdf_salt_$uid';

  static Future<void> saveEmailPasswordForUser({
    required String uid,
    required String password,
  }) async {
    if (uid.isEmpty || password.isEmpty) return;
    final rnd = math.Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    final saltHex = saltBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final digest = sha256.convert(utf8.encode('$saltHex:$password')).toString();

    await _secureStorage.write(key: _pwKey(uid), value: password);
    await _secureStorage.write(key: _saltKey(uid), value: saltHex);
    await _secureStorage.write(key: _hashKey(uid), value: digest);
  }

  static Future<String?> getStoredEmailPassword(String uid) async {
    if (uid.isEmpty) return null;
    try {
      return await _secureStorage.read(key: _pwKey(uid));
    } catch (e) {
      debugPrint('Secure storage read error: $e');
      return null;
    }
  }

  static Future<bool> _matchesStoredHash(String uid, String candidate) async {
    try {
      final salt = await _secureStorage.read(key: _saltKey(uid));
      final storedHash = await _secureStorage.read(key: _hashKey(uid));
      if (salt == null || storedHash == null) return false;
      final candidateHash = sha256.convert(utf8.encode('$salt:$candidate')).toString();
      return candidateHash == storedHash;
    } catch (_) {
      return false;
    }
  }

  static bool hasEmailPasswordProvider(User? user) {
    if (user == null) return false;
    return user.providerData.any((info) => info.providerId == 'password');
  }

  /// Verifies the user's entered email password against Firebase Auth (when online)
  /// and against the stored salted hash / encrypted PDF cryptographic header.
  static Future<PasswordVerificationResult> verifyEmailPassword({
    required User? user,
    required String enteredPassword,
    Uint8List? encryptedPdfBytes,
  }) async {
    final trimmed = enteredPassword;
    if (trimmed.isEmpty) {
      return const PasswordVerificationResult(
        isValid: false,
        errorMessage: 'Please enter your email password.',
      );
    }

    // 1. If encrypted PDF bytes are provided, password MUST match the PDF itself
    if (encryptedPdfBytes != null) {
      final matchesPdf = PdfEncryptionHelper.verifyPdfPassword(
        encryptedPdfBytes,
        trimmed,
      );
      if (!matchesPdf) {
        return const PasswordVerificationResult(
          isValid: false,
          errorMessage: 'Incorrect email password! The PDF could not be unlocked.',
        );
      }
    }

    // 2. If signed in with Email/Password on Firebase, also verify with Firebase Auth
    if (user != null && user.email != null && hasEmailPasswordProvider(user)) {
      try {
        final credential = EmailAuthProvider.credential(
          email: user.email!,
          password: trimmed,
        );
        await user.reauthenticateWithCredential(credential);
        await saveEmailPasswordForUser(uid: user.uid, password: trimmed);
        return const PasswordVerificationResult(isValid: true);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'wrong-password' ||
            e.code == 'invalid-credential' ||
            e.code == 'invalid-login-credentials') {
          return const PasswordVerificationResult(
            isValid: false,
            errorMessage: 'Incorrect email password! Please enter your account password.',
          );
        }
        // Network or transient error: fall back to stored salted hash or PDF check
        if (await _matchesStoredHash(user.uid, trimmed)) {
          return const PasswordVerificationResult(isValid: true);
        }
        if (encryptedPdfBytes != null &&
            PdfEncryptionHelper.verifyPdfPassword(encryptedPdfBytes, trimmed)) {
          return const PasswordVerificationResult(isValid: true);
        }
        return PasswordVerificationResult(
          isValid: false,
          errorMessage: e.message ?? 'Could not verify email password.',
        );
      } catch (_) {
        // Offline / test environment fallback
      }
    }

    if (user != null && await _matchesStoredHash(user.uid, trimmed)) {
      return const PasswordVerificationResult(isValid: true);
    }

    if (encryptedPdfBytes != null &&
        PdfEncryptionHelper.verifyPdfPassword(encryptedPdfBytes, trimmed)) {
      return const PasswordVerificationResult(isValid: true);
    }

    return const PasswordVerificationResult(
      isValid: false,
      errorMessage: 'Incorrect email password! Please try again.',
    );
  }
}
