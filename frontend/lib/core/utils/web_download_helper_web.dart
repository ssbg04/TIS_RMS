import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Triggers a browser file download from in-memory bytes via Blob URL.
void triggerWebDownloadBytes(
  Uint8List bytes,
  String fileName, {
  String? mimeType,
}) {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType ?? 'application/octet-stream'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  Future.delayed(const Duration(seconds: 5), () {
    web.URL.revokeObjectURL(url);
  });
}

/// Opens [url] in a new browser tab as a fallback download mechanism.
void triggerWebOpenUrl(String url) {
  web.window.open(url, '_blank');
}
