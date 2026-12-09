import 'dart:typed_data';

/// Native no-op stub for browser Blob download.
void triggerWebDownloadBytes(
  Uint8List bytes,
  String fileName, {
  String? mimeType,
}) {}

/// Native no-op stub for opening a URL in a browser tab.
void triggerWebOpenUrl(String url) {}
