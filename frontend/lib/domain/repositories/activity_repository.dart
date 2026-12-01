import 'package:dio/dio.dart';
import '../../core/network/api_constants.dart';
import '../entities/dashboard_models.dart';

/// Repository for paginated user history (admin-only).
class ActivityRepository {
  final Dio _dio = ApiConstants.createDio();
  Future<Options> _getAuthOptions() async {
    final token = await ApiConstants.getAuthToken();
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<PaginatedUserHistory> getUserHistory({
    int page = 1,
    int limit = 20,
    String? dateFrom,
    String? dateTo,
    String? action,
    String? role,
    String? search,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get(
        '/users/history',
        queryParameters: {
          'page': page,
          'limit': limit,
          if (dateFrom != null && dateFrom.isNotEmpty) 'date_from': dateFrom,
          if (dateTo != null && dateTo.isNotEmpty) 'date_to': dateTo,
          if (action != null && action.isNotEmpty) 'action': action,
          if (role != null && role.isNotEmpty) 'role': role,
          if (search != null && search.isNotEmpty) 'search': search,
        },
        options: options,
      );
      final data = response.data as Map<String, dynamic>;
      if (((data['history'] as List?)?.length ?? 0) >= 20) {
        return await ApiConstants.parseInBackground(
          () => PaginatedUserHistory.fromJson(data),
        );
      }
      return PaginatedUserHistory.fromJson(data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Failed to fetch user history.',
      );
    }
  }
}
