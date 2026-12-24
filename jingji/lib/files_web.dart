import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

Future<Uint8List?> pickFile(String extension) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = extension;
  final picked = Completer<web.File?>();
  input.onchange = ((web.Event _) {
    if (!picked.isCompleted) picked.complete(input.files?.item(0));
  }).toJS;
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!picked.isCompleted) picked.complete(null);
    }).toJS,
  );
  input.click();
  final file = await picked.future;
  if (file == null) return null;
  return (await file.arrayBuffer().toDart).toDart.asUint8List();
}

Future<void> saveFile({
  required String fileName,
  required Uint8List bytes,
}) async {
  final blob = web.Blob([bytes.toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  (web.HTMLAnchorElement()
        ..href = url
        ..download = fileName)
      .click();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
