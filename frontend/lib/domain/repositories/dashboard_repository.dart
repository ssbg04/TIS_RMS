import 'package:dio/dio.dart';
import '../../core/network/api_constants.dart';
import '../entities/dashboard_models.dart';

class DashboardRepository {
  final Dio _dio = ApiConstants.createDio();
  Future<Options> _getAuthOptions() async {
    final token = await ApiConstants.getAuthToken();
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<DashboardStats> getStats() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/dashboard/stats', options: options);
      return DashboardStats.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to fetch stats.');
    }
  }

  Future<PaginatedActivities> getRecentActivities({
    int page = 1,
    int limit = 10,
    String? dateFrom,
    String? dateTo,
    String? action,
    String? entityTypes, // Comma-separated, e.g. "student,document" for teacher view
    String? search,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/dashboard/recent-activities',
        queryParameters: {
          'page': page,
          'limit': limit,
          if (dateFrom != null && dateFrom.isNotEmpty) 'date_from': dateFrom,
          if (dateTo != null && dateTo.isNotEmpty) 'date_to': dateTo,
          if (action != null && action.isNotEmpty) 'action': action,
          if (entityTypes != null && entityTypes.isNotEmpty)
            'entity_types': entityTypes,
          if (search != null && search.isNotEmpty) 'search': search,
        },
        options: options,
      );
      final data = response.data as Map<String, dynamic>;
      if (((data['activities'] as List?)?.length ?? 0) >= 20) {
        return await ApiConstants.parseInBackground(
          () => PaginatedActivities.fromJson(data),
        );
      }
      return PaginatedActivities.fromJson(data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Failed to fetch activities.',
      );
    }
  }

  Future<DashboardKpis> getKpis() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/dashboard/kpis', options: options);
      return DashboardKpis.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to fetch KPIs.');
    }
  }

  Future<NeedsAttentionData> getNeedsAttention() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/dashboard/needs-attention', options: options);
      final data = response.data as Map<String, dynamic>;
      return await ApiConstants.parseInBackground(
        () => NeedsAttentionData.fromJson(data),
      );
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to fetch Needs Attention data.');
    }
  }
}

