import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/printer_config_model.dart';
import 'printer_storage_service.dart';
import '../../presentation/widgets/thermal_slip_painter.dart';
import '../../../orders/data/models/order_model.dart';

class PairedBluetoothDevice {
  final String name;
  final String mac;
  final bool isPrinter;

  const PairedBluetoothDevice({
    required this.name,
    required this.mac,
    this.isPrinter = false,
  });
}

class PrintDispatchReport {
  final int totalPrinters;
  final List<String> successfulPrinters;
  final Map<String, String> failedPrinters;
  final String? bluetoothWarning;

  const PrintDispatchReport({
    required this.totalPrinters,
    required this.successfulPrinters,
    required this.failedPrinters,
    this.bluetoothWarning,
  });

  bool get isAllSuccess => failedPrinters.isEmpty && totalPrinters > 0;
  bool get hasFailures => failedPrinters.isNotEmpty;
}

class ThermalPrinterManager {
  static const MethodChannel _btChannel =
      MethodChannel('com.mytogether/bluetooth_printer');

  static ThermalPrinterManager? _instance;
  final PrinterStorageService _storage = PrinterStorageService.instance;
  final Set<String> _printedOrderTriggers = {};

  ThermalPrinterManager._();

  static ThermalPrinterManager get instance {
    _instance ??= ThermalPrinterManager._();
    return _instance!;
  }

  /// Requests Android 12+ Bluetooth Connect/Scan permissions when needed.
  Future<bool> ensureBluetoothPermissions() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final connectStatus = await Permission.bluetoothConnect.status;
      if (!connectStatus.isGranted) {
        final requested = await Permission.bluetoothConnect.request();
        if (!requested.isGranted) {
          return false;
        }
      }
      final scanStatus = await Permission.bluetoothScan.status;
      if (!scanStatus.isGranted) {
        await Permission.bluetoothScan.request();
      }
      return true;
    } catch (_) {
      // Pre-Android 12 devices do not require runtime BLUETOOTH_CONNECT.
      return true;
    }
  }

  /// Returns paired (bonded) Bluetooth devices from Android OS Settings.
  Future<List<PairedBluetoothDevice>> getPairedBluetoothPrinters() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw Exception(
        'Classic Bluetooth SPP printing is supported on Android devices. On iOS, please use Wi-Fi / LAN (Port 9100).',
      );
    }
    final granted = await ensureBluetoothPermissions();
    if (!granted) {
      throw Exception(
        'Bluetooth permission denied. Please allow Nearby Devices / Bluetooth permission in Android Settings.',
      );
    }
    try {
      final raw = await _btChannel.invokeMethod<List<Object?>>('getBondedDevices');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => PairedBluetoothDevice(
                name: (m['name'] ?? 'Bluetooth Device').toString(),
                mac: (m['mac'] ?? '').toString(),
                isPrinter: m['isPrinter'] == true,
              ))
          .where((d) => d.mac.isNotEmpty)
          .toList();
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not read paired Bluetooth devices.');
    }
  }

  /// Handles state-based auto-print (e.g. on Payment Success vs on Cooking Started).
  /// Features duplicate suppression so the same station doesn't re-print the same order state.
  Future<PrintDispatchReport> handleOrderStateAutoPrint(
    OrderModel order,
    AutoPrintTriggerState trigger,
  ) async {
    if (!_storage.isFeatureEnabled) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }
    final allPrinters = await _storage.getPrinters();
    final matchingPrinters = allPrinters.where((p) {
      if (!p.isEnabled) return false;
      if (p.autoPrintTrigger == AutoPrintTriggerState.manualOnly) return false;
      return p.autoPrintTrigger == trigger || p.autoPrintTrigger == AutoPrintTriggerState.onBoth;
    }).toList();

    // Prevent duplicate print for the same order and state
    final printersToDispatch = matchingPrinters.where((p) {
      final key = '${order.id}_${p.id}_${trigger.name}';
      return !_printedOrderTriggers.contains(key);
    }).toList();

    if (printersToDispatch.isEmpty) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }

    final report = await _dispatchToPrinters(order, printersToDispatch);

    // Record printed states for successfully printed printers
    for (final printerName in report.successfulPrinters) {
      try {
        final matched = printersToDispatch.firstWhere((p) => p.name == printerName);
        _printedOrderTriggers.add('${order.id}_${matched.id}_${trigger.name}');
      } catch (_) {}
    }

    return report;
  }

  /// Dispatches an order to all enabled printers (Manual Re-print bypasses duplicate suppression).
  Future<PrintDispatchReport> printOrder(OrderModel order) async {
    if (!_storage.isFeatureEnabled) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }
    final allPrinters = await _storage.getPrinters();
    final enabledPrinters = allPrinters.where((p) => p.isEnabled).toList();

    if (enabledPrinters.isEmpty) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }

    return _dispatchToPrinters(order, enabledPrinters);
  }

  /// Core dispatcher executing parallel network transmission and sequential Bluetooth transmission
  Future<PrintDispatchReport> _dispatchToPrinters(
    OrderModel order,
    List<PrinterConfigModel> printers,
  ) async {
    final networkPrinters = printers
        .where((p) => p.connectionType == PrinterConnectionType.network)
        .toList();

    final bluetoothPrinters = printers
        .where((p) => p.connectionType == PrinterConnectionType.bluetooth)
        .toList();

    String? btWarning;
    if (bluetoothPrinters.length > 1) {
      btWarning =
          '⚠️ Bluetooth Concurrency Notice: ${bluetoothPrinters.length} Bluetooth printers enabled. Mobile OS Bluetooth can only maintain 1 active connection reliably. Printing has been queued sequentially to prevent disconnection.';
      debugPrint(btWarning);
    }

    final List<String> successes = [];
    final Map<String, String> failures = {};

    // 1. Dispatch Network Printers in Parallel (High-speed LAN sockets)
    if (networkPrinters.isNotEmpty) {
      final networkFutures = networkPrinters.map((config) async {
        try {
          final bytes = await ThermalSlipRasterizer.generateEscPosBytes(
            order: order,
            config: config,
          );
          await _sendToNetworkPrinter(config, bytes);
          successes.add(config.name);
        } catch (e) {
          failures[config.name] = e.toString().replaceAll('Exception: ', '');
        }
      });
      await Future.wait(networkFutures);
    }

    // 2. Dispatch Bluetooth Printers Sequentially (to avoid SPP device limit crashes)
    for (final config in bluetoothPrinters) {
      try {
        final bytes = await ThermalSlipRasterizer.generateEscPosBytes(
          order: order,
          config: config,
        );
        await _sendToBluetoothPrinter(config, bytes);
        successes.add(config.name);
      } catch (e) {
        failures[config.name] = e.toString().replaceAll('Exception: ', '');
      }
    }

    return PrintDispatchReport(
      totalPrinters: printers.length,
      successfulPrinters: successes,
      failedPrinters: failures,
      bluetoothWarning: btWarning,
    );
  }

  /// Prints a plain ASCII ESC/POS End-of-Day / Z-Report summary slip to all enabled printers.
  Future<PrintDispatchReport> printZReportLines(List<String> lines) async {
    if (!_storage.isFeatureEnabled) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }
    final allPrinters = await _storage.getPrinters();
    final enabledPrinters = allPrinters.where((p) => p.isEnabled).toList();
    if (enabledPrinters.isEmpty) {
      return const PrintDispatchReport(
        totalPrinters: 0,
        successfulPrinters: [],
        failedPrinters: {},
        bluetoothWarning: null,
      );
    }

    final buffer = BytesBuilder();
    buffer.add([0x1B, 0x40]); // ESC @ Initialize
    for (final line in lines) {
      final ascii = line.codeUnits.map((c) => (c >= 32 && c <= 126) ? c : 32).toList();
      buffer.add(ascii);
      buffer.add([0x0A]); // LF
    }
    buffer.add([0x0A, 0x0A, 0x0A]); // Feed
    buffer.add([0x1D, 0x56, 0x42, 0x00]); // Partial cut
    final bytes = buffer.toBytes();

    final successes = <String>[];
    final failures = <String, String>{};
    for (final config in enabledPrinters) {
      try {
        if (config.connectionType == PrinterConnectionType.network) {
          await _sendToNetworkPrinter(config, bytes);
        } else {
          await _sendToBluetoothPrinter(config, bytes);
        }
        successes.add(config.name);
      } catch (e) {
        failures[config.name] = e.toString().replaceAll('Exception: ', '');
      }
    }

    return PrintDispatchReport(
      totalPrinters: enabledPrinters.length,
      successfulPrinters: successes,
      failedPrinters: failures,
      bluetoothWarning: null,
    );
  }

  /// Sends a test print ticket to a specific printer to verify connection, paper width, and language output.
  Future<void> testPrint(PrinterConfigModel config) async {
    final dummyOrder = _createSampleOrder();
    final bytes = await ThermalSlipRasterizer.generateEscPosBytes(
      order: dummyOrder,
      config: config,
      isTestPrint: true,
    );

    if (config.connectionType == PrinterConnectionType.network) {
      await _sendToNetworkPrinter(config, bytes);
    } else {
      await _sendToBluetoothPrinter(config, bytes);
    }
  }

  /// Direct raw TCP socket transmission to thermal printer IP port 9100 (Wi-Fi / LAN)
  Future<void> _sendToNetworkPrinter(PrinterConfigModel config, Uint8List bytes) async {
    final host = config.ipAddress.trim();
    if (host.isEmpty) {
      throw Exception('Printer IP address is empty.');
    }
    final port = (config.port > 0 && config.port <= 65535) ? config.port : 9100;

    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 5),
      );
      socket.setOption(SocketOption.tcpNoDelay, true);

      // Write in 4 KB chunks with flush so budget Wi-Fi thermal printers never drop raster/cut bytes.
      const chunkSize = 4096;
      for (int offset = 0; offset < bytes.length; offset += chunkSize) {
        final end = (offset + chunkSize > bytes.length)
            ? bytes.length
            : offset + chunkSize;
        socket.add(bytes.sublist(offset, end));
        await socket.flush();
      }
      // Graceful TCP FIN close so the printer finishes reading the trailing paper-cut command.
      await socket.close();
      socket = null;
    } on SocketException catch (e) {
      throw Exception('Network unreachable ($host:$port): ${e.message}');
    } on TimeoutException {
      throw Exception('Connection timed out ($host:$port). Check Wi-Fi connection.');
    } finally {
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }

  /// Real Android Bluetooth Classic SPP (RFCOMM) thermal printer dispatcher
  Future<void> _sendToBluetoothPrinter(PrinterConfigModel config, Uint8List bytes) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw Exception(
        'Classic Bluetooth thermal printing is only supported on Android. Please use a Wi-Fi / LAN (Port 9100) printer on this platform.',
      );
    }

    final mac = config.bluetoothMac?.trim() ?? '';
    final btName = config.bluetoothName?.trim() ?? '';
    if (mac.isEmpty && btName.isEmpty) {
      throw Exception(
        'Bluetooth printer not selected. Tap "Select Paired Bluetooth Printer" to choose your paired printer.',
      );
    }

    final granted = await ensureBluetoothPermissions();
    if (!granted) {
      throw Exception(
        'Bluetooth permission denied. Please allow Nearby Devices / Bluetooth in Android Settings.',
      );
    }

    try {
      await _btChannel.invokeMethod<bool>('printBytes', {
        'mac': mac,
        'name': btName,
        'bytes': bytes,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Bluetooth print failed on "${config.name}".');
    }
  }

  /// Sample dummy order for test printing
  OrderModel _createSampleOrder() {
    return OrderModel(
      id: '104',
      lastOrderNo: 'ORD-104',
      status: 'COOKING',
      orderType: 'DELIVERY',
      totalAmount: 450.0,
      itemPrice: 400.0,
      deliveryFee: 50.0,
      taxAmount: 0.0,
      paymentChannel: 'COD',
      paymentMethodName: 'Cash on Delivery',
      handoverPin: '4821',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      shopOwnerId: 1,
      items: [
        OrderItemModel(
          id: 1,
          menuItemId: 101,
          menuItemName: 'Pad Kra Pao Gai',
          menuItemNameMm: 'ကြက်သား ပဒကပောင်း',
          menuItemNameTh: 'ผัดกะเพราไก่',
          categoryName: 'Main Dishes / ထမင်းဟင်း',
          quantity: 2,
          price: 150.0,
          displayPrice: '฿150',
          specialInstructions: 'အစပ်နည်းနည်း / เผ็ดน้อย',
          specialInstructionsTranslated: 'Less spicy',
          variant: OrderItemVariantModel(
            id: 1,
            nameEn: 'Fried Egg Included',
            nameMm: 'ကြက်ဥကြော်ပါ',
            nameTh: 'ไข่ดาว',
            price: 20.0,
          ),
          options: [
            OrderItemOptionModel(
              name: 'Extra Rice',
              nameMm: 'ထမင်းပို',
              nameTh: 'เพิ่มข้าว',
              displayPrice: '฿10',
            ),
          ],
        ),
        OrderItemModel(
          id: 2,
          menuItemId: 102,
          menuItemName: 'Thai Milk Tea (Iced)',
          menuItemNameMm: 'ထိုင်းလက်ဖက်ရည် အေး',
          menuItemNameTh: 'ชาไทยเย็น',
          categoryName: 'Beverages / အဖျော်ယမကာ',
          quantity: 1,
          price: 50.0,
          displayPrice: '฿50',
          specialInstructions: 'အချိုလျှော့ / หวานน้อย',
          specialInstructionsTranslated: 'Less sweet',
        ),
      ],
    );
  }
}
