import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_shop/features/call/data/shop_call_session.dart';
import 'package:my_shop/features/call/presentation/active_call_screen.dart';
import 'package:my_shop/features/call/presentation/floating_call_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const callKitChannel = MethodChannel('flutter_callkit_incoming');
  const activeCallChannel = MethodChannel('com.mytogether/active_call');
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(callKitChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(activeCallChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(callKitChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(activeCallChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  testWidgets('ShopFloatingCallBanner renders when call is connected and screen minimized',
      (tester) async {
    final session = ShopCallSession();
    ActiveCallScreen.isVisibleNotifier.value = false;
    session.connectedAt = DateTime.now().subtract(const Duration(seconds: 5));
    session.state.value = ShopCallState.connected;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              SizedBox.expand(),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ShopFloatingCallBanner(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Ongoing Call'), findsOneWidget);

    session.state.value = ShopCallState.idle;
    session.connectedAt = null;
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('prepareIncomingFromPush sets currentCallId and ringing state for IncomingCallScreen fallback',
      () async {
    final session = ShopCallSession();
    expect(session.state.value, ShopCallState.idle);

    session.prepareIncomingFromPush(
      callId: 'push-call-99',
      callerName: 'Customer Min',
    );

    expect(session.state.value, ShopCallState.ringing);
    expect(session.currentCallId, 'push-call-99');
    expect(session.currentCallerName, 'Customer Min');

    await session.endCall();
    expect(session.state.value, ShopCallState.idle);
    expect(session.currentCallId, isNull);
  });
}
