class PaymentSplitModel {
  final double codAmount;
  final int codCount;
  final double qrOnlineAmount;
  final int qrOnlineCount;

  const PaymentSplitModel({
    this.codAmount = 0.0,
    this.codCount = 0,
    this.qrOnlineAmount = 0.0,
    this.qrOnlineCount = 0,
  });

  factory PaymentSplitModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PaymentSplitModel();
    return PaymentSplitModel(
      codAmount: (json['codAmount'] as num?)?.toDouble() ?? 0.0,
      codCount: (json['codCount'] as num?)?.toInt() ?? 0,
      qrOnlineAmount: (json['qrOnlineAmount'] as num?)?.toDouble() ?? 0.0,
      qrOnlineCount: (json['qrOnlineCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class OrderTypeSplitModel {
  final double deliveryAmount;
  final int deliveryCount;
  final double pickupAmount;
  final int pickupCount;

  const OrderTypeSplitModel({
    this.deliveryAmount = 0.0,
    this.deliveryCount = 0,
    this.pickupAmount = 0.0,
    this.pickupCount = 0,
  });

  factory OrderTypeSplitModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OrderTypeSplitModel();
    return OrderTypeSplitModel(
      deliveryAmount: (json['deliveryAmount'] as num?)?.toDouble() ?? 0.0,
      deliveryCount: (json['deliveryCount'] as num?)?.toInt() ?? 0,
      pickupAmount: (json['pickupAmount'] as num?)?.toDouble() ?? 0.0,
      pickupCount: (json['pickupCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class CancelBreakdownModel {
  final double lostRevenue;
  final int byCustomer;
  final int byShop;
  final int bySystemMissed;
  final int byAdmin;

  const CancelBreakdownModel({
    this.lostRevenue = 0.0,
    this.byCustomer = 0,
    this.byShop = 0,
    this.bySystemMissed = 0,
    this.byAdmin = 0,
  });

  factory CancelBreakdownModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CancelBreakdownModel();
    return CancelBreakdownModel(
      lostRevenue: (json['lostRevenue'] as num?)?.toDouble() ?? 0.0,
      byCustomer: (json['byCustomer'] as num?)?.toInt() ?? 0,
      byShop: (json['byShop'] as num?)?.toInt() ?? 0,
      bySystemMissed: (json['bySystemMissed'] as num?)?.toInt() ?? 0,
      byAdmin: (json['byAdmin'] as num?)?.toInt() ?? 0,
    );
  }
}

class PeakHourModel {
  final int hour;
  final String label;
  final int orders;
  final double amount;

  const PeakHourModel({
    required this.hour,
    required this.label,
    required this.orders,
    required this.amount,
  });

  factory PeakHourModel.fromJson(Map<String, dynamic> json) {
    return PeakHourModel(
      hour: (json['hour'] as num?)?.toInt() ?? 0,
      label: (json['label'] as String?) ?? '',
      orders: (json['orders'] as num?)?.toInt() ?? 0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class SalesSeriesPointModel {
  final String label;
  final double amount;
  final int orders;

  const SalesSeriesPointModel({
    required this.label,
    required this.amount,
    required this.orders,
  });

  factory SalesSeriesPointModel.fromJson(Map<String, dynamic> json) {
    return SalesSeriesPointModel(
      label: (json['label'] as String?) ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      orders: (json['orders'] as num?)?.toInt() ?? 0,
    );
  }
}

class SalesSummaryModel {
  final double revenue;
  final double grossFoodSales;
  final double totalDeductions;
  final double deliveryCost;
  final double priorityTipFee;
  final double waitTimeFee;
  final double netPayout;
  final String currency;
  final bool codEnabled;
  final String revenueTrend;
  final int orders;
  final int completedOrders;
  final int activeOrders;
  final double avgOrderValue;
  final int cancelledCount;
  final int itemsSold;
  final int avgWaitTime;
  final PaymentSplitModel paymentSplit;
  final OrderTypeSplitModel orderTypeSplit;
  final CancelBreakdownModel cancelBreakdown;
  final PeakHourModel? peakHour;
  final List<SalesSeriesPointModel> salesSeries;
  final bool isHourlySeries;

  SalesSummaryModel({
    required this.revenue,
    required this.grossFoodSales,
    required this.totalDeductions,
    required this.deliveryCost,
    required this.priorityTipFee,
    required this.waitTimeFee,
    required this.netPayout,
    required this.currency,
    this.codEnabled = false,
    required this.revenueTrend,
    required this.orders,
    required this.completedOrders,
    required this.activeOrders,
    required this.avgOrderValue,
    required this.cancelledCount,
    required this.itemsSold,
    required this.avgWaitTime,
    required this.paymentSplit,
    required this.orderTypeSplit,
    required this.cancelBreakdown,
    this.peakHour,
    this.salesSeries = const [],
    this.isHourlySeries = true,
  });

  factory SalesSummaryModel.fromJson(Map<String, dynamic> json) {
    final rev = (json['revenue'] as num?)?.toDouble() ?? 0.0;
    final gross = (json['grossFoodSales'] as num?)?.toDouble() ?? rev;
    final deductions = (json['totalDeductions'] as num?)?.toDouble() ?? 0.0;
    final net = (json['netPayout'] as num?)?.toDouble() ?? (gross - deductions);
    final totalOrders = (json['orders'] as num?)?.toInt() ?? 0;
    final cancelled = (json['cancelledCount'] as num?)?.toInt() ?? 0;
    final completed = (json['completedOrders'] as num?)?.toInt() ??
        (totalOrders - cancelled).clamp(0, totalOrders);
    final rawSeries = json['salesSeries'] as List<dynamic>? ?? const [];

    return SalesSummaryModel(
      revenue: rev,
      grossFoodSales: gross,
      totalDeductions: deductions,
      deliveryCost: (json['deliveryCost'] as num?)?.toDouble() ?? 0.0,
      priorityTipFee: (json['priorityTipFee'] as num?)?.toDouble() ?? 0.0,
      waitTimeFee: (json['waitTimeFee'] as num?)?.toDouble() ?? 0.0,
      netPayout: net,
      currency: (json['currency'] as String?) ?? 'THB',
      codEnabled: json['codEnabled'] == true,
      revenueTrend: (json['revenueTrend'] as String?) ?? '0%',
      orders: totalOrders,
      completedOrders: completed,
      activeOrders: (json['activeOrders'] as num?)?.toInt() ?? 0,
      avgOrderValue: (json['avgOrderValue'] as num?)?.toDouble() ?? 0.0,
      cancelledCount: cancelled,
      itemsSold: (json['itemsSold'] as num?)?.toInt() ?? 0,
      avgWaitTime: (json['avgWaitTime'] as num?)?.toInt() ?? 0,
      paymentSplit: PaymentSplitModel.fromJson(
        json['paymentSplit'] is Map
            ? Map<String, dynamic>.from(json['paymentSplit'] as Map)
            : null,
      ),
      orderTypeSplit: OrderTypeSplitModel.fromJson(
        json['orderTypeSplit'] is Map
            ? Map<String, dynamic>.from(json['orderTypeSplit'] as Map)
            : null,
      ),
      cancelBreakdown: CancelBreakdownModel.fromJson(
        json['cancelBreakdown'] is Map
            ? Map<String, dynamic>.from(json['cancelBreakdown'] as Map)
            : null,
      ),
      peakHour: json['peakHour'] is Map
          ? PeakHourModel.fromJson(
              Map<String, dynamic>.from(json['peakHour'] as Map),
            )
          : null,
      salesSeries: rawSeries
          .whereType<Map>()
          .map(
            (e) => SalesSeriesPointModel.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(),
      isHourlySeries: json['isHourlySeries'] as bool? ?? true,
    );
  }
}

class BestSellerModel {
  final int id;
  final String name;
  final int soldCount;
  final double revenue;
  final String? imageUrl;

  BestSellerModel({
    required this.id,
    required this.name,
    required this.soldCount,
    this.revenue = 0.0,
    this.imageUrl,
  });

  factory BestSellerModel.fromJson(Map<String, dynamic> json) {
    return BestSellerModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      soldCount: (json['soldCount'] as num?)?.toInt() ?? 0,
      revenue: (json['revenue'] as num?)?.toDouble() ?? 0.0,
      imageUrl: json['imageUrl'] as String?,
    );
  }
}

class OrderHistoryModel {
  final int id;
  final String orderNumber;
  final DateTime createdAt;
  final String status;
  final double totalAmount;
  final String? userName;

  OrderHistoryModel({
    required this.id,
    required this.orderNumber,
    required this.createdAt,
    required this.status,
    required this.totalAmount,
    this.userName,
  });

  factory OrderHistoryModel.fromJson(Map<String, dynamic> json) {
    return OrderHistoryModel(
      id: json['id'] as int,
      orderNumber: json['orderNumber'] ?? "ORD-${json['id']}",
      createdAt: DateTime.parse(json['createdAt'] as String),
      status: json['status'] as String,
      totalAmount: (json['totalAmount'] as num).toDouble(),
      userName: json['user']?['name'] as String?,
    );
  }
}

class DailySettlementOrderItemModel {
  final int id;
  final String orderNumber;
  final String status;
  final String orderType;
  final String paymentChannel;
  final double foodAmount;
  final double deliveryFee;
  final double priorityTipFee;
  final int waitingTimeMinutes;
  final double waitTimeFee;
  final double netAmount;
  final String customerName;
  final DateTime createdAt;

  DailySettlementOrderItemModel({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.orderType,
    required this.paymentChannel,
    required this.foodAmount,
    required this.deliveryFee,
    this.priorityTipFee = 0.0,
    required this.waitingTimeMinutes,
    required this.waitTimeFee,
    required this.netAmount,
    required this.customerName,
    required this.createdAt,
  });

  factory DailySettlementOrderItemModel.fromJson(Map<String, dynamic> json) {
    return DailySettlementOrderItemModel(
      id: json['id'] as int? ?? 0,
      orderNumber: (json['orderNumber'] as String?) ?? 'ORD-${json['id']}',
      status: (json['status'] as String?) ?? 'COMPLETED',
      orderType: (json['orderType'] as String?) ?? 'DELIVERY',
      paymentChannel: (json['paymentChannel'] as String?) ?? 'SLIP',
      foodAmount: (json['foodAmount'] as num?)?.toDouble() ?? 0.0,
      deliveryFee: (json['deliveryFee'] as num?)?.toDouble() ?? 0.0,
      priorityTipFee: (json['priorityTipFee'] as num?)?.toDouble() ?? 0.0,
      waitingTimeMinutes: (json['waitingTimeMinutes'] as int?) ?? 0,
      waitTimeFee: (json['waitTimeFee'] as num?)?.toDouble() ?? 0.0,
      netAmount: (json['netAmount'] as num?)?.toDouble() ?? 0.0,
      customerName: (json['customerName'] as String?) ?? 'Customer',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
    );
  }
}

class DailySettlementModel {
  final String date;
  final int shopId;
  final String shopName;
  final String currency;
  final bool codEnabled;
  final int orderCount;
  final int completedOrderCount;
  final double grossFoodSales;
  final double deliveryCost;
  final double priorityTipFee;
  final double waitTimeFee;
  final double netPayout;
  final double codCashAmount;
  final double bankQrAmount;
  final double platformPayoutAmount;
  final List<DailySettlementOrderItemModel> orders;

  DailySettlementModel({
    required this.date,
    required this.shopId,
    required this.shopName,
    required this.currency,
    this.codEnabled = false,
    required this.orderCount,
    required this.completedOrderCount,
    required this.grossFoodSales,
    required this.deliveryCost,
    this.priorityTipFee = 0.0,
    required this.waitTimeFee,
    required this.netPayout,
    required this.codCashAmount,
    required this.bankQrAmount,
    required this.platformPayoutAmount,
    required this.orders,
  });

  factory DailySettlementModel.fromJson(Map<String, dynamic> json) {
    final rawOrders = json['orders'] as List<dynamic>? ?? [];
    return DailySettlementModel(
      date: (json['date'] as String?) ?? '',
      shopId: (json['shopId'] as int?) ?? 0,
      shopName: (json['shopName'] as String?) ?? '',
      currency: (json['currency'] as String?) ?? 'THB',
      codEnabled: json['codEnabled'] == true,
      orderCount: (json['orderCount'] as int?) ?? 0,
      completedOrderCount: (json['completedOrderCount'] as int?) ?? 0,
      grossFoodSales: (json['grossFoodSales'] as num?)?.toDouble() ?? 0.0,
      deliveryCost: (json['deliveryCost'] as num?)?.toDouble() ?? 0.0,
      priorityTipFee: (json['priorityTipFee'] as num?)?.toDouble() ?? 0.0,
      waitTimeFee: (json['waitTimeFee'] as num?)?.toDouble() ?? 0.0,
      netPayout: (json['netPayout'] as num?)?.toDouble() ?? 0.0,
      codCashAmount: (json['codCashAmount'] as num?)?.toDouble() ?? 0.0,
      bankQrAmount: (json['bankQrAmount'] as num?)?.toDouble() ?? 0.0,
      platformPayoutAmount: (json['platformPayoutAmount'] as num?)?.toDouble() ?? 0.0,
      orders: rawOrders
          .map((e) => DailySettlementOrderItemModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
