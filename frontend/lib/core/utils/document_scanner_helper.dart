import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Launches the native document scanner camera on Android (MLKit) and iOS (VisionKit).
///
/// Returns an empty list on unsupported platforms or when the user cancels.
Future<List<String>> scanDocumentsWithCamera({
  int maxPages = 1,
  bool isGalleryImportAllowed = false,
}) async {
  if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
    return const [];
  }

  try {
    final pictures = await CunningDocumentScanner.getPictures(
      noOfPages: maxPages,
      isGalleryImportAllowed: isGalleryImportAllowed,
    );
    return pictures ?? const [];
  } on PlatformException catch (e) {
    final msg = e.message?.toLowerCase() ?? '';
    final code = e.code.toLowerCase();
    final details = e.details?.toString().toLowerCase() ?? '';
    if (msg.contains('cancel') ||
        code.contains('cancel') ||
        details.contains('cancel')) {
      return const [];
    }
    rethrow;
  } catch (e) {
    final str = e.toString().toLowerCase();
    if (str.contains('cancel')) {
      return const [];
    }
    rethrow;
  }
}
