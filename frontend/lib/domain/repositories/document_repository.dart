import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../core/network/api_constants.dart';
import '../entities/document_model.dart';
import '../entities/document_requirement_model.dart';
import '../entities/document_version_model.dart';
import '../entities/folder_model.dart';

class DocumentPage {
  final List<DocumentModel> documents;
  final int total;
  final int page;
  final int limit;
  final int totalPages;

  const DocumentPage({
    required this.documents,
    required this.total,
    required this.page,
    required this.limit,
    required this.totalPages,
  });

  factory DocumentPage.fromJson(Map<String, dynamic> json) {
    final pagination = json['pagination'] as Map<String, dynamic>;
    return DocumentPage(
      documents: (json['documents'] as List)
          .map((d) => DocumentModel.fromJson(d as Map<String, dynamic>))
          .toList(),
      total: (pagination['total'] as num).toInt(),
      page: (pagination['page'] as num).toInt(),
      limit: (pagination['limit'] as num).toInt(),
      totalPages: (pagination['totalPages'] as num).toInt(),
    );
  }
}

class PrintQueueItem {
  final int queueId;
  final int documentId;
  final String fileName;
  final String filePath;
  final String? documentType;
  final String status;
  final String? studentName;
  final String? studentLrn;
  final DateTime addedAt;

  const PrintQueueItem({
    required this.queueId,
    required this.documentId,
    required this.fileName,
    required this.filePath,
    this.documentType,
    required this.status,
    this.studentName,
    this.studentLrn,
    required this.addedAt,
  });

  factory PrintQueueItem.fromJson(Map<String, dynamic> json) {
    return PrintQueueItem(
      queueId: (json['queue_id'] as num?)?.toInt() ?? 0,
      documentId: (json['document_id'] as num?)?.toInt() ?? 0,
      fileName: json['file_name']?.toString() ?? '',
      filePath: json['file_path']?.toString() ?? '',
      documentType: json['document_type']?.toString(),
      status: json['status']?.toString() ?? 'Pending',
      studentName: json['student_name']?.toString(),
      studentLrn: json['student_lrn']?.toString(),
      addedAt: json['added_at'] != null
          ? (DateTime.tryParse(json['added_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class PrintHistoryItem {
  final int id;
  final int documentId;
  final String documentName;
  final String studentName;
  final String? studentLrn;
  final String? fileName;
  final String? documentType;
  final DateTime printedAt;

  const PrintHistoryItem({
    required this.id,
    required this.documentId,
    required this.documentName,
    required this.studentName,
    this.studentLrn,
    this.fileName,
    this.documentType,
    required this.printedAt,
  });

  factory PrintHistoryItem.fromJson(Map<String, dynamic> json) {
    return PrintHistoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      documentId: (json['document_id'] as num?)?.toInt() ?? 0,
      documentName: json['document_name']?.toString() ?? 'Document',
      studentName: json['student_name']?.toString() ?? 'Unknown',
      studentLrn: json['student_lrn']?.toString(),
      fileName: json['file_name']?.toString(),
      documentType: json['document_type']?.toString(),
      printedAt: json['printed_at'] != null
          ? (DateTime.tryParse(json['printed_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class TrashDocumentModel {
  final int id;
  final int? studentId;
  final String fileName;
  final String? documentType;
  final String status;
  final DateTime createdAt;
  final String? studentLrn;
  final String? studentName;
  final String deletedAt;
  final int daysRemaining;
  final String filePath;

  const TrashDocumentModel({
    required this.id,
    this.studentId,
    required this.fileName,
    this.documentType,
    required this.status,
    required this.createdAt,
    this.studentLrn,
    this.studentName,
    required this.deletedAt,
    required this.daysRemaining,
    required this.filePath,
  });

  factory TrashDocumentModel.fromJson(Map<String, dynamic> json) {
    return TrashDocumentModel(
      id: json['id'] as int,
      studentId: json['studentId'] as int?,
      fileName: json['fileName'] as String? ?? '',
      documentType: json['documentType'] as String?,
      status: json['status'] as String? ?? 'Completed',
      createdAt: DateTime.parse(json['createdAt'] as String),
      studentLrn: json['studentLrn'] as String?,
      studentName: json['studentName'] as String?,
      deletedAt: json['deletedAt'] as String? ?? '',
      daysRemaining: json['daysRemaining'] as int? ?? 30,
      filePath: json['filePath'] as String? ?? '',
    );
  }
}

class RequirementsSettings {
  final List<DocumentRequirementModel> jhs;
  final List<DocumentRequirementModel> shs;
  final List<String> documentTypes;

  RequirementsSettings({
    required this.jhs,
    required this.shs,
    required this.documentTypes,
  });

  factory RequirementsSettings.fromJson(Map<String, dynamic> json) {
    return RequirementsSettings(
      jhs: (json['jhs'] as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList(),
      shs: (json['shs'] as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList(),
      documentTypes: (json['documentTypes'] as List)
          .map((t) => t as String)
          .toList(),
    );
  }
}

class MissingRequirements {
  final String category;
  final int gradeLevel;
  final List<DocumentRequirementModel> missing;
  final List<DocumentRequirementModel> pending;
  final List<DocumentRequirementModel> verified;
  final int totalRequired;
  final int totalVerified;

  MissingRequirements({
    required this.category,
    required this.gradeLevel,
    required this.missing,
    required this.pending,
    required this.verified,
    required this.totalRequired,
    required this.totalVerified,
  });

  factory MissingRequirements.fromJson(Map<String, dynamic> json) {
    return MissingRequirements(
      category: json['category'] as String,
      gradeLevel: json['gradeLevel'] as int,
      missing: (json['missing'] as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList(),
      pending: (json['pending'] as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList(),
      verified: (json['verified'] as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList(),
      totalRequired: json['totalRequired'] as int,
      totalVerified: json['totalVerified'] as int,
    );
  }
}

class DocumentRepository {
  final Dio _dio = ApiConstants.createDio();
  Future<Options> _getAuthOptions() async {
    final token = await ApiConstants.getAuthToken();
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  // Documents
  Future<List<String>> getStatuses() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/documents/statuses', options: options);
      return (response.data as List).map((s) => s as String).toList();
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to fetch statuses.';
      throw Exception(msg);
    }
  }

  Future<Map<String, List<String>>> getDocumentTypes() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/documents/types', options: options);
      final data = response.data as Map<String, dynamic>;
      return {
        'jhs': (data['jhs'] as List? ?? []).map((e) => e.toString()).toList(),
        'shs': (data['shs'] as List? ?? []).map((e) => e.toString()).toList(),
        'general':
            (data['general'] as List? ?? []).map((e) => e.toString()).toList(),
      };
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch document types.';
      throw Exception(msg);
    }
  }

  Future<DocumentPage> getDocuments({
    String search = '',
    int page = 1,
    int limit = 20,
    String status = 'All Statuses',
    String documentType = 'All Types',
    String gradeLevel = '',
    String schoolYear = '',
    int? studentId,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/documents',
        queryParameters: {
          if (search.trim().isNotEmpty) 'search': search.trim(),
          if (status.trim().isNotEmpty && status != 'All Statuses')
            'status': status.trim(),
          if (documentType.trim().isNotEmpty && documentType != 'All Types')
            'documentType': documentType.trim(),
          if (gradeLevel.trim().isNotEmpty) 'gradeLevel': gradeLevel.trim(),
          if (schoolYear.trim().isNotEmpty) 'schoolYear': schoolYear.trim(),
          if (studentId != null) 'studentId': studentId,
          'page': page,
          'limit': limit,
        },
        options: options,
      );
      final data = response.data as Map<String, dynamic>;
      if (((data['documents'] as List?)?.length ?? 0) >= 25) {
        return await ApiConstants.parseInBackground(
          () => DocumentPage.fromJson(data),
        );
      }
      return DocumentPage.fromJson(data);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to fetch documents.';
      throw Exception(msg);
    }
  }

  Future<void> updateDocumentStatus(int id, String status) async {
    try {
      final options = await _getAuthOptions();
      await _dio.patch(
        '/documents/$id/status',
        data: {'status': status},
        options: options,
      );
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to update status.';
      throw Exception(msg);
    }
  }

  Future<void> deleteDocument(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/documents/$id', options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to delete document.';
      throw Exception(msg);
    }
  }

  Future<void> copyDocument(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post('/documents/$id/copy', options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to copy document.';
      throw Exception(msg);
    }
  }


  /// Uploads in-memory bytes (e.g. a converted PDF) as a new document in the
  /// student's folder.
  Future<void> uploadDocumentBytes({
    required int studentId,
    required String documentType,
    int? requirementId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final options = await _getAuthOptions();
      final formData = FormData.fromMap({
        'studentId': studentId,
        'documentType': documentType,
        if (requirementId != null) 'requirementId': requirementId,
        'document': MultipartFile.fromBytes(
          bytes,
          filename: fileName,
          contentType: DioMediaType('application', 'pdf'),
        ),
      });
      await _dio.post('/documents/upload', data: formData, options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to upload document.';
      throw Exception(msg);
    }
  }

  /// Uploads a local file as a new document in the student's folder.
  Future<int> uploadDocumentFile({
    required int studentId,
    required String documentType,
    int? requirementId,
    required String filePath,
    String? customFileName,
    void Function(int, int)? onSendProgress,
  }) async {
    try {
      final options = await _getAuthOptions();
      final rawFileName = filePath.split(RegExp(r'[\\/]')).last;
      final ext = rawFileName.contains('.') ? rawFileName.split('.').last : '';
      final effectiveFileName =
          (customFileName != null && customFileName.trim().isNotEmpty)
              ? customFileName.trim()
              : (ext.isNotEmpty ? '$documentType.$ext' : documentType);

      final formData = FormData.fromMap({
        'studentId': studentId.toString(),
        'documentType': documentType,
        'requirementId': ?requirementId?.toString(),
        'originalFileName': rawFileName,
        'document': await MultipartFile.fromFile(
          filePath,
          filename: effectiveFileName,
        ),
      });

      final response = await _dio.post(
        '/documents/upload',
        data: formData,
        options: options,
        onSendProgress: onSendProgress,
      );
      final id = (response.data is Map && response.data['id'] != null)
          ? (response.data['id'] as num).toInt()
          : 0;
      return id;
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to upload document.';
      throw Exception(msg);
    }
  }

  Future<void> bulkDeleteDocuments(List<int> ids) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-delete',
        data: {'ids': ids},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk delete documents.';
      throw Exception(msg);
    }
  }

  Future<void> bulkUpdateStatus(List<int> ids, String status) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-status',
        data: {'ids': ids, 'status': status},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk update status.';
      throw Exception(msg);
    }
  }

  Future<void> bulkAddToPrintQueue(List<int> ids) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-print',
        data: {'ids': ids},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk add to print queue.';
      throw Exception(msg);
    }
  }

  Future<void> bulkCopyDocuments(List<int> ids) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-copy',
        data: {'ids': ids},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk copy documents.';
      throw Exception(msg);
    }
  }

  Future<List<DocumentModel>> getDocumentsByStudent(int studentId) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/documents/student/$studentId',
        options: options,
      );
      return (response.data as List)
          .map((d) => DocumentModel.fromJson(d as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch student documents.';
      throw Exception(msg);
    }
  }

  // Requirements
  Future<List<DocumentRequirementModel>> getRequirements({
    String? category,
    bool? isEnabled,
    String search = '',
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/requirements',
        queryParameters: {
          if (category != null) 'category': category,
          if (isEnabled != null) 'isEnabled': isEnabled.toString(),
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
        options: options,
      );
      return (response.data as List)
          .map(
            (r) => DocumentRequirementModel.fromJson(r as Map<String, dynamic>),
          )
          .toList();
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch requirements.';
      throw Exception(msg);
    }
  }

  Future<RequirementsSettings> getRequirementsSettings() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/requirements/settings',
        options: options,
      );
      return RequirementsSettings.fromJson(
        response.data as Map<String, dynamic>,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ??
          'Failed to fetch requirements settings.';
      throw Exception(msg);
    }
  }

  Future<MissingRequirements> getMissingRequirements(int studentId) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/requirements/missing/$studentId',
        options: options,
      );
      return MissingRequirements.fromJson(
        response.data as Map<String, dynamic>,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ??
          'Failed to fetch missing requirements.';
      throw Exception(msg);
    }
  }

  Future<void> createRequirement(DocumentRequirementModel requirement) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/requirements',
        data: requirement.toJson(),
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to create requirement.';
      throw Exception(msg);
    }
  }

  Future<void> updateRequirement(DocumentRequirementModel requirement) async {
    try {
      final options = await _getAuthOptions();
      await _dio.put(
        '/requirements/${requirement.id}',
        data: requirement.toJson(),
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to update requirement.';
      throw Exception(msg);
    }
  }

  Future<void> deleteRequirement(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/requirements/$id', options: options);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to delete requirement.';
      throw Exception(msg);
    }
  }

  Future<void> bulkUpdateRequirements(
    List<Map<String, dynamic>> requirements,
  ) async {
    try {
      final options = await _getAuthOptions();
      await _dio.put(
        '/requirements/bulk',
        data: {'requirements': requirements},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk update requirements.';
      throw Exception(msg);
    }
  }

  // Folders
  Future<List<FolderModel>> getFolders({
    int? studentId,
    int? parentId,
    String search = '',
    String? academicYear,
    String? gradeLevel,
    String? section,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/folders',
        queryParameters: {
          if (studentId != null) 'studentId': studentId,
          if (parentId != null) 'parentId': parentId.toString(),
          if (search.trim().isNotEmpty) 'search': search.trim(),
          if (academicYear != null) 'academicYear': academicYear,
          if (gradeLevel != null) 'gradeLevel': gradeLevel,
          if (section != null) 'section': section,
        },
        options: options,
      );
      final rawList = response.data as List;
      if (rawList.length >= 25) {
        return await ApiConstants.parseInBackground(
          () => rawList
              .map((f) => FolderModel.fromJson(f as Map<String, dynamic>))
              .toList(),
        );
      }
      return rawList
          .map((f) => FolderModel.fromJson(f as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to fetch folders.';
      throw Exception(msg);
    }
  }

  Future<FolderModel> getStudentFolder(int studentId) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/folders/student/$studentId',
        options: options,
      );
      return FolderModel.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch student folder.';
      throw Exception(msg);
    }
  }

  Future<int> createFolder({
    required String name,
    int? parentId,
    int? studentId,
    String? category,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.post(
        '/folders',
        data: {
          'name': name,
          if (parentId != null) 'parentId': parentId,
          if (studentId != null) 'studentId': studentId,
          if (category != null) 'category': category,
        },
        options: options,
      );
      return response.data['id'] as int;
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to create folder.';
      throw Exception(msg);
    }
  }

  Future<void> renameFolder(int id, String name) async {
    try {
      final options = await _getAuthOptions();
      await _dio.put('/folders/$id', data: {'name': name}, options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to rename folder.';
      throw Exception(msg);
    }
  }

  Future<void> deleteFolder(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/folders/$id', options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to delete folder.';
      throw Exception(msg);
    }
  }

  Future<void> syncFolders(int studentId) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/folders/sync',
        data: {'studentId': studentId},
        options: options,
      );
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to sync folders.';
      throw Exception(msg);
    }
  }

  // Print Queue
  Future<List<PrintQueueItem>> getPrintQueue() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/documents/print-queue',
        options: options,
      );
      return (response.data as List)
          .map((i) => PrintQueueItem.fromJson(i as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch print queue.';
      throw Exception(msg);
    }
  }

  Future<List<PrintHistoryItem>> getPrintHistory() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/documents/print-history',
        options: options,
      );
      return (response.data as List)
          .map((i) => PrintHistoryItem.fromJson(i as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch print history.';
      throw Exception(msg);
    }
  }

  Future<void> clearPrintHistory() async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete(
        '/documents/print-history/clear',
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to clear print history.';
      throw Exception(msg);
    }
  }

  Future<void> addToPrintQueue(int documentId) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/print-queue',
        data: {'documentId': documentId},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to add to print queue.';
      throw Exception(msg);
    }
  }

  Future<void> removeFromPrintQueue(int queueId) async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/documents/print-queue/$queueId', options: options);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to remove from print queue.';
      throw Exception(msg);
    }
  }

  Future<void> clearPrintQueue() async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/documents/print-queue/clear', options: options);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to clear print queue.';
      throw Exception(msg);
    }
  }

  Future<void> executePrintQueue() async {
    try {
      final options = await _getAuthOptions();
      await _dio.post('/documents/print-queue/print', options: options);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to log print list execution.';
      throw Exception(msg);
    }
  }

  Future<Uint8List> mergePrintQueuePdf({List<int>? documentIds}) async {
    try {
      final options = await _getAuthOptions();
      options.responseType = ResponseType.bytes;
      final res = await _dio.post<List<int>>(
        '/documents/print-queue/merge-pdf',
        data: documentIds != null && documentIds.isNotEmpty
            ? {'documentIds': documentIds}
            : null,
        options: options,
      );
      return Uint8List.fromList(res.data!);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to merge print queue PDF.';
      throw Exception(msg);
    }
  }

  // Recycle Bin / Trash
  Future<List<TrashDocumentModel>> getTrashDocuments() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/documents/trash', options: options);
      return (response.data as List)
          .map((i) => TrashDocumentModel.fromJson(i as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to fetch Recycle Bin.';
      throw Exception(msg);
    }
  }

  Future<void> restoreDocument(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post('/documents/$id/restore', options: options);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to restore document.';
      throw Exception(msg);
    }
  }

  Future<void> bulkRestoreDocuments(List<int> ids) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-restore',
        data: {'ids': ids},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to bulk restore documents.';
      throw Exception(msg);
    }
  }

  Future<void> permanentDeleteDocument(int id) async {
    try {
      final options = await _getAuthOptions();
      await _dio.delete('/documents/$id/permanent', options: options);
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ??
          'Failed to permanently delete document.';
      throw Exception(msg);
    }
  }

  Future<void> bulkPermanentDeleteDocuments(List<int> ids) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/bulk-permanent-delete',
        data: {'ids': ids},
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ??
          'Failed to bulk permanently delete documents.';
      throw Exception(msg);
    }
  }

  Future<List<int>> downloadDocumentBytes(int documentId) async {
    try {
      final options = await _getAuthOptions();
      options.responseType = ResponseType.bytes;
      final response = await _dio.get(
        '/documents/$documentId/view',
        queryParameters: {'download': 'true'},
        options: options,
      );
      return response.data as List<int>;
    } on DioException catch (e) {
      String msg = 'Failed to download document.';
      if (e.response?.data != null) {
        try {
          // If response is bytes, we might need to decode it to string to parse JSON
          if (e.response!.data is List<int>) {
            final str = utf8.decode(e.response!.data as List<int>);
            final json = jsonDecode(str);
            msg = json['message'] ?? msg;
          } else if (e.response!.data is Map) {
            msg = e.response!.data['message'] ?? msg;
          }
        } catch (_) {}
      }
      throw Exception(msg);
    }
  }

  Future<void> sendPickupNotification({
    required String email,
    required String studentName,
    required List<String> documentNames,
    required String pickupDate,
    String? message,
  }) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/documents/print-notify-email',
        data: {
          'email': email,
          'studentName': studentName,
          'documentNames': documentNames,
          'pickupDate': pickupDate,
          'message': message,
        },
        options: options,
      );
    } on DioException catch (e) {
      final msg =
          e.response?.data?['message'] ?? 'Failed to send pickup notification.';
      throw Exception(msg);
    }
  }

  // ── Document Version methods ────────────────────────────────────────────

  /// Returns all versions for a document, newest first.
  Future<List<DocumentVersionModel>> getDocumentVersions(int documentId) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/documents/$documentId/versions',
        options: options,
      );
      return (response.data as List)
          .map((j) => DocumentVersionModel.fromJson(j as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to fetch versions.';
      throw Exception(msg);
    }
  }

  /// Uploads a new version file for an existing document.
  Future<int> uploadDocumentVersion(
    int documentId,
    String filePath, {
    String? customFileName,
    int? studentId,
    String? documentType,
    int? requirementId,
    String? notes,
    void Function(int, int)? onSendProgress,
  }) async {
    try {
      final options = await _getAuthOptions();
      final rawFileName = filePath.split(RegExp(r'[\\/]')).last;
      final effectiveFileName =
          (customFileName != null && customFileName.trim().isNotEmpty)
          ? customFileName.trim()
          : rawFileName;
      final cleanDocType =
          (documentType != null && documentType.trim().isNotEmpty)
          ? documentType.trim()
          : null;
      final cleanNotes = (notes != null && notes.trim().isNotEmpty)
          ? notes.trim()
          : null;

      // Place text metadata BEFORE 'document' so Multer reads them in destination/filename
      final formData = FormData.fromMap({
        'studentId': ?studentId?.toString(),
        'documentType': ?cleanDocType,
        'requirementId': ?requirementId?.toString(),
        'notes': ?cleanNotes,
        'document': await MultipartFile.fromFile(
          filePath,
          filename: effectiveFileName,
        ),
      });
      final response = await _dio.post(
        '/documents/$documentId/upload-version',
        data: formData,
        options: options,
        onSendProgress: onSendProgress,
      );
      return (response.data['version_number'] as num).toInt();
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to upload new version.';
      throw Exception(msg);
    }
  }

  /// Downloads a specific version (or latest if [versionId] is null) to [savePath].
  Future<void> downloadDocumentVersion(
    int documentId,
    String savePath, {
    int? versionId,
    void Function(int, int)? onReceiveProgress,
  }) async {
    try {
      final options = await _getAuthOptions();
      final queryParams = <String, dynamic>{};
      if (versionId != null) queryParams['versionId'] = versionId;
      await _dio.download(
        '/documents/$documentId/download',
        savePath,
        queryParameters: queryParams,
        options: options,
        onReceiveProgress: onReceiveProgress,
      );
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Failed to download version.';
      throw Exception(msg);
    }
  }
}
