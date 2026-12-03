class SalesSummaryModel {
  final double revenue;
  final String revenueTrend;
  final int orders;
  final double avgOrderValue;
  final int cancelledCount;
  final int itemsSold;
  final int avgWaitTime;

  SalesSummaryModel({
    required this.revenue,
    required this.revenueTrend,
    required this.orders,
    required this.avgOrderValue,
    required this.cancelledCount,
    required this.itemsSold,
    required this.avgWaitTime,
  });

  factory SalesSummaryModel.fromJson(Map<String, dynamic> json) {
    return SalesSummaryModel(
      revenue: (json['revenue'] as num).toDouble(),
      revenueTrend: json['revenueTrend'] as String,
      orders: json['orders'] as int,
      avgOrderValue: (json['avgOrderValue'] as num).toDouble(),
      cancelledCount: json['cancelledCount'] as int,
      itemsSold: json['itemsSold'] as int,
      avgWaitTime: json['avgWaitTime'] as int,
    );
  }
}

class BestSellerModel {
  final int id;
  final String name;
  final int soldCount;
  final String? imageUrl;

  BestSellerModel({
    required this.id,
    required this.name,
    required this.soldCount,
    this.imageUrl,
  });

  factory BestSellerModel.fromJson(Map<String, dynamic> json) {
    return BestSellerModel(
      id: json['id'] as int,
      name: json['name'] as String,
      soldCount: json['soldCount'] as int,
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
