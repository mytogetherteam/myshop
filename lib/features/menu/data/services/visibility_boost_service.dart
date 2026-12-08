import 'package:dio/dio.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/network/api_helper.dart';

import '../models/visibility_boost.dart';

class VisibilityBoostService {
  static const String _path = '/api/shop/shop-profile/boost';

  final Dio _dio = ApiClient().dio;

  Future<VisibilityBoost> getStatus() async {
    try {
      final response = await _dio.get(_path);
      return _read(response.data);
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'VisibilityBoostService.getStatus');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'VisibilityBoostService.getStatus');
    }
  }

  Future<VisibilityBoost> start() async {
    try {
      final response = await _dio.post(_path);
      return _read(response.data);
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'VisibilityBoostService.start');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'VisibilityBoostService.start');
    }
  }

  VisibilityBoost _read(dynamic body) {
    if (body is Map && body['success'] == true && body['data'] is Map) {
      return VisibilityBoost.fromJson(
        Map<String, dynamic>.from(body['data'] as Map),
      );
    }
    throw ApiException(message: 'Could not read the boost status.');
  }
}
