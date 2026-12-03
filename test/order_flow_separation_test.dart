import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';
import 'package:my_shop/features/orders/presentation/widgets/status_progress_indicator.dart';

void main() {
  Map<String, dynamic> baseOrderJson({
    bool isVerified = false,
    String orderType = 'DELIVERY',
    String status = 'READY_FOR_PICKUP',
    String? paymentChannel = 'SLIP',
    String? lalamoveStatus,
    String? trackingUrl,
  }) {
    return {
      'id': 27,
      'lastOrderNo': '0027',
      'status': status,
      'orderType': orderType,
      'paymentChannel': paymentChannel,
      'lalamoveStatus': lalamoveStatus,
      'trackingUrl': trackingUrl,
      'isVerified': isVerified,
      'totalAmount': 250.0,
      'deliveryFee': 45.0,
      'itemPrice': 205.0,
      'taxAmount': 0.0,
      'createdAt': '2026-11-11T10:00:00.000Z',
      'updatedAt': '2026-11-11T10:05:00.000Z',
      'items': <Map<String, dynamic>>[],
    };
  }

  group('OrderModel 3-way flow separation', () {
    test('unverified delivery never becomes isLalamoveDelivery even with lalamove URL', () {
      final order = OrderModel.fromJson(
        baseOrderJson(
          isVerified: false,
          orderType: 'DELIVERY',
          status: 'COOKING',
          paymentChannel: 'SLIP',
          trackingUrl: 'https://share.lalamove.com/manual-link',
        ),
      );

      expect(order.isVerified, isFalse);
      expect(order.isLalamoveDelivery, isFalse);
      expect(order.isOmisePayment, isFalse);
      expect(order.isCodPayment, isFalse);
    });

    test('pickup orders never become isLalamoveDelivery even for verified shops', () {
      final order = OrderModel.fromJson(
        baseOrderJson(
          isVerified: true,
          orderType: 'PICK_UP',
          status: 'READY_FOR_PICKUP',
          paymentChannel: 'OMISE',
          lalamoveStatus: 'ON_GOING',
          trackingUrl: 'https://web.sandbox.lalamove.com/share/LLM_27',
        ),
      );

      expect(order.isPickupFulfillment, isTrue);
      expect(order.isDeliveryFulfillment, isFalse);
      expect(order.isLalamoveDelivery, isFalse);
      expect(order.isOmisePayment, isTrue);
    });

    test('verified delivery with Lalamove keeps ASSIGNING_DRIVER distinct from ON_GOING', () {
      final searchingOrder = OrderModel.fromJson(
        baseOrderJson(
          isVerified: true,
          orderType: 'DELIVERY',
          status: 'READY_FOR_PICKUP',
          paymentChannel: 'OMISE',
          lalamoveStatus: 'ASSIGNING_DRIVER',
          trackingUrl: 'https://web.sandbox.lalamove.com/share/LLM_27',
        ),
      );

      expect(searchingOrder.isVerified, isTrue);
      expect(searchingOrder.isLalamoveDelivery, isTrue);
      expect(searchingOrder.lalamoveStatus, 'ASSIGNING_DRIVER');
      expect(searchingOrder.riderName, isNull);
    });
  });

  group('StatusProgressIndicator 3-way stages', () {
    testWidgets('shows old legacy delivery stages with Payment step', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusProgressIndicator(
              status: 'COOKING',
              isPickup: false,
              isVerifiedDelivery: false,
            ),
          ),
        ),
      );

      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Cooking'), findsOneWidget);
      expect(find.text('Ready'), findsNothing);
    });

    testWidgets('shows pickup stages ending with Ready and Picked up', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusProgressIndicator(
              status: 'READY_FOR_PICKUP',
              isPickup: true,
              isVerifiedDelivery: false,
            ),
          ),
        ),
      );

      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Preparing'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Picked up'), findsOneWidget);
    });

    testWidgets('shows new verified delivery stages without Payment step and with Ready step', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusProgressIndicator(
              status: 'READY_FOR_PICKUP',
              isPickup: false,
              isVerifiedDelivery: true,
            ),
          ),
        ),
      );

      expect(find.text('New'), findsOneWidget);
      expect(find.text('Cooking'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('On way'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Payment'), findsNothing);
    });
  });
}

