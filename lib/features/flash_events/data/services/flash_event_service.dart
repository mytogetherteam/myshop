import 'package:dio/dio.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/network/api_helper.dart';

import '../models/flash_event_model.dart';

class FlashEventService {
  static const String _path = '/api/shop/flash-events';

  final Dio _dio = ApiClient().dio;

  Future<FlashEventPage> list({
    required ShopFlashKind kind,
    int page = 1,
    int size = 20,
    String? search,
    String? status,
  }) async {
    try {
      final response = await _dio.get(
        _path,
        queryParameters: {
          'page': page,
          'size': size,
          'type': kind == ShopFlashKind.drop ? 'DROP' : 'DEAL',
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          if (status != null) 'status': status,
        },
      );
      final body = response.data;
      if (body is Map && body['success'] == true) {
        final raw = body['data'];
        final items = raw is List
            ? raw
                .whereType<Map>()
                .map(
                  (row) => FlashEventSummary.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList()
            : <FlashEventSummary>[];
        final meta = body['meta'];
        final lastPage = meta is Map
            ? int.tryParse(meta['last_page']?.toString() ?? '') ?? page
            : page;
        return FlashEventPage(
          items: items,
          page: page,
          hasMore: page < lastPage,
        );
      }
      throw ApiException(message: 'Could not load flash events.');
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.list');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.list');
    }
  }

  Future<FlashEventDetail> getOne(int id) async {
    try {
      final response = await _dio.get('$_path/$id');
      final body = response.data;
      if (body is Map && body['success'] == true && body['data'] is Map) {
        return FlashEventDetail.fromJson(
          Map<String, dynamic>.from(body['data'] as Map),
        );
      }
      throw ApiException(message: 'Could not load this flash event.');
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.getOne');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.getOne');
    }
  }

  Future<FlashEventDetail> save({
    int? id,
    required ShopFlashKind kind,
    required String name,
    required String description,
    required DateTime startTime,
    required DateTime endTime,
    required bool active,
    required List<Map<String, dynamic>> items,
  }) async {
    final payload = {
      'name': name,
      'description': description,
      if (id == null) 'type': kind == ShopFlashKind.drop ? 'DROP' : 'DEAL',
      'startTime': startTime.toUtc().toIso8601String(),
      'endTime': endTime.toUtc().toIso8601String(),
      'status': active ? 'ACTIVE' : 'INACTIVE',
      'items': items,
    };
    try {
      final response = id == null
          ? await _dio.post(_path, data: payload)
          : await _dio.put('$_path/$id', data: payload);
      final body = response.data;
      if (body is Map && body['success'] == true && body['data'] is Map) {
        return FlashEventDetail.fromJson(
          Map<String, dynamic>.from(body['data'] as Map),
        );
      }
      throw ApiException(message: 'Could not save this flash event.');
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.save');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.save');
    }
  }

  Future<void> delete(int id) async {
    try {
      final response = await _dio.delete('$_path/$id');
      final body = response.data;
      if (body is Map && body['success'] == true) return;
      throw ApiException(message: 'Could not delete this flash event.');
    } on DioException catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.delete');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiHelper.handleError(e, context: 'FlashEventService.delete');
    }
  }
}
