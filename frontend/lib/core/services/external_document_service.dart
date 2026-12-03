import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:open_filex/open_filex.dart';

import '../../domain/entities/document_model.dart';
import '../../ui/screens/documents/widgets/upload_version_modal.dart';
import '../../ui/shared/dialogs/error_dialog.dart';
import '../constants/app_colors.dart';
import '../network/api_constants.dart';
import '../utils/download_service.dart';

/// Shared helper to download a temporary copy of a document and launch it
/// either with the OS "Open With" picker or the default editor/viewer.
class ExternalDocumentService {
  ExternalDocumentService._();

  static Future<File> _downloadTempCopy(DocumentModel document) async {
    final token = await const FlutterSecureStorage().read(key: 'jwt_token');
    if (token == null || token.isEmpty) {
      throw Exception('Session expired. Please sign in again.');
    }
    final tempDir = await DownloadService.getDocumentTempDirectory();
    final safeName = document.fileName.replaceAll(
      RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
      '_',
    );
    final filePath =
        '${tempDir.path}${Platform.pathSeparator}${document.id}_$safeName';
    final file = File(filePath);
    if (!await file.exists()) {
      final url = '${ApiConstants.baseUrl}/documents/${document.id}/view?token=$token';
      final dio = ApiConstants.createDio();
      await dio.download(url, filePath);
    }
    return file;
  }

  /// Launches the OS "Open With" chooser on Windows (`openwith.exe` / `rundll32.exe`)
  /// or the platform opener on other OSes.
  static Future<void> openWith(
    BuildContext context, {
    required DocumentModel document,
  }) async {
    try {
      final file = await _downloadTempCopy(document);
      await launchFilePath(file.path, openWith: true);
    } catch (e) {
      if (context.mounted) {
        showErrorDialog(context, 'Open With Failed', e.toString());
      }
    }
  }

  /// Downloads the document, opens it directly in the OS default editor,
  /// and prompts to upload the modified file as a new version.
  static Future<void> editInDefaultApp(
    BuildContext context, {
    required DocumentModel document,
  }) async {
    try {
      final file = await _downloadTempCopy(document);
      await launchFilePath(file.path, openWith: false);

      if (!context.mounted) return;
      final shouldUpload = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.upload_file_rounded, color: AppColors.primaryGreen),
              SizedBox(width: 8),
              Text('Upload Edited Version?', style: TextStyle(fontSize: 16)),
            ],
          ),
          content: const Text(
            'Once you\'re done editing in your default app, you can upload the saved file as a new version. '
            'Do you want to upload your changes now?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Later'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.upload_rounded, size: 16),
              label: const Text('Upload Now'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );

      if (shouldUpload == true && context.mounted) {
        await UploadVersionModal.show(
          context,
          document: document,
          prePickedPath: file.path,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showErrorDialog(context, 'Edit Failed', e.toString());
      }
    }
  }

  static Future<void> launchFilePath(
    String filePath, {
    bool openWith = false,
  }) async {
    if (Platform.isWindows && openWith) {
      try {
        final result = await Process.run(
          'openwith.exe',
          [filePath],
          runInShell: false,
        );
        if (result.exitCode == 0) return;
      } catch (_) {
        // Fall back to shell32 OpenAs_RunDLL below.
      }
      final fallback = await Process.run(
        'rundll32.exe',
        ['shell32.dll,OpenAs_RunDLL', filePath],
        runInShell: false,
      );
      if (fallback.exitCode != 0) {
        throw Exception('Could not open Windows "Open With" dialog.');
      }
      return;
    }

    final result = await OpenFilex.open(filePath);
    if (result.type == ResultType.noAppToOpen) {
      throw Exception(
        'No application installed on your device to open this file.',
      );
    } else if (result.type == ResultType.fileNotFound) {
      throw Exception('File not found: $filePath');
    } else if (result.type == ResultType.permissionDenied) {
      throw Exception('Permission denied to open file.');
    } else if (result.type == ResultType.error) {
      throw Exception(result.message);
    }
  }
}
