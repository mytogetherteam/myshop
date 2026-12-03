import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_shop/features/printer/data/models/printer_config_model.dart';
import 'package:my_shop/features/printer/data/services/printer_storage_service.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrinterConfigModel Tests', () {
    test('Default values and paper width dots calculation', () {
      const config80 = PrinterConfigModel(
        id: 'p1',
        name: 'Main Kitchen',
        paperSize: PrinterPaperSize.mm80,
        autoPrintTrigger: AutoPrintTriggerState.onCookingStarted,
      );

      expect(config80.paperWidthDots, 576);
      expect(config80.isAutoPrintEnabled, isTrue);
      expect(config80.autoPrintTrigger, AutoPrintTriggerState.onCookingStarted);

      const config58 = PrinterConfigModel(
        id: 'p2',
        name: 'Bar Station',
        paperSize: PrinterPaperSize.mm58,
        autoPrintTrigger: AutoPrintTriggerState.manualOnly,
      );

      expect(config58.paperWidthDots, 384);
      expect(config58.isAutoPrintEnabled, isFalse);
    });

    test('JSON serialization & deserialization preserves all station fields', () {
      const original = PrinterConfigModel(
        id: 'station_101',
        name: 'Custom Wok Station',
        connectionType: PrinterConnectionType.network,
        ipAddress: '192.168.1.150',
        port: 9100,
        paperSize: PrinterPaperSize.mm80,
        languageMode: PrinterLanguageMode.dualThaiMyanmar,
        routingTarget: PrinterRoutingTarget.kitchenFoodOnly,
        autoPrintTrigger: AutoPrintTriggerState.onCookingStarted,
        printLogo: false,
        isEnabled: true,
      );

      final json = original.toJson();
      final restored = PrinterConfigModel.fromJson(json);

      expect(restored.id, original.id);
      expect(restored.name, original.name);
      expect(restored.ipAddress, '192.168.1.150');
      expect(restored.port, 9100);
      expect(restored.paperSize, PrinterPaperSize.mm80);
      expect(restored.languageMode, PrinterLanguageMode.dualThaiMyanmar);
      expect(restored.routingTarget, PrinterRoutingTarget.kitchenFoodOnly);
      expect(restored.autoPrintTrigger, AutoPrintTriggerState.onCookingStarted);
      expect(restored.printLogo, isFalse);
      expect(restored.isEnabled, isTrue);
    });

    test('copyWith properly overrides trigger and settings', () {
      const base = PrinterConfigModel(
        id: 'base_1',
        name: 'Counter',
        autoPrintTrigger: AutoPrintTriggerState.onCookingStarted,
      );

      final updated = base.copyWith(
        autoPrintTrigger: AutoPrintTriggerState.onPaymentSuccess,
        paperSize: PrinterPaperSize.mm58,
      );

      expect(updated.autoPrintTrigger, AutoPrintTriggerState.onPaymentSuccess);
      expect(updated.paperSize, PrinterPaperSize.mm58);
      expect(updated.name, 'Counter');
    });
  });

  group('PrinterStorageService Presets Tests', () {
    test('Default 3-Station Presets match restaurant workflow', () async {
      SharedPreferences.setMockInitialValues({});
      final service = PrinterStorageService.instance;
      final printers = await service.getPrinters();

      expect(printers.length, 3);

      final kitchen = printers[0];
      expect(kitchen.name, contains('Kitchen'));
      expect(kitchen.paperSize, PrinterPaperSize.mm80);
      expect(kitchen.routingTarget, PrinterRoutingTarget.kitchenFoodOnly);
      expect(kitchen.autoPrintTrigger, AutoPrintTriggerState.onCookingStarted);

      final bar = printers[1];
      expect(bar.name, contains('Bar'));
      expect(bar.paperSize, PrinterPaperSize.mm58);
      expect(bar.routingTarget, PrinterRoutingTarget.barDrinksOnly);
      expect(bar.autoPrintTrigger, AutoPrintTriggerState.onCookingStarted);

      final cashier = printers[2];
      expect(cashier.name, contains('Cashier'));
      expect(cashier.paperSize, PrinterPaperSize.mm80);
      expect(cashier.routingTarget, PrinterRoutingTarget.all);
      expect(cashier.autoPrintTrigger, AutoPrintTriggerState.onPaymentSuccess);
    });
  });
}
