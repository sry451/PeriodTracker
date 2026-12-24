import 'package:flutter/services.dart';

const _files = MethodChannel('cn.jingji/documents');
Future<Uint8List?> pickFile(String extension) =>
    _files.invokeMethod<Uint8List>('pick', extension);
Future<void> saveFile({required String fileName, required Uint8List bytes}) =>
    _files.invokeMethod<void>('save', {'name': fileName, 'bytes': bytes});
