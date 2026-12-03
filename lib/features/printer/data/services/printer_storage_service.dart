import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_shop/core/network/api_client.dart';
import '../models/printer_config_model.dart';

class PrinterStorageService {
  static const int maxPrinters = 3;
  static const String _keyPrinters = 'shop_configured_printers_v1';
  static const String _keyFeatureEnabled = 'shop_printer_feature_enabled_v1';
  static PrinterStorageService? _instance;

  /// Reactive notifier for real-time hiding/showing of all printer UI in Shop App
  final ValueNotifier<bool> isFeatureEnabledNotifier = ValueNotifier<bool>(true);

  PrinterStorageService._() {
    _initLocalFeatureFlag();
  }

  static PrinterStorageService get instance {
    _instance ??= PrinterStorageService._();
    return _instance!;
  }

  bool get isFeatureEnabled => isFeatureEnabledNotifier.value;

  Future<void> _initLocalFeatureFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_keyFeatureEnabled)) {
        isFeatureEnabledNotifier.value = prefs.getBool(_keyFeatureEnabled) ?? true;
      }
    } catch (_) {}
  }

  Future<List<PrinterConfigModel>> getPrinters({bool forceRefresh = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyPrinters);
    List<PrinterConfigModel> localList = [];

    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        localList = list
            .map((item) => PrinterConfigModel.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      } catch (_) {}
    }

    // If local list is empty, default stays empty (blank) until user adds or loads from server

    // Attempt remote sync with backend DB
    try {
      final dio = ApiClient().dio;
      final response = await dio.get(
        '${ApiClient.apiPrefix}/shop-profile/printers',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        List rawList = [];
        bool remoteFeatureEnabled = true;

        if (data is Map) {
          final inner = data['data'];
          if (inner is Map && inner['printers'] is List) {
            rawList = inner['printers'] as List;
            remoteFeatureEnabled = inner['isFeatureEnabled'] != false;
          } else if (inner is List) {
            rawList = inner;
          }
        } else if (data is List) {
          rawList = data;
        }

        isFeatureEnabledNotifier.value = remoteFeatureEnabled;
        await prefs.setBool(_keyFeatureEnabled, remoteFeatureEnabled);

        final remotePrinters = rawList
            .take(maxPrinters)
            .map((item) => PrinterConfigModel.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();

        await prefs.setString(
          _keyPrinters,
          jsonEncode(remotePrinters.map((p) => p.toJson()).toList()),
        );
        return remotePrinters;
      }
    } catch (e) {
      debugPrint('[PrinterStorageService] Remote fetch fallback to cache: $e');
    }

    return localList;
  }

  /// Called in real-time by WebSocket when Admin updates printer settings
  Future<void> updateFromWebSocket({
    required bool isFeatureEnabled,
    required List<dynamic> rawPrinters,
  }) async {
    isFeatureEnabledNotifier.value = isFeatureEnabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyFeatureEnabled, isFeatureEnabled);

      final remotePrinters = rawPrinters
          .take(maxPrinters)
          .map((item) => PrinterConfigModel.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      await prefs.setString(
        _keyPrinters,
        jsonEncode(remotePrinters.map((p) => p.toJson()).toList()),
      );
      debugPrint('[PrinterStorageService] Real-time WebSocket sync applied: isFeatureEnabled=$isFeatureEnabled, count=${remotePrinters.length}');
    } catch (e) {
      debugPrint('[PrinterStorageService] Error saving WebSocket printer sync: $e');
    }
  }

  Future<void> savePrinters(List<PrinterConfigModel> printers) async {
    final limited = printers.take(maxPrinters).toList();
    final prefs = await SharedPreferences.getInstance();
    final data = jsonEncode(limited.map((p) => p.toJson()).toList());
    await prefs.setString(_keyPrinters, data);

    // Sync to backend DB asynchronously
    try {
      final dio = ApiClient().dio;
      await dio.put(
        '${ApiClient.apiPrefix}/shop-profile/printers',
        data: {
          'isFeatureEnabled': isFeatureEnabledNotifier.value,
          'printers': limited.map((p) => p.toJson()).toList(),
        },
      );
      debugPrint('[PrinterStorageService] Synced printers to backend database');
    } catch (e) {
      debugPrint('[PrinterStorageService] Background backend sync failed: $e');
    }
  }

  Future<bool> addPrinter(PrinterConfigModel printer) async {
    final current = await getPrinters();
    if (current.length >= maxPrinters) {
      return false;
    }
    current.add(printer);
    await savePrinters(current);
    return true;
  }

  Future<void> applyPresets(List<PrinterConfigModel> presets) async {
    final limited = presets.take(maxPrinters).toList();
    await savePrinters(limited);
  }

  Future<void> updatePrinter(PrinterConfigModel printer) async {
    final current = await getPrinters();
    final idx = current.indexWhere((p) => p.id == printer.id);
    if (idx != -1) {
      current[idx] = printer;
      await savePrinters(current);
    }
  }

  Future<void> deletePrinter(String id) async {
    final current = await getPrinters();
    current.removeWhere((p) => p.id == id);
    await savePrinters(current);
  }

  List<PrinterConfigModel> getDefaultPresets() {
    return _defaultPresets();
  }

  List<PrinterConfigModel> _defaultPresets() {
    return [
      const PrinterConfigModel(
        id: 'station_kitchen_main',
        name: 'Kitchen Food Printer',
        connectionType: PrinterConnectionType.network,
        ipAddress: '192.168.1.101',
        port: 9100,
        paperSize: PrinterPaperSize.mm80,
        languageMode: PrinterLanguageMode.dualThaiMyanmar,
        routingTarget: PrinterRoutingTarget.kitchenFoodOnly,
        autoPrintTrigger: AutoPrintTriggerState.onCookingStarted,
        printLogo: false, // Standard: OFF for kitchen to save paper
        isEnabled: true,
      ),
      const PrinterConfigModel(
        id: 'station_bar_drinks',
        name: 'Drinks Bar Printer',
        connectionType: PrinterConnectionType.network,
        ipAddress: '192.168.1.102',
        port: 9100,
        paperSize: PrinterPaperSize.mm58,
        languageMode: PrinterLanguageMode.myanmarOnly,
        routingTarget: PrinterRoutingTarget.barDrinksOnly,
        autoPrintTrigger: AutoPrintTriggerState.onCookingStarted,
        printLogo: false, // Standard: OFF for bar
        isEnabled: true,
      ),
      const PrinterConfigModel(
        id: 'station_cashier_front',
        name: 'Cashier Counter Slip Printer',
        connectionType: PrinterConnectionType.network,
        ipAddress: '192.168.1.103',
        port: 9100,
        paperSize: PrinterPaperSize.mm80,
        languageMode: PrinterLanguageMode.dualThaiEnglish,
        routingTarget: PrinterRoutingTarget.all,
        autoPrintTrigger: AutoPrintTriggerState.onPaymentSuccess,
        printLogo: true, // Standard: ON for cashier customer receipt
        isEnabled: true,
      ),
    ];
  }
}
