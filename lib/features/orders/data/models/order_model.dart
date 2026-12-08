import 'package:my_shop/core/utils/file_url_util.dart';
import 'package:my_shop/core/utils/order_tax.dart';
import 'package:my_shop/core/utils/price_formatter.dart';
import 'package:my_shop/features/coupons/data/coupon_redeem_service.dart';

String? _resolveUrl(dynamic value) => FileUrlUtil.resolve(value);

String _normalizeStatus(String? raw) {
  final s = (raw ?? '').toUpperCase();
  switch (s) {
    case 'PREPARING':
      return 'COOKING';
    case 'CANCELLED':
      return 'CANCELED';
    case 'CONFIRMED':
      return 'PENDING';
    case 'PAYMENT_UPLOADED':
      return 'AWAITING_APPROVAL';
    case 'PICKED_UP':
      return 'PICKED_UP';
    case 'READY_FOR_PICKUP':
      return 'READY_FOR_PICKUP';
    case 'REJECTED':
      return 'CANCELED';
    default:
      return s;
  }
}

class OrderModel {
  final String id;
  final String lastOrderNo;
  final String status;
  final bool ongoing;
  final String? statusLabel;
  final String orderType;
  final String? orderDeliveryType;
  final bool isScheduled;
  final DateTime? scheduledDeliveryTime;
  final double deliveryFee;
  final String displayDeliveryFee;
  final bool isFreeDelivery;
  final bool freeDeliveryActive;
  final String freeDeliverySource;
  final DateTime? freeDeliveryStartsAt;
  final DateTime? freeDeliveryEndsAt;
  final DateTime? globalFreeDeliveryEndsAt;
  final double itemPrice;
  final double taxAmount;
  final String displayTaxAmount;
  final bool taxEnable;
  final double totalAmount;
  final String displayTotalAmount;
  // Applied shop coupon (read-only on the shop side).
  final double discountAmount;
  final String displayDiscountAmount;
  // Shop-entered per-order discount at confirm time (separate from coupons).
  final double transactionDiscount;
  final String displayTransactionDiscount;
  final String? couponName;
  final String? couponCode;
  final OrderShopCouponInfo? shopCoupon;
  final double previousTotalAmount;
  final String displayPreviousTotalAmount;
  final List<OrderItemModel> items;
  final DeliveryAddressModel? deliveryAddress;
  final String? paymentSlipUrl;
  final String? riderName;
  final String? riderPhone;
  final String? vehicleNo;
  final int? driverId;
  final String? trackingUrl;
  final String? proofPhotoUrl;
  final String? lalamoveOrderId;
  final String? lalamoveStatus;
  final double lalamovePriorityFee;
  final DateTime? scheduledDispatchAt;
  final String? scheduledDispatchMode;
  final double? driverLat;
  final double? driverLon;
  final String? riderAvatar;
  final String? paymentMethodName;
  final String? paymentMethodIconUrl;
  final List<OrderReviseItemModel> reviseItems;
  final List<OrderDriverModel> shopDeliveryDrivers;
  final int queueNo;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? paymentChannel;
  final bool isVerified;
  final String? handoverPin;
  final bool isHandoverConfirmed;

  String get effectiveHandoverPin {
    if (handoverPin != null && handoverPin!.trim().isNotEmpty) {
      return handoverPin!.trim();
    }
    final numId = int.tryParse(id) ?? 0;
    final seed = (numId * 7919 + createdAt.millisecondsSinceEpoch % 10000).abs();
    return (1000 + (seed % 9000)).toString();
  }

  bool get isCodPayment => (paymentChannel ?? '').toUpperCase() == 'COD';
  bool get isCompanySlipPayment =>
      !isCodPayment && (paymentChannel ?? '').toUpperCase() == 'COMPANY_SLIP';
  /// True for platform auto-verified payment channels (COMPANY_SLIP via EasySlip or OMISE).
  bool get isOmisePayment =>
      !isCodPayment &&
      ((paymentChannel ?? '').toUpperCase() == 'OMISE' ||
          (paymentChannel ?? '').toUpperCase() == 'COMPANY_SLIP');
  bool get isPaymentVerified => isVerified;
  bool get hasPendingQueuedSchedule =>
      (scheduledDispatchMode ?? '').toUpperCase() == 'QUEUED_AUTO_DISPATCH' &&
      scheduledDispatchAt != null &&
      (lalamoveOrderId == null || lalamoveOrderId!.trim().isEmpty);
  bool get isNativeScheduledLalamove =>
      (scheduledDispatchMode ?? '').toUpperCase() == 'LALAMOVE_NATIVE' &&
      scheduledDispatchAt != null;

  final int shopOwnerId;
  final String shopName;
  final String? shopLogo;
  final String? shopAddress;
  final double? lat;
  final double? lon;
  final String? shopPhone;
  final String customerName;
  final String customerPhone;
  final int? customerId;
  final String? customerEmail;
  final String? customerAvatar;
  final String? customerUsername;
  final String? shopOwnerEmail;
  final String? shopOwnerUsername;
  final String? estimatedDeliveryTime;
  final String? cancelReason;
  final String? reviseReason;
  final String? shopPaymentQrUrl;
  final int waitingTimeMinutes;

  OrderModel({
    required this.id,
    required this.lastOrderNo,
    required this.status,
    this.ongoing = false,
    this.statusLabel,
    this.orderType = 'DELIVERY',
    this.orderDeliveryType,
    this.isScheduled = false,
    this.scheduledDeliveryTime,
    this.deliveryFee = 0.0,
    this.displayDeliveryFee = '',
    this.isFreeDelivery = false,
    this.freeDeliveryActive = false,
    this.freeDeliverySource = 'NONE',
    this.freeDeliveryStartsAt,
    this.freeDeliveryEndsAt,
    this.globalFreeDeliveryEndsAt,
    this.itemPrice = 0.0,
    this.taxAmount = 0.0,
    this.displayTaxAmount = '',
    this.taxEnable = true,
    this.totalAmount = 0.0,
    this.displayTotalAmount = '',
    this.discountAmount = 0.0,
    this.displayDiscountAmount = '',
    this.transactionDiscount = 0.0,
    this.displayTransactionDiscount = '',
    this.couponName,
    this.couponCode,
    this.shopCoupon,
    this.previousTotalAmount = 0.0,
    this.displayPreviousTotalAmount = '',
    required this.items,
    this.deliveryAddress,
    this.paymentSlipUrl,
    this.riderName,
    this.riderPhone,
    this.vehicleNo,
    this.driverId,
    this.trackingUrl,
    this.proofPhotoUrl,
    this.lalamoveOrderId,
    this.lalamoveStatus,
    this.lalamovePriorityFee = 0.0,
    this.scheduledDispatchAt,
    this.scheduledDispatchMode,
    this.handoverPin,
    this.isHandoverConfirmed = false,
    this.driverLat,
    this.driverLon,
    this.riderAvatar,
    this.paymentMethodName,
    this.paymentMethodIconUrl,
    this.reviseItems = const [],
    this.shopDeliveryDrivers = const [],
    this.queueNo = 0,
    required this.createdAt,
    required this.updatedAt,
    this.shopOwnerId = 0,
    this.shopName = '',
    this.shopLogo,
    this.shopAddress,
    this.lat,
    this.lon,
    this.shopPhone,
    this.customerName = 'Customer',
    this.customerPhone = '-',
    this.customerId,
    this.customerEmail,
    this.customerAvatar,
    this.customerUsername,
    this.shopOwnerEmail,
    this.shopOwnerUsername,
    this.estimatedDeliveryTime,
    this.cancelReason,
    this.reviseReason,
    this.shopPaymentQrUrl,
    this.waitingTimeMinutes = 0,
    this.paymentChannel,
    this.isVerified = false,
  });

  /// Whether the customer applied a coupon (discount, BOGO, or gift menu).
  bool get hasAppliedCoupon =>
      shopCoupon != null ||
      (couponName?.trim().isNotEmpty ?? false) ||
      discountAmount > 0;

  /// Legacy alias for delivery tier UI (FAST = prepaid, FLEXIBLE = flexible).
  String get deliveryType {
    if (orderDeliveryType == 'FLEXIBLE') return 'NORMAL';
    if (orderDeliveryType == 'FAST') return 'PREPAID';
    return orderDeliveryType ?? 'PREPAID';
  }

  /// Whether the customer chose delivery vs pickup (`orderType` from API).
  bool get isDeliveryFulfillment =>
      orderType.toUpperCase() == 'DELIVERY';

  bool get isPickupFulfillment {
    final type = orderType.toUpperCase();
    return type == 'PICK_UP' || type == 'PICKUP';
  }

  /// Promo is live for this shop (PENDING), or this order already snapped free.
  bool get hasFreeDeliveryPromo =>
      isFreeDelivery || freeDeliveryActive;

  String? get deliveryCycleNo => vehicleNo;
  String? get deliveryTrackingUrl => trackingUrl;
  bool get isLalamoveDelivery =>
      !isPickupFulfillment &&
      ((lalamoveStatus != null && lalamoveStatus!.trim().isNotEmpty) ||
          (isVerified && (trackingUrl ?? '').toLowerCase().contains('lalamove')));
  String? get customerAddress => deliveryAddress?.streetLine ?? deliveryAddress?.address;

  List<OrderModificationModel> get modifications {
    return reviseItems
        .map(
          (r) => OrderModificationModel(
            id: r.id,
            modificationType: 'REVISED',
            modifiedBy: r.revisedByName ?? 'Shop',
            itemName: r.itemName ?? 'Item #${r.orderItemId}',
            reason: r.reason,
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  OrderModel copyWith({
    String? id,
    String? lastOrderNo,
    String? status,
    bool? ongoing,
    String? statusLabel,
    String? orderType,
    String? orderDeliveryType,
    bool? isScheduled,
    DateTime? scheduledDeliveryTime,
    double? deliveryFee,
    String? displayDeliveryFee,
    bool? isFreeDelivery,
    bool? freeDeliveryActive,
    String? freeDeliverySource,
    DateTime? freeDeliveryStartsAt,
    DateTime? freeDeliveryEndsAt,
    DateTime? globalFreeDeliveryEndsAt,
    double? itemPrice,
    double? taxAmount,
    String? displayTaxAmount,
    bool? taxEnable,
    double? totalAmount,
    String? displayTotalAmount,
    double? discountAmount,
    String? displayDiscountAmount,
    double? transactionDiscount,
    String? displayTransactionDiscount,
    String? couponName,
    String? couponCode,
    OrderShopCouponInfo? shopCoupon,
    double? previousTotalAmount,
    String? displayPreviousTotalAmount,
    List<OrderItemModel>? items,
    DeliveryAddressModel? deliveryAddress,
    String? paymentSlipUrl,
    String? riderName,
    String? riderPhone,
    String? vehicleNo,
    int? driverId,
    String? trackingUrl,
    String? proofPhotoUrl,
    String? lalamoveOrderId,
    String? lalamoveStatus,
    double? lalamovePriorityFee,
    DateTime? scheduledDispatchAt,
    String? scheduledDispatchMode,
    String? handoverPin,
    bool? isHandoverConfirmed,
    double? driverLat,
    double? driverLon,
    String? riderAvatar,
    String? paymentMethodName,
    String? paymentMethodIconUrl,
    List<OrderReviseItemModel>? reviseItems,
    List<OrderDriverModel>? shopDeliveryDrivers,
    int? queueNo,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? paymentChannel,
    bool? isVerified,
    int? shopOwnerId,
    String? shopName,
    String? shopLogo,
    String? shopAddress,
    double? lat,
    double? lon,
    String? shopPhone,
    String? customerName,
    String? customerPhone,
    int? customerId,
    String? customerEmail,
    String? customerAvatar,
    String? customerUsername,
    String? shopOwnerEmail,
    String? shopOwnerUsername,
    String? estimatedDeliveryTime,
    String? cancelReason,
    String? reviseReason,
    String? shopPaymentQrUrl,
    int? waitingTimeMinutes,
  }) {
    return OrderModel(
      id: id ?? this.id,
      lastOrderNo: lastOrderNo ?? this.lastOrderNo,
      status: status ?? this.status,
      ongoing: ongoing ?? this.ongoing,
      statusLabel: statusLabel ?? this.statusLabel,
      orderType: orderType ?? this.orderType,
      orderDeliveryType: orderDeliveryType ?? this.orderDeliveryType,
      isScheduled: isScheduled ?? this.isScheduled,
      scheduledDeliveryTime: scheduledDeliveryTime ?? this.scheduledDeliveryTime,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      displayDeliveryFee: displayDeliveryFee ?? this.displayDeliveryFee,
      isFreeDelivery: isFreeDelivery ?? this.isFreeDelivery,
      freeDeliveryActive: freeDeliveryActive ?? this.freeDeliveryActive,
      freeDeliverySource: freeDeliverySource ?? this.freeDeliverySource,
      freeDeliveryStartsAt: freeDeliveryStartsAt ?? this.freeDeliveryStartsAt,
      freeDeliveryEndsAt: freeDeliveryEndsAt ?? this.freeDeliveryEndsAt,
      globalFreeDeliveryEndsAt: globalFreeDeliveryEndsAt ?? this.globalFreeDeliveryEndsAt,
      itemPrice: itemPrice ?? this.itemPrice,
      taxAmount: taxAmount ?? this.taxAmount,
      displayTaxAmount: displayTaxAmount ?? this.displayTaxAmount,
      taxEnable: taxEnable ?? this.taxEnable,
      totalAmount: totalAmount ?? this.totalAmount,
      displayTotalAmount: displayTotalAmount ?? this.displayTotalAmount,
      discountAmount: discountAmount ?? this.discountAmount,
      displayDiscountAmount: displayDiscountAmount ?? this.displayDiscountAmount,
      transactionDiscount: transactionDiscount ?? this.transactionDiscount,
      displayTransactionDiscount: displayTransactionDiscount ?? this.displayTransactionDiscount,
      couponName: couponName ?? this.couponName,
      couponCode: couponCode ?? this.couponCode,
      shopCoupon: shopCoupon ?? this.shopCoupon,
      previousTotalAmount: previousTotalAmount ?? this.previousTotalAmount,
      displayPreviousTotalAmount: displayPreviousTotalAmount ?? this.displayPreviousTotalAmount,
      items: items ?? this.items,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      paymentSlipUrl: paymentSlipUrl ?? this.paymentSlipUrl,
      riderName: riderName ?? this.riderName,
      riderPhone: riderPhone ?? this.riderPhone,
      vehicleNo: vehicleNo ?? this.vehicleNo,
      driverId: driverId ?? this.driverId,
      trackingUrl: trackingUrl ?? this.trackingUrl,
      proofPhotoUrl: proofPhotoUrl ?? this.proofPhotoUrl,
      lalamoveOrderId: lalamoveOrderId ?? this.lalamoveOrderId,
      lalamoveStatus: lalamoveStatus ?? this.lalamoveStatus,
      lalamovePriorityFee: lalamovePriorityFee ?? this.lalamovePriorityFee,
      scheduledDispatchAt: scheduledDispatchAt ?? this.scheduledDispatchAt,
      scheduledDispatchMode: scheduledDispatchMode ?? this.scheduledDispatchMode,
      handoverPin: handoverPin ?? this.handoverPin,
      isHandoverConfirmed: isHandoverConfirmed ?? this.isHandoverConfirmed,
      driverLat: driverLat ?? this.driverLat,
      driverLon: driverLon ?? this.driverLon,
      riderAvatar: riderAvatar ?? this.riderAvatar,
      paymentMethodName: paymentMethodName ?? this.paymentMethodName,
      paymentMethodIconUrl: paymentMethodIconUrl ?? this.paymentMethodIconUrl,
      reviseItems: reviseItems ?? this.reviseItems,
      shopDeliveryDrivers: shopDeliveryDrivers ?? this.shopDeliveryDrivers,
      queueNo: queueNo ?? this.queueNo,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      paymentChannel: paymentChannel ?? this.paymentChannel,
      isVerified: isVerified ?? this.isVerified,
      shopOwnerId: shopOwnerId ?? this.shopOwnerId,
      shopName: shopName ?? this.shopName,
      shopLogo: shopLogo ?? this.shopLogo,
      shopAddress: shopAddress ?? this.shopAddress,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      shopPhone: shopPhone ?? this.shopPhone,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerId: customerId ?? this.customerId,
      customerEmail: customerEmail ?? this.customerEmail,
      customerAvatar: customerAvatar ?? this.customerAvatar,
      customerUsername: customerUsername ?? this.customerUsername,
      shopOwnerEmail: shopOwnerEmail ?? this.shopOwnerEmail,
      shopOwnerUsername: shopOwnerUsername ?? this.shopOwnerUsername,
      estimatedDeliveryTime: estimatedDeliveryTime ?? this.estimatedDeliveryTime,
      cancelReason: cancelReason ?? this.cancelReason,
      reviseReason: reviseReason ?? this.reviseReason,
      shopPaymentQrUrl: shopPaymentQrUrl ?? this.shopPaymentQrUrl,
      waitingTimeMinutes: waitingTimeMinutes ?? this.waitingTimeMinutes,
    );
  }

  /// Safely merges a potentially partial WebSocket / API update (such as a
  /// 10-second `DRIVER_LOCATION` tick that lacks `lastOrderNo`, `customerName`,
  /// `customerAvatar`, `deliveryAddress`, `handoverPin`, or `items`) into this
  /// order without clobbering existing customer or order metadata.
  OrderModel mergePartial(OrderModel incoming) {
    final incomingLlmStatus = incoming.lalamoveStatus?.toUpperCase();
    final isClearingDriver = incomingLlmStatus == 'ASSIGNING_DRIVER' ||
        incomingLlmStatus == 'CANCELED' ||
        incomingLlmStatus == 'CANCELLED' ||
        incomingLlmStatus == 'REJECTED' ||
        incomingLlmStatus == 'EXPIRED';

    final hasRealIncomingOrderNo = incoming.lastOrderNo.trim().isNotEmpty &&
        incoming.lastOrderNo.trim() != incoming.id.trim();
    final mergedOrderNo = hasRealIncomingOrderNo
        ? incoming.lastOrderNo
        : (lastOrderNo.trim().isNotEmpty ? lastOrderNo : incoming.lastOrderNo);

    final hasRealIncomingCustomer = incoming.customerName.trim().isNotEmpty &&
        incoming.customerName.trim().toLowerCase() != 'customer';
    final mergedCustomerName = hasRealIncomingCustomer
        ? incoming.customerName
        : (customerName.trim().isNotEmpty ? customerName : incoming.customerName);

    final hasRealIncomingPhone = incoming.customerPhone.trim().isNotEmpty &&
        incoming.customerPhone.trim() != '-';
    final mergedCustomerPhone = hasRealIncomingPhone
        ? incoming.customerPhone
        : (customerPhone.trim().isNotEmpty ? customerPhone : incoming.customerPhone);

    return OrderModel(
      id: incoming.id.isNotEmpty ? incoming.id : id,
      lastOrderNo: mergedOrderNo,
      status: incoming.status.isNotEmpty ? incoming.status : status,
      ongoing: incoming.ongoing,
      statusLabel: (incoming.statusLabel != null && incoming.statusLabel!.isNotEmpty)
          ? incoming.statusLabel
          : statusLabel,
      orderType: incoming.orderType.isNotEmpty ? incoming.orderType : orderType,
      orderDeliveryType: incoming.orderDeliveryType ?? orderDeliveryType,
      isScheduled: incoming.isScheduled || isScheduled,
      scheduledDeliveryTime: incoming.scheduledDeliveryTime ?? scheduledDeliveryTime,
      deliveryFee: incoming.deliveryFee > 0 ? incoming.deliveryFee : deliveryFee,
      displayDeliveryFee: incoming.displayDeliveryFee.isNotEmpty
          ? incoming.displayDeliveryFee
          : displayDeliveryFee,
      isFreeDelivery: incoming.isFreeDelivery || isFreeDelivery,
      freeDeliveryActive: incoming.freeDeliveryActive || freeDeliveryActive,
      freeDeliverySource: incoming.freeDeliverySource != 'NONE'
          ? incoming.freeDeliverySource
          : freeDeliverySource,
      freeDeliveryStartsAt: incoming.freeDeliveryStartsAt ?? freeDeliveryStartsAt,
      freeDeliveryEndsAt: incoming.freeDeliveryEndsAt ?? freeDeliveryEndsAt,
      globalFreeDeliveryEndsAt:
          incoming.globalFreeDeliveryEndsAt ?? globalFreeDeliveryEndsAt,
      itemPrice: incoming.itemPrice > 0 ? incoming.itemPrice : itemPrice,
      taxAmount: incoming.taxAmount > 0 ? incoming.taxAmount : taxAmount,
      displayTaxAmount: incoming.taxAmount > 0 ? incoming.displayTaxAmount : displayTaxAmount,
      taxEnable: incoming.taxEnable || taxEnable,
      totalAmount: incoming.totalAmount > 0 ? incoming.totalAmount : totalAmount,
      displayTotalAmount:
          incoming.totalAmount > 0 ? incoming.displayTotalAmount : displayTotalAmount,
      discountAmount:
          incoming.discountAmount > 0 ? incoming.discountAmount : discountAmount,
      displayDiscountAmount: incoming.displayDiscountAmount.isNotEmpty
          ? incoming.displayDiscountAmount
          : displayDiscountAmount,
      transactionDiscount: incoming.transactionDiscount > 0
          ? incoming.transactionDiscount
          : transactionDiscount,
      displayTransactionDiscount: incoming.displayTransactionDiscount.isNotEmpty
          ? incoming.displayTransactionDiscount
          : displayTransactionDiscount,
      couponName: incoming.couponName ?? couponName,
      couponCode: incoming.couponCode ?? couponCode,
      shopCoupon: incoming.shopCoupon ?? shopCoupon,
      previousTotalAmount: incoming.previousTotalAmount > 0
          ? incoming.previousTotalAmount
          : previousTotalAmount,
      displayPreviousTotalAmount: incoming.displayPreviousTotalAmount.isNotEmpty
          ? incoming.displayPreviousTotalAmount
          : displayPreviousTotalAmount,
      items: incoming.items.isNotEmpty ? incoming.items : items,
      deliveryAddress: incoming.deliveryAddress ?? deliveryAddress,
      paymentSlipUrl: incoming.paymentSlipUrl ?? paymentSlipUrl,
      riderName: isClearingDriver ? null : (incoming.riderName ?? riderName),
      riderPhone: isClearingDriver ? null : (incoming.riderPhone ?? riderPhone),
      vehicleNo: isClearingDriver ? null : (incoming.vehicleNo ?? vehicleNo),
      driverId: isClearingDriver ? null : (incoming.driverId ?? driverId),
      trackingUrl: (incoming.trackingUrl != null && incoming.trackingUrl!.trim().isNotEmpty)
          ? incoming.trackingUrl
          : trackingUrl,
      proofPhotoUrl: incoming.proofPhotoUrl ?? proofPhotoUrl,
      lalamoveOrderId: (incoming.lalamoveOrderId != null &&
              incoming.lalamoveOrderId!.trim().isNotEmpty)
          ? incoming.lalamoveOrderId
          : lalamoveOrderId,
      lalamoveStatus: (incoming.lalamoveStatus != null &&
              incoming.lalamoveStatus!.trim().isNotEmpty)
          ? incoming.lalamoveStatus
          : lalamoveStatus,
      lalamovePriorityFee: incoming.lalamovePriorityFee > 0
          ? incoming.lalamovePriorityFee
          : lalamovePriorityFee,
      scheduledDispatchAt: (isClearingDriver ||
              incoming.status == 'ON_THE_WAY' ||
              incoming.status == 'DELIVERED' ||
              incoming.status == 'CANCELED')
          ? null
          : (incoming.scheduledDispatchAt ?? scheduledDispatchAt),
      scheduledDispatchMode: (isClearingDriver ||
              incoming.status == 'ON_THE_WAY' ||
              incoming.status == 'DELIVERED' ||
              incoming.status == 'CANCELED')
          ? null
          : ((incoming.scheduledDispatchMode != null &&
                  incoming.scheduledDispatchMode!.trim().isNotEmpty)
              ? incoming.scheduledDispatchMode
              : scheduledDispatchMode),
      handoverPin: (incoming.handoverPin != null && incoming.handoverPin!.trim().isNotEmpty)
          ? incoming.handoverPin
          : handoverPin,
      isHandoverConfirmed: incoming.isHandoverConfirmed || isHandoverConfirmed,
      driverLat: isClearingDriver ? null : (incoming.driverLat ?? driverLat),
      driverLon: isClearingDriver ? null : (incoming.driverLon ?? driverLon),
      riderAvatar: isClearingDriver ? null : (incoming.riderAvatar ?? riderAvatar),
      paymentMethodName: incoming.paymentMethodName ?? paymentMethodName,
      paymentMethodIconUrl: incoming.paymentMethodIconUrl ?? paymentMethodIconUrl,
      reviseItems: incoming.reviseItems.isNotEmpty ? incoming.reviseItems : reviseItems,
      shopDeliveryDrivers: incoming.shopDeliveryDrivers.isNotEmpty
          ? incoming.shopDeliveryDrivers
          : shopDeliveryDrivers,
      queueNo: incoming.queueNo > 0 ? incoming.queueNo : queueNo,
      createdAt: createdAt,
      updatedAt: incoming.updatedAt,
      paymentChannel: (incoming.paymentChannel != null &&
              incoming.paymentChannel!.trim().isNotEmpty)
          ? incoming.paymentChannel
          : paymentChannel,
      isVerified: incoming.isVerified || isVerified,
      shopOwnerId: incoming.shopOwnerId > 0 ? incoming.shopOwnerId : shopOwnerId,
      shopName: incoming.shopName.trim().isNotEmpty ? incoming.shopName : shopName,
      shopLogo: (incoming.shopLogo != null && incoming.shopLogo!.trim().isNotEmpty)
          ? incoming.shopLogo
          : shopLogo,
      shopAddress: incoming.shopAddress ?? shopAddress,
      lat: incoming.lat ?? lat,
      lon: incoming.lon ?? lon,
      shopPhone: incoming.shopPhone ?? shopPhone,
      customerName: mergedCustomerName,
      customerPhone: mergedCustomerPhone,
      customerId: incoming.customerId ?? customerId,
      customerEmail: incoming.customerEmail ?? customerEmail,
      customerAvatar: (incoming.customerAvatar != null &&
              incoming.customerAvatar!.trim().isNotEmpty)
          ? incoming.customerAvatar
          : customerAvatar,
      customerUsername: incoming.customerUsername ?? customerUsername,
      shopOwnerEmail: incoming.shopOwnerEmail ?? shopOwnerEmail,
      shopOwnerUsername: incoming.shopOwnerUsername ?? shopOwnerUsername,
      estimatedDeliveryTime: incoming.estimatedDeliveryTime ?? estimatedDeliveryTime,
      cancelReason: incoming.cancelReason ?? cancelReason,
      reviseReason: incoming.reviseReason ?? reviseReason,
      shopPaymentQrUrl: incoming.shopPaymentQrUrl ?? shopPaymentQrUrl,
      waitingTimeMinutes: incoming.waitingTimeMinutes > 0
          ? incoming.waitingTimeMinutes
          : waitingTimeMinutes,
    );
  }

  OrderModel mergeFromJson(Map<String, dynamic> json) {
    return mergePartial(OrderModel.fromJson(json));
  }

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    final status = _normalizeStatus(json['status']?.toString());
    final driver = json['driver'] is Map
        ? Map<String, dynamic>.from(json['driver'] as Map)
        : null;

    final user = json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : (json['customer'] is Map
            ? Map<String, dynamic>.from(json['customer'] as Map)
            : null);
    final customerObj = json['customer'] is Map
        ? Map<String, dynamic>.from(json['customer'] as Map)
        : null;

    final orderType = json['orderType']?.toString() ?? 'DELIVERY';
    final isPickup = orderType.toUpperCase() == 'PICK_UP' ||
        orderType.toUpperCase() == 'PICKUP';
    final deliveryFee =
        isPickup ? 0.0 : (json['deliveryFee'] as num?)?.toDouble() ?? 0.0;
    final itemPrice = (json['itemPrice'] as num?)?.toDouble() ??
        (json['items'] is List
            ? (json['items'] as List).fold<double>(
                0,
                (sum, item) =>
                    sum +
                    ((item['price'] as num?)?.toDouble() ?? 0) *
                        ((item['quantity'] as num?)?.toInt() ?? 0),
              )
            : 0.0);
    final taxEnable = _resolveTaxEnable(json, itemPrice);
    final taxAmount = (json['taxAmount'] as num?)?.toDouble() ??
        OrderTax.resolveTaxAmount(itemPrice, taxEnable);
    final totalAmount = (json['totalAmount'] as num?)?.toDouble() ?? 0.0;

    List<OrderReviseItemModel> reviseItemsList = [];
    if (json['reviseItems'] is List) {
      reviseItemsList = (json['reviseItems'] as List)
          .map((e) => OrderReviseItemModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ))
          .toList();
    }

    List<OrderDriverModel> driversList = [];
    if (json['shopDeliveryDrivers'] is List) {
      driversList = (json['shopDeliveryDrivers'] as List)
          .map((e) => OrderDriverModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ))
          .toList();
    }

    DeliveryAddressModel? address;
    if (json['deliveryAddress'] is Map) {
      address = DeliveryAddressModel.fromJson(
        Map<String, dynamic>.from(json['deliveryAddress'] as Map),
      );
    } else if (json['address'] != null) {
      address = DeliveryAddressModel(
        latitude: (json['lat'] as num?)?.toDouble() ?? 0.0,
        longitude: (json['lon'] as num?)?.toDouble() ?? 0.0,
        address: json['address']?.toString() ?? '',
        addressMm: json['addressMm']?.toString(),
        buildingName: json['buildingName']?.toString(),
        floor: json['floor']?.toString(),
        note: json['note']?.toString(),
        noteTranslated: json['noteTranslated']?.toString() ??
            json['note_translated']?.toString() ??
            json['translatedNote']?.toString(),
      );
    }

    final waitingMins = json['waitingTimeMinutes'] as int? ?? 0;

    final shopCoupon = json['shopCoupon'] is Map
        ? Map<String, dynamic>.from(json['shopCoupon'] as Map)
        : null;
    final discountAmount = (json['discountAmount'] as num?)?.toDouble() ??
        (shopCoupon?['discountAmount'] as num?)?.toDouble() ??
        0.0;
    final transactionDiscount =
        (json['transactionDiscount'] as num?)?.toDouble() ?? 0.0;
    final isFreeDelivery = json['isFreeDelivery'] == true;
    final freeDeliveryActive = json['freeDeliveryActive'] == true;
    final freeDeliverySource =
        json['freeDeliverySource']?.toString().toUpperCase() ?? 'NONE';
    final freeDeliveryStartsAt = json['freeDeliveryStartsAt'] != null
        ? DateTime.tryParse(json['freeDeliveryStartsAt'].toString())
        : null;
    final freeDeliveryEndsAt = json['freeDeliveryEndsAt'] != null
        ? DateTime.tryParse(json['freeDeliveryEndsAt'].toString())
        : null;
    final globalFreeDeliveryEndsAt = json['globalFreeDeliveryEndsAt'] != null
        ? DateTime.tryParse(json['globalFreeDeliveryEndsAt'].toString())
        : null;
    final apiDisplayDeliveryFee = json['displayDeliveryFee']?.toString();
    final resolvedDisplayDeliveryFee =
        (isFreeDelivery || freeDeliveryActive ||
                (apiDisplayDeliveryFee?.toUpperCase() == 'FREE'))
            ? 'FREE'
            : (apiDisplayDeliveryFee != null &&
                    apiDisplayDeliveryFee.trim().isNotEmpty
                ? apiDisplayDeliveryFee
                : deliveryFee.toFormattedPrice());

    final shopPaymentMethodMap = json['shopPaymentMethod'] as Map?;
    final paymentMethodMap = shopPaymentMethodMap?['paymentMethod'] as Map? ?? shopPaymentMethodMap;

    return OrderModel(
      id: (json['id'] ?? '').toString(),
      lastOrderNo: json['lastOrderNo']?.toString() ?? json['id']?.toString() ?? '',
      status: status,
      ongoing: json['ongoing'] == true,
      statusLabel: json['statusLabel']?.toString() ?? _statusLabelFor(status),
      orderType: json['orderType']?.toString() ?? 'DELIVERY',
      orderDeliveryType: json['orderDeliveryType']?.toString(),
      isScheduled: json['isScheduled'] == true,
      scheduledDeliveryTime: json['scheduledDeliveryTime'] != null
          ? DateTime.tryParse(json['scheduledDeliveryTime'].toString())
          : null,
      deliveryFee: deliveryFee,
      displayDeliveryFee: resolvedDisplayDeliveryFee,
      isFreeDelivery: isFreeDelivery,
      freeDeliveryActive: freeDeliveryActive,
      freeDeliverySource: freeDeliverySource,
      freeDeliveryStartsAt: freeDeliveryStartsAt,
      freeDeliveryEndsAt: freeDeliveryEndsAt,
      globalFreeDeliveryEndsAt: globalFreeDeliveryEndsAt,
      itemPrice: itemPrice,
      taxAmount: taxAmount,
      taxEnable: taxEnable,
      displayTaxAmount: taxAmount.toFormattedPrice(),
      totalAmount: totalAmount,
      displayTotalAmount: totalAmount.toFormattedPrice(),
      discountAmount: discountAmount,
      displayDiscountAmount:
          discountAmount > 0 ? discountAmount.toFormattedPrice() : '',
      transactionDiscount: transactionDiscount,
      displayTransactionDiscount: transactionDiscount > 0
          ? (json['displayTransactionDiscount']?.toString() ??
                transactionDiscount.toFormattedPrice())
          : '',
      couponName: shopCoupon?['name']?.toString(),
      couponCode: shopCoupon?['code']?.toString(),
      shopCoupon: shopCoupon != null
          ? OrderShopCouponInfo.fromJson(shopCoupon)
          : null,
      previousTotalAmount: (json['previousTotalAmount'] as num?)?.toDouble() ?? 0.0,
      displayPreviousTotalAmount:
          json['displayPreviousTotalAmount']?.toString() ?? '',
      items: (json['items'] as List?)
              ?.map((item) => OrderItemModel.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList() ??
          [],
      deliveryAddress: address,
      paymentSlipUrl: _resolveUrl(json['paymentSlipUrl']),
      riderName: driver?['name']?.toString() ?? json['deliveryRiderName']?.toString() ?? json['driverName']?.toString(),
      riderPhone: driver?['phone']?.toString() ?? json['deliveryPhoneNo']?.toString() ?? json['driverPhone']?.toString(),
      vehicleNo: driver?['vehicleNo']?.toString() ?? json['deliveryCycleNo']?.toString() ?? json['riderVehicleNumber']?.toString() ?? json['driverVehiclePlate']?.toString(),
      driverId: json['driverId'] as int? ?? driver?['id'] as int?,
      trackingUrl: json['trackingUrl']?.toString() ??
          json['deliveryTrackingUrl']?.toString() ??
          json['shareLink']?.toString(),
      proofPhotoUrl: _resolveUrl(json['proofPhotoUrl']),
      lalamoveOrderId: json['lalamoveOrderId']?.toString(),
      lalamoveStatus: json['lalamoveStatus']?.toString(),
      handoverPin: json['handoverPin']?.toString(),
      isHandoverConfirmed: json['isHandoverConfirmed'] == true,
      driverLat: (json['driverLat'] as num?)?.toDouble() ??
          (json['driverLocation'] is Map
              ? (json['driverLocation']['lat'] as num?)?.toDouble()
              : null) ??
          (json['riderLocation'] is Map
              ? (json['riderLocation']['lat'] as num?)?.toDouble()
              : null),
      driverLon: (json['driverLon'] as num?)?.toDouble() ??
          (json['driverLocation'] is Map
              ? (json['driverLocation']['lng'] as num?)?.toDouble()
              : null) ??
          (json['riderLocation'] is Map
              ? (json['riderLocation']['lng'] as num?)?.toDouble()
              : null),
      riderAvatar: (json['lalamoveStatus'] != null &&
              json['lalamoveStatus'].toString().trim().isNotEmpty)
          ? _resolveUrl(
              json['lalamoveDriverAvatar'] ??
                  json['driverAvatar'] ??
                  json['deliveryRiderAvatar'] ??
                  json['riderAvatar'] ??
                  json['riderProfileUrl'] ??
                  json['driverPhoto'] ??
                  driver?['photo'] ??
                  driver?['profileUrl'] ??
                  driver?['avatar'],
            )
          : _resolveUrl(
              driver?['profileUrl'] ??
                  driver?['photo'] ??
                  driver?['avatar'] ??
                  json['deliveryRiderAvatar'] ??
                  json['driverAvatar'] ??
                  json['riderAvatar'] ??
                  json['riderProfileUrl'],
            ),
      paymentMethodName: paymentMethodMap?['name']?.toString(),
      paymentMethodIconUrl: _resolveUrl(paymentMethodMap?['iconUrl']),
      reviseItems: reviseItemsList,
      shopDeliveryDrivers: driversList,
      queueNo: json['queueNo'] as int? ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'].toString())
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'].toString())
          : DateTime.now(),
      shopOwnerId: json['shopOwnerId'] as int? ?? 0,
      shopName: json['shopName']?.toString() ?? json['shop']?['nameEn']?.toString() ?? '',
      shopLogo: _resolveUrl(json['shopLogo'] ?? json['shop']?['logoUrl']),
      shopAddress: json['shopAddress']?.toString(),
      lat: (json['lat'] as num?)?.toDouble(),
      lon: (json['lon'] as num?)?.toDouble(),
      shopPhone: json['shopPhone']?.toString(),
      customerName: json['customerName']?.toString() ??
          user?['name']?.toString() ??
          customerObj?['name']?.toString() ??
          'Customer',
      customerPhone: json['customerPhone']?.toString() ??
          user?['phone']?.toString() ??
          customerObj?['phone']?.toString() ??
          '-',
      customerId: json['customerId'] as int? ??
          user?['id'] as int? ??
          customerObj?['id'] as int?,
      customerEmail: json['customerEmail']?.toString() ??
          user?['email']?.toString() ??
          customerObj?['email']?.toString(),
      customerAvatar: _resolveUrl(
        json['customerAvatar'] ??
            json['customerProfileUrl'] ??
            json['customerImageUrl'] ??
            json['customer_avatar'] ??
            json['avatar'] ??
            user?['profileUrl'] ??
            user?['avatar'] ??
            user?['avatarUrl'] ??
            user?['imageUrl'] ??
            customerObj?['profileUrl'] ??
            customerObj?['avatar'] ??
            customerObj?['avatarUrl'] ??
            customerObj?['imageUrl'],
      ),
      customerUsername: json['customerUsername']?.toString(),
      shopOwnerEmail: json['shopOwnerEmail']?.toString(),
      shopOwnerUsername: json['shopOwnerUsername']?.toString(),
      estimatedDeliveryTime: json['estimatedDeliveryTime']?.toString() ??
          (waitingMins > 0 ? '$waitingMins mins' : null),
      cancelReason: json['cancelReason']?.toString(),
      reviseReason: json['reviseReason']?.toString(),
      shopPaymentQrUrl: json['shopPaymentQrUrl']?.toString(),
      waitingTimeMinutes: waitingMins,
      lalamovePriorityFee:
          (json['lalamovePriorityFee'] as num?)?.toDouble() ??
          (json['lalamoveTipAmount'] as num?)?.toDouble() ??
          0.0,
      scheduledDispatchAt: json['scheduledDispatchAt'] != null
          ? DateTime.tryParse(json['scheduledDispatchAt'].toString())
          : null,
      scheduledDispatchMode: json['scheduledDispatchMode']?.toString(),
      paymentChannel: json['paymentChannel']?.toString(),
      isVerified:
          json['isVerified'] == true ||
          json['isVerified'] == 1 ||
          json['isVerifiedShop'] == true ||
          json['isVerifiedShop'] == 1 ||
          json['shop']?['isVerified'] == true ||
          json['shop']?['isVerified'] == 1,
    );
  }

  /// Resolves whether tax applies to this order. The backend order payload
  /// does not include the flag directly, so we prefer an explicit `taxEnable`
  /// (on the order or nested shop) and otherwise infer it from the persisted
  /// `taxAmount`: a tax-disabled shop stores 0.
  static bool _resolveTaxEnable(Map<String, dynamic> json, double itemPrice) {
    if (json['taxEnable'] is bool) return json['taxEnable'] as bool;
    final shop = json['shop'];
    if (shop is Map && shop['taxEnable'] is bool) {
      return shop['taxEnable'] as bool;
    }
    final rawTax = (json['taxAmount'] as num?)?.toDouble();
    if (rawTax != null && itemPrice > 0) return rawTax > 0;
    return true;
  }

  static String _statusLabelFor(String status) {
    const labels = {
      'PENDING': 'Pending',
      'CANCELED': 'Canceled',
      'PAYMENT_SLIP_REQUESTED': 'Waiting for Payment',
      'AWAITING_APPROVAL': 'Awaiting Approval',
      'PAYMENT_VERIFIED': 'Payment Verified',
      'COOKING': 'Preparing',
      'READY_FOR_PICKUP': 'Ready for Pickup',
      'ON_THE_WAY': 'On the Way',
      'DELIVERED': 'Delivered',
      'PICKED_UP': 'Picked Up',
      'REVISED': 'Revised',
    };
    return labels[status] ?? status;
  }

  double get foodPrice =>
      itemPrice > 0
          ? itemPrice
          : items.fold(0.0, (sum, item) => sum + (item.price * item.quantity));

  double get resolvedTaxAmount =>
      taxAmount > 0 ? taxAmount : OrderTax.resolveTaxAmount(foodPrice, taxEnable);

  double get checkoutTotal => totalAmount > 0
      ? totalAmount
      : (OrderTax.calculateTotal(
                itemSubtotal: foodPrice,
                deliveryFee: deliveryFee,
                taxEnable: taxEnable,
              ) -
              discountAmount -
              transactionDiscount)
          .clamp(0, double.infinity)
          .toDouble();

  String get deliveryAddressDetail {
    final street = deliveryAddress?.streetLine ?? '';
    return street.isNotEmpty ? street : '-';
  }
  String get deliveryAddressTitle =>
      isPickupFulfillment ? 'Pickup' : 'Delivery Address';
  String get statusName {
    if (isCodPayment && isDeliveryFulfillment) {
      if (status == 'PENDING') return 'New COD Order';
      if (status == 'PAYMENT_SLIP_REQUESTED') return 'COD Order Confirmed';
    }
    if (isOmisePayment && status == 'PAYMENT_SLIP_REQUESTED') {
      return 'Awaiting Direct Payment';
    }
    return statusLabel ?? status;
  }
}

class OrderDriverModel {
  final int id;
  final String name;
  final String? phone;
  final String? vehicleNo;
  final String? profileUrl;
  final bool isActive;
  final bool isBusy;

  OrderDriverModel({
    required this.id,
    required this.name,
    this.phone,
    this.vehicleNo,
    this.profileUrl,
    this.isActive = true,
    this.isBusy = false,
  });

  factory OrderDriverModel.fromJson(Map<String, dynamic> json) {
    return OrderDriverModel(
      id: json['id'] as int,
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString(),
      vehicleNo: json['vehicleNo']?.toString(),
      profileUrl: _resolveUrl(json['profileUrl']),
      isActive: json['isActive'] as bool? ?? true,
      isBusy: json['isBusy'] as bool? ?? false,
    );
  }
}

class OrderItemModel {
  final int id;
  final int menuItemId;
  final String menuItemName;
  final String? menuItemNameMm;
  final String? menuItemNameTh;
  final String? categoryName;
  final String? menuItemImageUrl;
  final int quantity;
  final double price;
  final String displayPrice;
  final String? specialInstructions;
  final String? specialInstructionsTranslated;
  final String? optionsString;
  final List<OrderItemOptionModel> options;
  final OrderItemVariantModel? variant;

  OrderItemModel({
    required this.id,
    this.menuItemId = 0,
    required this.menuItemName,
    this.menuItemNameMm,
    this.menuItemNameTh,
    this.categoryName,
    this.menuItemImageUrl,
    required this.quantity,
    required this.price,
    required this.displayPrice,
    this.specialInstructions,
    this.specialInstructionsTranslated,
    this.optionsString,
    this.options = const [],
    this.variant,
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    final menuItem = json['menuItem'] is Map
        ? Map<String, dynamic>.from(json['menuItem'] as Map)
        : null;

    final category = menuItem?['category'] is Map
        ? Map<String, dynamic>.from(menuItem!['category'] as Map)
        : null;

    List<OrderItemOptionModel> optionsList = [];
    if (json['selectedOptions'] is List) {
      optionsList = (json['selectedOptions'] as List).map((opt) {
        final o = Map<String, dynamic>.from(opt as Map);
        final menuOpt = o['menuItemOption'] is Map
            ? Map<String, dynamic>.from(o['menuItemOption'] as Map)
            : null;
        return OrderItemOptionModel(
          name: menuOpt?['nameEn']?.toString() ?? '',
          nameMm: menuOpt?['nameMm']?.toString(),
          nameTh: menuOpt?['nameTh']?.toString(),
          displayPrice: ((o['price'] as num?)?.toDouble() ?? 0).toFormattedPrice(),
        );
      }).toList();
    }

    final price = (json['price'] as num?)?.toDouble() ?? 0.0;

    OrderItemVariantModel? variant;
    if (json['variant'] is Map) {
      variant = OrderItemVariantModel.fromJson(
        Map<String, dynamic>.from(json['variant'] as Map),
      );
    }

    return OrderItemModel(
      id: json['id'] as int? ?? 0,
      menuItemId: json['menuItemId'] as int? ?? menuItem?['id'] as int? ?? 0,
      menuItemName: json['menuItemName']?.toString() ?? menuItem?['nameEn']?.toString() ?? '',
      menuItemNameMm: json['menuItemNameMm']?.toString() ?? menuItem?['nameMm']?.toString(),
      menuItemNameTh: json['menuItemNameTh']?.toString() ?? menuItem?['nameTh']?.toString(),
      categoryName: category?['nameEn']?.toString() ?? category?['nameMm']?.toString() ?? category?['nameTh']?.toString(),
      menuItemImageUrl: _resolveUrl(json['imageUrl'] ?? json['menuItemImageUrl'] ?? menuItem?['imageUrl']),
      quantity: json['quantity'] as int? ?? 0,
      price: price,
      displayPrice: price.toFormattedPrice(),
      specialInstructions: json['specialInstructions']?.toString(),
      specialInstructionsTranslated: json['specialInstructionsTranslated']?.toString() ??
          json['special_instructions_translated']?.toString() ??
          json['translatedSpecialInstructions']?.toString(),
      optionsString: json['options']?.toString(),
      options: optionsList,
      variant: variant,
    );
  }

  String get displayName =>
      menuItemName.isNotEmpty ? menuItemName : (menuItemNameMm ?? '-');

  String? get secondaryName =>
      (menuItemName.isNotEmpty && menuItemNameMm != null && menuItemNameMm != menuItemName)
          ? menuItemNameMm
          : null;
}

class OrderItemOptionModel {
  final String name;
  final String? nameMm;
  final String? nameTh;
  final String displayPrice;

  OrderItemOptionModel({
    required this.name,
    this.nameMm,
    this.nameTh,
    required this.displayPrice,
  });

  factory OrderItemOptionModel.fromJson(Map<String, dynamic> json) {
    return OrderItemOptionModel(
      name: json['name'] ?? json['optionName'] ?? json['nameEn'] ?? '',
      nameMm: json['nameMm']?.toString(),
      nameTh: json['nameTh']?.toString(),
      displayPrice: (json['displayPrice']?.toString() ?? '').toFormattedPrice(),
    );
  }
}

class OrderItemVariantModel {
  final int id;
  final String? nameEn;
  final String? nameMm;
  final String? nameTh;
  final double price;

  OrderItemVariantModel({
    required this.id,
    this.nameEn,
    this.nameMm,
    this.nameTh,
    required this.price,
  });

  factory OrderItemVariantModel.fromJson(Map<String, dynamic> json) {
    return OrderItemVariantModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      nameEn: json['nameEn']?.toString(),
      nameMm: json['nameMm']?.toString(),
      nameTh: json['nameTh']?.toString(),
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
    );
  }

  String get displayName => nameEn ?? nameMm ?? nameTh ?? '';
}

class DeliveryAddressModel {
  final double latitude;
  final double longitude;
  final String address;
  final String? addressMm;
  final String? buildingName;
  final String? floor;
  final String? note;
  final String? noteTranslated;

  DeliveryAddressModel({
    required this.latitude,
    required this.longitude,
    required this.address,
    this.addressMm,
    this.buildingName,
    this.floor,
    this.note,
    this.noteTranslated,
  });

  String get streetLine {
    final primary = address.trim();
    if (primary.isNotEmpty) return primary;
    final mm = addressMm?.trim();
    if (mm != null && mm.isNotEmpty) return mm;
    return '';
  }

  factory DeliveryAddressModel.fromJson(Map<String, dynamic> json) {
    return DeliveryAddressModel(
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      address: json['address']?.toString() ?? '',
      addressMm: json['addressMm']?.toString(),
      buildingName: json['buildingName']?.toString(),
      floor: json['floor']?.toString(),
      note: json['note']?.toString(),
      noteTranslated: json['noteTranslated']?.toString() ??
          json['note_translated']?.toString() ??
          json['translatedNote']?.toString(),
    );
  }
}

class OrderReviseItemModel {
  final int id;
  final int orderItemId;
  final int revisedById;
  final String? reason;
  final String? itemName;
  final String? revisedByName;
  final DateTime createdAt;

  OrderReviseItemModel({
    required this.id,
    required this.orderItemId,
    required this.revisedById,
    this.reason,
    this.itemName,
    this.revisedByName,
    required this.createdAt,
  });

  factory OrderReviseItemModel.fromJson(Map<String, dynamic> json) {
    final orderItem = json['orderItem'] is Map
        ? Map<String, dynamic>.from(json['orderItem'] as Map)
        : null;
    final menuItem = orderItem?['menuItem'] is Map
        ? Map<String, dynamic>.from(orderItem!['menuItem'] as Map)
        : null;
    final revisedBy = json['revisedBy'] is Map
        ? Map<String, dynamic>.from(json['revisedBy'] as Map)
        : null;

    return OrderReviseItemModel(
      id: json['id'] as int? ?? 0,
      orderItemId: json['orderItemId'] as int? ?? 0,
      revisedById: json['revisedById'] as int? ?? 0,
      reason: json['reason']?.toString(),
      itemName: menuItem?['nameEn']?.toString(),
      revisedByName: revisedBy?['name']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'].toString())
          : DateTime.now(),
    );
  }
}

class OrderModificationModel {
  final int id;
  final String modificationType;
  final String modifiedBy;
  final String itemName;
  final String? previousValue;
  final String? newValue;
  final String? reason;
  final DateTime createdAt;

  OrderModificationModel({
    required this.id,
    required this.modificationType,
    required this.modifiedBy,
    required this.itemName,
    this.previousValue,
    this.newValue,
    this.reason,
    required this.createdAt,
  });

  factory OrderModificationModel.fromJson(Map<String, dynamic> json) {
    return OrderModificationModel(
      id: json['id'] ?? 0,
      modificationType: json['modificationType'] ?? '',
      modifiedBy: json['modifiedBy'] ?? '',
      itemName: json['itemName'] ?? '',
      previousValue: json['previousValue']?.toString(),
      newValue: json['newValue']?.toString(),
      reason: json['reason'],
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
    );
  }
}

class OrderListResult {
  final List<OrderModel> orders;
  final int currentPage;
  final int lastPage;
  final int total;
  final int perPage;

  OrderListResult({
    required this.orders,
    required this.currentPage,
    required this.lastPage,
    required this.total,
    required this.perPage,
  });

  bool get hasMore => currentPage < lastPage;
}
