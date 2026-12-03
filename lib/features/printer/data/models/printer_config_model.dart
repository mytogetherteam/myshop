enum PrinterConnectionType {
  network,
  bluetooth,
}

enum PrinterPaperSize {
  mm58,
  mm80,
}

enum PrinterLanguageMode {
  myanmarOnly,
  thaiOnly,
  englishOnly,
  dualThaiMyanmar,
  dualThaiEnglish,
  dualEnglishMyanmar,
  threeLanguages,
}

enum PrinterRoutingTarget {
  all,
  kitchenFoodOnly,
  barDrinksOnly,
}

enum AutoPrintTriggerState {
  onPaymentSuccess,
  onCookingStarted,
  onBoth,
  manualOnly,
}

class PrinterConfigModel {
  final String id;
  final String name;
  final PrinterConnectionType connectionType;
  final String ipAddress;
  final int port;
  final String? bluetoothName;
  final String? bluetoothMac;
  final PrinterPaperSize paperSize;
  final PrinterLanguageMode languageMode;
  final PrinterRoutingTarget routingTarget;
  final AutoPrintTriggerState autoPrintTrigger;
  final bool printLogo;
  final bool isEnabled;

  const PrinterConfigModel({
    required this.id,
    required this.name,
    this.connectionType = PrinterConnectionType.network,
    this.ipAddress = '192.168.1.100',
    this.port = 9100,
    this.bluetoothName,
    this.bluetoothMac,
    this.paperSize = PrinterPaperSize.mm80,
    this.languageMode = PrinterLanguageMode.dualThaiMyanmar,
    this.routingTarget = PrinterRoutingTarget.all,
    this.autoPrintTrigger = AutoPrintTriggerState.onCookingStarted,
    this.printLogo = false,
    this.isEnabled = true,
  });

  bool get isAutoPrintEnabled => autoPrintTrigger != AutoPrintTriggerState.manualOnly;

  PrinterConfigModel copyWith({
    String? id,
    String? name,
    PrinterConnectionType? connectionType,
    String? ipAddress,
    int? port,
    String? bluetoothName,
    String? bluetoothMac,
    PrinterPaperSize? paperSize,
    PrinterLanguageMode? languageMode,
    PrinterRoutingTarget? routingTarget,
    AutoPrintTriggerState? autoPrintTrigger,
    bool? printLogo,
    bool? isEnabled,
  }) {
    return PrinterConfigModel(
      id: id ?? this.id,
      name: name ?? this.name,
      connectionType: connectionType ?? this.connectionType,
      ipAddress: ipAddress ?? this.ipAddress,
      port: port ?? this.port,
      bluetoothName: bluetoothName ?? this.bluetoothName,
      bluetoothMac: bluetoothMac ?? this.bluetoothMac,
      paperSize: paperSize ?? this.paperSize,
      languageMode: languageMode ?? this.languageMode,
      routingTarget: routingTarget ?? this.routingTarget,
      autoPrintTrigger: autoPrintTrigger ?? this.autoPrintTrigger,
      printLogo: printLogo ?? this.printLogo,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'connectionType': connectionType.name,
      'ipAddress': ipAddress,
      'port': port,
      'bluetoothName': bluetoothName,
      'bluetoothMac': bluetoothMac,
      'paperSize': paperSize.name,
      'languageMode': languageMode.name,
      'routingTarget': routingTarget.name,
      'autoPrintTrigger': autoPrintTrigger.name,
      'printLogo': printLogo,
      'isEnabled': isEnabled,
    };
  }

  factory PrinterConfigModel.fromJson(Map<String, dynamic> json) {
    AutoPrintTriggerState resolvedTrigger = AutoPrintTriggerState.onCookingStarted;
    if (json['autoPrintTrigger'] != null) {
      resolvedTrigger = AutoPrintTriggerState.values.firstWhere(
        (e) => e.name == json['autoPrintTrigger'],
        orElse: () => AutoPrintTriggerState.onCookingStarted,
      );
    } else if (json['isAutoPrintEnabled'] == false) {
      resolvedTrigger = AutoPrintTriggerState.manualOnly;
    }

    final isCashier = json['routingTarget'] == 'all' ||
        (json['name']?.toString().toLowerCase().contains('cashier') ?? false);

    return PrinterConfigModel(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Thermal Printer',
      connectionType: PrinterConnectionType.values.firstWhere(
        (e) => e.name == json['connectionType'],
        orElse: () => PrinterConnectionType.network,
      ),
      ipAddress: json['ipAddress']?.toString() ?? '192.168.1.100',
      port: (json['port'] as num?)?.toInt() ?? 9100,
      bluetoothName: json['bluetoothName']?.toString(),
      bluetoothMac: json['bluetoothMac']?.toString(),
      paperSize: PrinterPaperSize.values.firstWhere(
        (e) => e.name == json['paperSize'],
        orElse: () => PrinterPaperSize.mm80,
      ),
      languageMode: PrinterLanguageMode.values.firstWhere(
        (e) => e.name == json['languageMode'],
        orElse: () => PrinterLanguageMode.dualThaiMyanmar,
      ),
      routingTarget: PrinterRoutingTarget.values.firstWhere(
        (e) => e.name == json['routingTarget'],
        orElse: () => PrinterRoutingTarget.all,
      ),
      autoPrintTrigger: resolvedTrigger,
      printLogo: json['printLogo'] != null ? json['printLogo'] == true : isCashier,
      isEnabled: json['isEnabled'] != false,
    );
  }

  int get paperWidthDots => paperSize == PrinterPaperSize.mm58 ? 384 : 576;
}
