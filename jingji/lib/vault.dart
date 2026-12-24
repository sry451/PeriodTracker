import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cycle.dart';

class Vault {
  static const storage = 'jingji.encrypted.v1';
  final _aes = AesGcm.with256bits();
  late SecretKey _key;
  late List<int> _salt;
  Future<void> erase() async {
    if (!await (await SharedPreferences.getInstance()).remove(storage))
      throw StateError("清除失败");
  }

  Future<String?> stored() async =>
      (await SharedPreferences.getInstance()).getString(storage);
  Future<void> setup(String password, [List<int>? salt]) async {
    final random = Random.secure();
    _salt = salt ?? List.generate(16, (_) => random.nextInt(256));
    _encrypted = true;
    _key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 210000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: _salt);
  }

  bool get requiresPassword => _encrypted;
  bool _encrypted = false;

  Future<String> encode(List<Entry> es) async {
    if (!_encrypted)
      return jsonEncode({
        'version': 2,
        'entries': es.map((e) => e.toJson()).toList(),
      });
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(es.map((e) => e.toJson()).toList())),
      secretKey: _key,
    );
    return jsonEncode({
      'version': 1,
      'salt': base64Encode(_salt),
      'box': base64Encode(box.concatenation()),
    });
  }

  Future<List<Entry>> open(String file, String password) async {
    final j = jsonDecode(file);
    if (j['version'] == 2) {
      _encrypted = false;
      return (j['entries'] as List).map((v) => Entry.fromJson(v)).toList();
    }
    if (j['version'] != 1) throw const FormatException('备份版本不支持');
    await setup(password, base64Decode(j['salt']));
    final box = SecretBox.fromConcatenation(
      base64Decode(j['box']),
      nonceLength: 12,
      macLength: 16,
    );
    final raw = await _aes.decrypt(box, secretKey: _key);
    return (jsonDecode(utf8.decode(raw)) as List)
        .map((v) => Entry.fromJson(v))
        .toList();
  }

  Future<void> save(List<Entry> es) async {
    final value = await encode(es);
    if (!await (await SharedPreferences.getInstance()).setString(
      storage,
      value,
    ))
      throw StateError('保存失败');
  }

  Future<Uint8List> backup(List<Entry> es) async =>
      Uint8List.fromList(utf8.encode(await encode(es)));
}
