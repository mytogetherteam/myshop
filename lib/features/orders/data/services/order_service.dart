import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/network/api_helper.dart';

List<OrderModel> _parseOrders(List<dynamic> jsonList) {
  return jsonList
      .map((json) => OrderModel.fromJson(Map<String, dynamic>.from(json as Map)))
      .toList();
}

/// Maps each UI tab to the backend [OrderStatus] values it should contain.
///
/// The backend `GET /api/shop/orders` filters by `?status=` (a comma-separated
/// `OrderStatus[]`); it has no `tab` param. This mapping is the single source of
/// truth and must stay in sync with `_OrderListTabViewState._onOrderUpdated` so
/// a live socket update lands in the same tab the initial fetch placed it in.
const Map<String, List<String>> kOrderTabStatuses = {
  'NEW': ['PENDING', 'REVISED'],
  'PAYMENT': [
    'PAYMENT_SLIP_REQUESTED',
    'AWAITING_APPROVAL',
    'PAYMENT_VERIFIED',
  ],
  'PREPARING': ['COOKING'],
  'READY_FOR_PICKUP': ['READY_FOR_PICKUP'],
  'DELIVERING': ['ON_THE_WAY'],
  'DELIVERED': ['DELIVERED'],
  'PICKED_UP': ['PICKED_UP'],
  'CANCELED': ['CANCELED'],
};

/// Resolves the backend `status` filter list for a UI tab key.
List<String> _statusesForTab(String tab) {
  final key = tab.toUpperCase() == 'CANCELLED' ? 'CANCELED' : tab.toUpperCase();
  return kOrderTabStatuses[key] ?? const [];
}

class OrderFlowTimes {
  final int pendingWarnMinutes;
  final int pendingCancelMinutes;
  final int paymentWarnMinutes;
  final int paymentCancelMinutes;
  final int approvalWarnMinutes;

  const OrderFlowTimes({
    this.pendingWarnMinutes = 5,
    this.pendingCancelMinutes = 10,
    this.paymentWarnMinutes = 10,
    this.paymentCancelMinutes = 20,
    this.approvalWarnMinutes = 5,
  });

  factory OrderFlowTimes.fromJson(Map<String, dynamic> json) {
    int parsePositive(dynamic v, int fallback) {
      final n = (v is num) ? v.toInt() : int.tryParse(v?.toString() ?? '');
      return (n != null && n > 0) ? n : fallback;
    }

    final pendingCancel = parsePositive(json['pendingCancelMinutes'], 10);
    final pendingWarn = parsePositive(json['pendingWarnMinutes'], 5)
        .clamp(1, pendingCancel > 1 ? pendingCancel - 1 : 1);
    return OrderFlowTimes(
      pendingWarnMinutes: pendingWarn,
      pendingCancelMinutes: pendingCancel,
      paymentWarnMinutes: parsePositive(json['paymentWarnMinutes'], 10),
      paymentCancelMinutes: parsePositive(json['paymentCancelMinutes'], 20),
      approvalWarnMinutes: parsePositive(json['approvalWarnMinutes'], 5),
    );
  }
}

class OrderService {
  static const String _ordersPath = '/api/shop/orders';
  static OrderFlowTimes? _cachedFlowTimes;
  static DateTime? _flowTimesFetchedAt;

  static OrderFlowTimes get cachedFlowTimes =>
      _cachedFlowTimes ?? const OrderFlowTimes();

  Future<OrderFlowTimes> getOrderFlowTimes({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedFlowTimes != null &&
        _flowTimesFetchedAt != null &&
        DateTime.now().difference(_flowTimesFetchedAt!) <
            const Duration(seconds: 60)) {
      return _cachedFlowTimes!;
    }
    try {
      final response = await ApiClient().dio.get('$_ordersPath/flow-times');
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300 &&
          response.data is Map) {
        final body = Map<String, dynamic>.from(response.data as Map);
        if (body['success'] == true && body['data'] is Map) {
          final parsed = OrderFlowTimes.fromJson(
            Map<String, dynamic>.from(body['data'] as Map),
          );
          _cachedFlowTimes = parsed;
          _flowTimesFetchedAt = DateTime.now();
          return parsed;
        }
      }
    } catch (_) {
      // Quietly fall back to cached / default 10m cancel & 5m warn values.
    }
    return cachedFlowTimes;
  }

  Future<OrderListResult?> getOrders({
    String? tab,
    int page = 1,
    int size = 20,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'page': page,
        'size': size,
      };
      if (tab != null) {
        final statuses = _statusesForTab(tab);
        if (statuses.isNotEmpty) {
          queryParams['status'] = statuses.join(',');
        }
      }

      final response = await ApiClient().dio.get(
        _ordersPath,
        queryParameters: queryParams,
      );

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        final Map<String, dynamic> body = Map<String, dynamic>.from(
          response.data as Map,
        );
        if (body['success'] == true && body['data'] != null) {
          final List items = body['data'] is List ? body['data'] as List : [];
          final meta = body['meta'] is Map
              ? Map<String, dynamic>.from(body['meta'] as Map)
              : <String, dynamic>{};
          return OrderListResult(
            orders: _parseOrders(items),
            currentPage: meta['current_page'] as int? ?? page,
            lastPage: meta['last_page'] as int? ?? 1,
            total: meta['total'] as int? ?? items.length,
            perPage: meta['per_page'] as int? ?? size,
          );
        }
      }
    } on DioException catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.getOrders');
    } catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.getOrders');
    }
    return null;
  }

  Future<Map<String, int>?> getOrderTabCounts() async {
    try {
      final response = await ApiClient().dio.get('$_ordersPath/tab-counts');
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        final body = Map<String, dynamic>.from(response.data as Map);
        if (body['success'] == true && body['data'] is Map) {
          final data = Map<String, dynamic>.from(body['data'] as Map);
          return data.map(
            (key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0),
          );
        }
      }
    } catch (_) {
      // Quietly fall back to legacy multi-request count in caller
    }
    return null;
  }

  Future<Map<String, dynamic>?> getMissedRevenueToday() async {
    try {
      final response = await ApiClient().dio.get('$_ordersPath/missed-revenue');
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        final body = Map<String, dynamic>.from(response.data as Map);
        if (body['success'] == true && body['data'] != null) {
          return Map<String, dynamic>.from(body['data'] as Map);
        }
      }
    } catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.getMissedRevenueToday');
    }
    return null;
  }

  Future<OrderModel?> getOrderDetail(String orderId) async {
    try {
      final response = await ApiClient().dio.post(
        '$_ordersPath/$orderId',
        data: {
          'withMenuItem': true,
          'withPayment': true,
          'withDelivery': true,
        },
      );

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        final Map<String, dynamic> body = Map<String, dynamic>.from(
          response.data as Map,
        );
        if (body['success'] == true && body['data'] != null) {
          return OrderModel.fromJson(
            Map<String, dynamic>.from(body['data'] as Map),
          );
        }
      }
    } on DioException catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.getOrderDetail');
    } catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.getOrderDetail');
    }
    return null;
  }

  Future<bool> acknowledgeOrder(String orderId) async {
    try {
      final response = await ApiClient().dio.post('$_ordersPath/$orderId/acknowledge');
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return true;
      }
    } on DioException catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.acknowledgeOrder');
    } catch (e) {
      ApiHelper.handleError(e, context: 'OrderService.acknowledgeOrder');
    }
    return false;
  }

  Future<Map<String, dynamic>> updateStatus(
    String orderId, {
    required String status,
    String? cancelReason,
    String? reviseReason,
    List<int>? unavailableItems,
    String? trackingUrl,
    String? orderDeliveryType,
    double? deliveryFee,
    int? waitingTimeMinutes,
    double? transactionDiscount,
    int? driverId,
    XFile? proofImage,
  }) async {
    try {
      final formData = FormData();
      formData.fields.add(MapEntry('status', status));

      if (cancelReason != null) {
        formData.fields.add(MapEntry('cancelReason', cancelReason));
      }
      if (reviseReason != null) {
        formData.fields.add(MapEntry('reviseReason', reviseReason));
      }
      if (unavailableItems != null && unavailableItems.isNotEmpty) {
        formData.fields.add(
          MapEntry('unavailableItems', unavailableItems.join(',')),
        );
      }
      if (trackingUrl != null) {
        formData.fields.add(MapEntry('trackingUrl', trackingUrl));
      }
      if (orderDeliveryType != null) {
        formData.fields.add(MapEntry('orderDeliveryType', orderDeliveryType));
      }
      if (deliveryFee != null) {
        formData.fields.add(MapEntry('deliveryFee', deliveryFee.toString()));
      }
      if (waitingTimeMinutes != null) {
        formData.fields.add(
          MapEntry('waitingTimeMinutes', waitingTimeMinutes.toString()),
        );
      }
      if (transactionDiscount != null) {
        formData.fields.add(
          MapEntry('transactionDiscount', transactionDiscount.toString()),
        );
      }
      if (driverId != null) {
        formData.fields.add(MapEntry('driverId', driverId.toString()));
      }
      if (proofImage != null) {
        formData.files.add(MapEntry(
          'proofImage',
          MultipartFile.fromBytes(
            await proofImage.readAsBytes(),
            filename: proofImage.name,
          ),
        ));
      }

      final response = await ApiClient().dio.patch(
        '$_ordersPath/$orderId/status',
        data: formData,
      );

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return Map<String, dynamic>.from(response.data as Map);
      }
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        return Map<String, dynamic>.from(e.response!.data as Map);
      }
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.updateStatus',
      );
      return {'success': false, 'details': error.message};
    } catch (e) {
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.updateStatus',
      );
      return {'success': false, 'details': error.message};
    }
    return {'success': false, 'details': 'Failed to connect to server'};
  }

  Future<Map<String, dynamic>> confirmOrder(
    String orderId, {
    required String orderDeliveryType,
    required double deliveryFee,
    required int waitingTimeMinutes,
    double transactionDiscount = 0,
    int? driverId,
  }) {
    return updateStatus(
      orderId,
      status: 'PAYMENT_SLIP_REQUESTED',
      orderDeliveryType: orderDeliveryType,
      deliveryFee: deliveryFee,
      waitingTimeMinutes: waitingTimeMinutes,
      transactionDiscount: transactionDiscount,
      driverId: driverId,
    );
  }

  Future<Map<String, dynamic>> verifyPayment(String orderId) {
    return updateStatus(orderId, status: 'PAYMENT_VERIFIED');
  }

  Future<Map<String, dynamic>> prepareOrder(String orderId, {int? waitingTimeMinutes}) {
    return updateStatus(orderId, status: 'COOKING', waitingTimeMinutes: waitingTimeMinutes);
  }

  Future<Map<String, dynamic>> requestSlip(
    String orderId,
    String reason, {
    required String orderDeliveryType,
    required double deliveryFee,
    required int waitingTimeMinutes,
    double transactionDiscount = 0,
  }) {
    // The backend's status endpoint requires the delivery fields whenever the
    // status is PAYMENT_SLIP_REQUESTED. The order was already confirmed, so we
    // resend its existing values to keep them (and the total) unchanged.
    return updateStatus(
      orderId,
      status: 'PAYMENT_SLIP_REQUESTED',
      reviseReason: reason,
      orderDeliveryType: orderDeliveryType,
      deliveryFee: deliveryFee,
      waitingTimeMinutes: waitingTimeMinutes,
      transactionDiscount: transactionDiscount,
    );
  }

  Future<Map<String, dynamic>> dispatchOrder(
    String orderId, {
    int? driverId,
    String? trackingUrl,
    double? deliveryFee,
    int? waitingTimeMinutes,
  }) {
    return updateStatus(
      orderId,
      status: 'ON_THE_WAY',
      driverId: driverId,
      trackingUrl: trackingUrl,
      deliveryFee: deliveryFee,
      waitingTimeMinutes: waitingTimeMinutes,
    );
  }

  
  Future<Map<String, dynamic>> dispatchWithProvider(
    String orderId, {
    String provider = 'LALAMOVE',
    int? driverId,
    int? scheduleMinutes,
    String? scheduleAt,
    bool? preserveStatus,
  }) async {
    try {
      final response = await ApiClient().dio.post(
        '$_ordersPath/$orderId/dispatch-provider',
        data: {
          'provider': provider,
          if (driverId != null) 'driverId': driverId,
          if (scheduleMinutes != null) 'scheduleMinutes': scheduleMinutes,
          if (scheduleAt != null && scheduleAt.isNotEmpty) 'scheduleAt': scheduleAt,
          if (preserveStatus != null) 'preserveStatus': preserveStatus,
        },
      );
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return Map<String, dynamic>.from(response.data as Map);
      }
      return {'success': false, 'message': 'Failed to dispatch $provider'};
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        return Map<String, dynamic>.from(e.response!.data as Map);
      }
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.dispatchWithProvider',
      );
      return {'success': false, 'message': error.message};
    } catch (e) {
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.dispatchWithProvider',
      );
      return {'success': false, 'message': error.message};
    }
  }

  Future<Map<String, dynamic>> cancelDelivery(String orderId) async {
    try {
      final response = await ApiClient().dio.post(
        '$_ordersPath/$orderId/cancel-delivery',
      );
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return Map<String, dynamic>.from(response.data as Map);
      }
      return {'success': false, 'message': 'Failed to cancel courier search'};
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        return Map<String, dynamic>.from(e.response!.data as Map);
      }
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.cancelDelivery',
      );
      return {'success': false, 'message': error.message};
    } catch (e) {
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.cancelDelivery',
      );
      return {'success': false, 'message': error.message};
    }
  }

  Future<Map<String, dynamic>> addDeliveryTip(
    String orderId,
    int tipAmount,
  ) async {
    try {
      final response = await ApiClient().dio.post(
        '$_ordersPath/$orderId/delivery/tip',
        data: {'tipAmount': tipAmount},
      );
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return Map<String, dynamic>.from(response.data as Map);
      }
      return {'success': false, 'message': 'Failed to add priority tip'};
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        return Map<String, dynamic>.from(e.response!.data as Map);
      }
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.addDeliveryTip',
      );
      return {'success': false, 'message': error.message};
    } catch (e) {
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.addDeliveryTip',
      );
      return {'success': false, 'message': error.message};
    }
  }

  Future<List<Map<String, dynamic>>> getDeliveryProviders() async {
    try {
      final response = await ApiClient().dio.get('$_ordersPath/delivery-providers');
      if (response.data is List) {
        return List<Map<String, dynamic>>.from(
          (response.data as List).map((x) => Map<String, dynamic>.from(x as Map)),
        );
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  Future<Map<String, dynamic>> dispatchLalamove(String orderId) async {
    try {
      final response = await ApiClient().dio.post(
        '$_ordersPath/$orderId/dispatch-lalamove',
      );
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return Map<String, dynamic>.from(response.data as Map);
      }
      return {'success': false, 'message': 'Failed to dispatch delivery rider'};
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        return Map<String, dynamic>.from(e.response!.data as Map);
      }
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.dispatchLalamove',
      );
      return {'success': false, 'message': error.message};
    } catch (e) {
      final error = ApiHelper.handleError(
        e,
        context: 'OrderService.dispatchLalamove',
      );
      return {'success': false, 'message': error.message};
    }
  }

  Future<Map<String, dynamic>> cancelOrder(String orderId, String? reason) {
    return updateStatus(
      orderId,
      status: 'CANCELED',
      cancelReason: reason,
    );
  }

  Future<Map<String, dynamic>> completeOrder(
    String orderId, {
    XFile? proofImage,
  }) {
    return updateStatus(
      orderId,
      status: 'DELIVERED',
      proofImage: proofImage,
    );
  }

  Future<Map<String, dynamic>> markReadyForPickup(
    String orderId, {
    int? waitingTimeMinutes,
  }) {
    return updateStatus(
      orderId,
      status: 'READY_FOR_PICKUP',
      waitingTimeMinutes: waitingTimeMinutes,
    );
  }

  Future<Map<String, dynamic>> confirmPickup(String orderId) {
    return updateStatus(orderId, status: 'PICKED_UP');
  }

  Future<Map<String, dynamic>> reviseOrder(
    String orderId, {
    required String reviseReason,
    required List<int> unavailableItems,
  }) {
    return updateStatus(
      orderId,
      status: 'REVISED',
      reviseReason: reviseReason,
      unavailableItems: unavailableItems,
    );
  }

  /// @deprecated Use [updateStatus] with status CANCELED.
  Future<bool> updateOrderStatus(String orderId, String status) async {
    final result = await updateStatus(orderId, status: status);
    return result['success'] == true;
  }

  /// Translate customer kitchen note or item instructions between Myanmar and Thai
  Future<Map<String, dynamic>> translateKitchenNote(
    String text, {
    int? orderId,
  }) async {
    final raw = text.trim();
    if (raw.isEmpty) {
      return {'success': true, 'translated': '', 'sourceLang': 'en', 'targetLang': 'th'};
    }
    try {
      final res = await ApiClient().dio.post(
        '/translate-note',
        data: {'text': raw, if (orderId != null) 'orderId': orderId},
      );
      if (res.data is Map) {
        final body = Map<String, dynamic>.from(res.data as Map);
        if (body['data'] is Map) {
          return Map<String, dynamic>.from(body['data'] as Map);
        }
        return body;
      }
      return {'success': true, 'translated': raw, 'sourceLang': 'en', 'targetLang': 'th'};
    } catch (_) {
      return {'success': false, 'translated': raw, 'sourceLang': 'en', 'targetLang': 'th'};
    }
  }
}
