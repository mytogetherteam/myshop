import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';
import '../../data/models/printer_config_model.dart';
import '../../data/services/printer_storage_service.dart';
import '../../data/services/thermal_printer_manager.dart';

class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  final PrinterStorageService _storage = PrinterStorageService.instance;
  final ThermalPrinterManager _manager = ThermalPrinterManager.instance;

  List<PrinterConfigModel> _printers = [];
  bool _isLoading = true;
  String? _testingPrinterId;
  bool _isTestingAll = false;

  @override
  void initState() {
    super.initState();
    _loadPrinters();
  }

  Future<void> _loadPrinters() async {
    setState(() => _isLoading = true);
    final list = await _storage.getPrinters();
    if (mounted) {
      setState(() {
        _printers = list;
        _isLoading = false;
      });
    }
  }

  int get _bluetoothPrinterCount => _printers
      .where((p) => p.isEnabled && p.connectionType == PrinterConnectionType.bluetooth)
      .length;

  Future<void> _handleTestPrint(PrinterConfigModel config, AppLocalizations? t) async {
    setState(() => _testingPrinterId = config.id);
    HapticFeedback.mediumImpact();

    try {
      await _manager.testPrint(config);
      if (mounted) {
        AppDialog.showToast(
          context,
          '${config.name}: ${t?.translate('printer_test_success') ?? 'Test print sent successfully!'}',
        );
      }
    } catch (e) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.error),
                const SizedBox(width: 8),
                Text(
                  'Print Error',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ],
            ),
            content: Text(
              config.connectionType == PrinterConnectionType.bluetooth
                  ? 'Could not print to "${config.name}":\n\n${e.toString().replaceAll("Exception: ", "")}\n\n💡 Please check that the Bluetooth printer is powered ON, paired in Android Bluetooth Settings, and within range.'
                  : 'Could not reach "${config.name}":\n\n${e.toString().replaceAll("Exception: ", "")}\n\n💡 Please check that the printer is powered ON and connected to the same Wi-Fi network.',
              style: GoogleFonts.poppins(fontSize: 13, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('OK', style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: AppColors.primary)),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _testingPrinterId = null);
    }
  }

  Future<void> _handleTestAll(AppLocalizations? t) async {
    setState(() => _isTestingAll = true);
    HapticFeedback.heavyImpact();

    try {
      final dummy = _manager.testPrint;
      for (final p in _printers.where((p) => p.isEnabled)) {
        await dummy(p).catchError((_) {});
      }
      if (mounted) {
        AppDialog.showToast(
          context,
          t?.translate('printer_test_success') ?? 'Test print dispatched to all enabled printers.',
        );
      }
    } finally {
      if (mounted) setState(() => _isTestingAll = false);
    }
  }

  Future<void> _handleApplyPresets(AppLocalizations? t) async {
    final presets = _storage.getDefaultPresets();
    await _storage.applyPresets(presets);
    await _loadPrinters();
    if (mounted) {
      AppDialog.showToast(
        context,
        t?.translate('printer_test_success') ?? '3 standard stations applied (Kitchen, Bar, Cashier).',
      );
    }
  }

  void _confirmDelete(PrinterConfigModel printer, AppLocalizations? t) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline_rounded, color: AppColors.error, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                t?.translate('printer_delete_confirm_title') ?? 'Delete Printer Station',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Text(
          '${printer.name}\n\n${t?.translate('printer_delete_confirm_desc') ?? 'Are you sure you want to remove this printer station? You can add it again anytime.'}',
          style: GoogleFonts.poppins(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              t?.translate('cancel') ?? 'Cancel',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w500, color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _storage.deletePrinter(printer.id);
              _loadPrinters();
            },
            child: Text(
              t?.translate('delete') ?? 'Delete',
              style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _openEditDialog([PrinterConfigModel? existing]) {
    final t = AppLocalizations.of(context);

    // Enforce maximum 3 printers check
    if (existing == null && _printers.length >= PrinterStorageService.maxPrinters) {
      AppDialog.showToast(
        context,
        t?.translate('printer_max_limit_alert') ??
            'Maximum limit reached. You can configure up to 3 printer stations (e.g. Kitchen, Bar, Cashier).',
        isError: true,
      );
      return;
    }

    final nameController = TextEditingController(
      text: existing?.name ?? 'Kitchen Food Printer',
    );
    final ipController = TextEditingController(text: existing?.ipAddress ?? '192.168.1.101');
    final portController = TextEditingController(text: existing?.port.toString() ?? '9100');
    final btNameController = TextEditingController(text: existing?.bluetoothName ?? '');
    final btMacController = TextEditingController(text: existing?.bluetoothMac ?? '');

    PrinterConnectionType connectionType = existing?.connectionType ?? PrinterConnectionType.network;
    PrinterPaperSize paperSize = existing?.paperSize ?? PrinterPaperSize.mm80;
    PrinterLanguageMode languageMode = existing?.languageMode ?? PrinterLanguageMode.dualThaiMyanmar;
    PrinterRoutingTarget routingTarget = existing?.routingTarget ?? PrinterRoutingTarget.all;
    AutoPrintTriggerState autoPrintTrigger = existing?.autoPrintTrigger ?? AutoPrintTriggerState.onCookingStarted;
    bool printLogo = existing?.printLogo ?? (existing == null ? false : existing.printLogo);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Drag Handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            existing == null
                                ? '${t?.translate('printer_modal_add_title') ?? 'Add Printer Station'} (${_printers.length + 1}/3)'
                                : (t?.translate('printer_modal_edit_title') ?? 'Edit Printer Station'),
                            style: GoogleFonts.poppins(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          Text(
                            'Max 3 stations (e.g. Kitchen, Bar, Cashier)',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Quick preset pre-fills when adding new printer
                  if (existing == null) ...[
                    Text(
                      'Quick Presets:',
                      style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.restaurant_rounded, size: 14, color: AppColors.primary),
                            label: Text(
                              t?.translate('printer_quick_kitchen') ?? 'Kitchen Food',
                              style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            backgroundColor: AppColors.primary.withValues(alpha: 0.08),
                            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.3)),
                            onPressed: () {
                              setModalState(() {
                                nameController.text = 'Kitchen Food Printer';
                                connectionType = PrinterConnectionType.network;
                                ipController.text = '192.168.1.101';
                                portController.text = '9100';
                                paperSize = PrinterPaperSize.mm80;
                                routingTarget = PrinterRoutingTarget.kitchenFoodOnly;
                                autoPrintTrigger = AutoPrintTriggerState.onCookingStarted;
                                printLogo = false;
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            avatar: const Icon(Icons.local_bar_rounded, size: 14, color: Color(0xFF0284C7)),
                            label: Text(
                              t?.translate('printer_quick_bar') ?? 'Drinks Bar',
                              style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            backgroundColor: const Color(0xFF0284C7).withValues(alpha: 0.08),
                            side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                            onPressed: () {
                              setModalState(() {
                                nameController.text = 'Drinks Bar Printer';
                                connectionType = PrinterConnectionType.network;
                                ipController.text = '192.168.1.102';
                                portController.text = '9100';
                                paperSize = PrinterPaperSize.mm58;
                                routingTarget = PrinterRoutingTarget.barDrinksOnly;
                                autoPrintTrigger = AutoPrintTriggerState.onCookingStarted;
                                printLogo = false;
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            avatar: const Icon(Icons.receipt_long_rounded, size: 14, color: Color(0xFF059669)),
                            label: Text(
                              t?.translate('printer_quick_cashier') ?? 'Cashier Slip',
                              style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            backgroundColor: const Color(0xFF059669).withValues(alpha: 0.08),
                            side: BorderSide(color: const Color(0xFF059669).withValues(alpha: 0.3)),
                            onPressed: () {
                              setModalState(() {
                                nameController.text = 'Cashier Counter Slip Printer';
                                connectionType = PrinterConnectionType.network;
                                ipController.text = '192.168.1.103';
                                portController.text = '9100';
                                paperSize = PrinterPaperSize.mm80;
                                routingTarget = PrinterRoutingTarget.all;
                                autoPrintTrigger = AutoPrintTriggerState.onPaymentSuccess;
                                printLogo = true;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Station Name
                  TextField(
                    controller: nameController,
                    style: GoogleFonts.poppins(fontSize: 14),
                    decoration: InputDecoration(
                      labelText: t?.translate('printer_station_name') ?? 'Station Name',
                      hintText: 'e.g. Main Kitchen Food Station',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primary, width: 2),
                      ),
                      prefixIcon: const Icon(Icons.print_rounded, color: AppColors.primary),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Connection Type Toggle
                  Text(
                    t?.translate('printer_connection_type') ?? 'Connection Type',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.wifi_rounded,
                                size: 16,
                                color: connectionType == PrinterConnectionType.network ? Colors.white : Colors.black87,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'WiFi / LAN (9100)',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: connectionType == PrinterConnectionType.network ? Colors.white : Colors.black87,
                                ),
                              ),
                            ],
                          ),
                          selected: connectionType == PrinterConnectionType.network,
                          selectedColor: AppColors.primary,
                          onSelected: (val) {
                            if (val) setModalState(() => connectionType = PrinterConnectionType.network);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.bluetooth_rounded,
                                size: 16,
                                color: connectionType == PrinterConnectionType.bluetooth ? Colors.white : Colors.black87,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Bluetooth SPP',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: connectionType == PrinterConnectionType.bluetooth ? Colors.white : Colors.black87,
                                ),
                              ),
                            ],
                          ),
                          selected: connectionType == PrinterConnectionType.bluetooth,
                          selectedColor: AppColors.primary,
                          onSelected: (val) {
                            if (val) setModalState(() => connectionType = PrinterConnectionType.bluetooth);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Network vs Bluetooth inputs
                  if (connectionType == PrinterConnectionType.network) ...[
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: ipController,
                            keyboardType: TextInputType.datetime,
                            style: GoogleFonts.poppins(fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'IP Address',
                              hintText: '192.168.1.100',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: AppColors.primary, width: 2),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: portController,
                            keyboardType: TextInputType.number,
                            style: GoogleFonts.poppins(fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'Port',
                              hintText: '9100',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: AppColors.primary, width: 2),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(
                          Icons.bluetooth_searching_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        label: Text(
                          'Select Paired Bluetooth Printer',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: AppColors.primary, width: 1.4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          try {
                            final devices =
                                await _manager.getPairedBluetoothPrinters();
                            if (!ctx.mounted) return;
                            if (devices.isEmpty) {
                              AppDialog.showToast(
                                ctx,
                                'No paired Bluetooth devices found. Pair your printer in Android Bluetooth Settings first.',
                                isError: true,
                              );
                              return;
                            }
                            final selected =
                                await showModalBottomSheet<PairedBluetoothDevice>(
                              context: ctx,
                              backgroundColor:
                                  isDark ? const Color(0xFF1E293B) : Colors.white,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(20),
                                ),
                              ),
                              builder: (sheetCtx) => SafeArea(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(height: 12),
                                    Container(
                                      width: 36,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade400,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        14,
                                        20,
                                        8,
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.bluetooth_connected_rounded,
                                            color: AppColors.primary,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Paired Bluetooth Devices',
                                            style: GoogleFonts.poppins(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxHeight: 320,
                                      ),
                                      child: ListView.separated(
                                        shrinkWrap: true,
                                        itemCount: devices.length,
                                        separatorBuilder: (_, __) =>
                                            const Divider(height: 1),
                                        itemBuilder: (_, idx) {
                                          final dev = devices[idx];
                                          return ListTile(
                                            leading: CircleAvatar(
                                              backgroundColor: dev.isPrinter
                                                  ? AppColors.primary
                                                      .withValues(alpha: 0.14)
                                                  : Colors.grey
                                                      .withValues(alpha: 0.14),
                                              child: Icon(
                                                dev.isPrinter
                                                    ? Icons.print_rounded
                                                    : Icons.bluetooth_rounded,
                                                size: 18,
                                                color: dev.isPrinter
                                                    ? AppColors.primary
                                                    : Colors.grey.shade600,
                                              ),
                                            ),
                                            title: Text(
                                              dev.name,
                                              style: GoogleFonts.poppins(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            subtitle: Text(
                                              dev.mac,
                                              style: GoogleFonts.poppins(
                                                fontSize: 11.5,
                                                color: Colors.grey.shade500,
                                              ),
                                            ),
                                            trailing: dev.isPrinter
                                                ? Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.primary
                                                          .withValues(
                                                        alpha: 0.12,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        8,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      'Printer',
                                                      style:
                                                          GoogleFonts.poppins(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color:
                                                            AppColors.primary,
                                                      ),
                                                    ),
                                                  )
                                                : null,
                                            onTap: () =>
                                                Navigator.pop(sheetCtx, dev),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ),
                              ),
                            );
                            if (selected != null) {
                              setModalState(() {
                                btNameController.text = selected.name;
                                btMacController.text = selected.mac;
                              });
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              AppDialog.showToast(
                                ctx,
                                e.toString().replaceAll('Exception: ', ''),
                                isError: true,
                              );
                            }
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: btNameController,
                      style: GoogleFonts.poppins(fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Bluetooth Name / Model',
                        hintText: 'e.g. XP-P300 / MTP-II',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.primary, width: 2),
                        ),
                        prefixIcon: const Icon(Icons.bluetooth_rounded, color: AppColors.primary),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: btMacController,
                      style: GoogleFonts.poppins(fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'MAC Address (Auto-filled from paired list)',
                        hintText: '00:11:22:33:44:55',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),

                  // Paper Size
                  Text(
                    t?.translate('printer_paper_size') ?? 'Paper Size',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              '80mm (Kitchen Standard)',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: paperSize == PrinterPaperSize.mm80 ? Colors.white : Colors.black87,
                              ),
                            ),
                          ),
                          selected: paperSize == PrinterPaperSize.mm80,
                          selectedColor: AppColors.primary,
                          onSelected: (val) {
                            if (val) setModalState(() => paperSize = PrinterPaperSize.mm80);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              '58mm (Receipt Compact)',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: paperSize == PrinterPaperSize.mm58 ? Colors.white : Colors.black87,
                              ),
                            ),
                          ),
                          selected: paperSize == PrinterPaperSize.mm58,
                          selectedColor: AppColors.primary,
                          onSelected: (val) {
                            if (val) setModalState(() => paperSize = PrinterPaperSize.mm58);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Language Mode
                  Text(
                    t?.translate('printer_language_mode') ?? 'Language Mode',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PrinterLanguageMode>(
                    value: languageMode,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: PrinterLanguageMode.dualThaiMyanmar,
                        child: Text('🇹🇭 + 🇲🇲 Dual: Thai + Myanmar', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.dualEnglishMyanmar,
                        child: Text('🇬🇧 + 🇲🇲 Dual: English + Myanmar', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.dualThaiEnglish,
                        child: Text('🇹🇭 + 🇬🇧 Dual: Thai + English', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.myanmarOnly,
                        child: Text('🇲🇲 Myanmar Only', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.thaiOnly,
                        child: Text('🇹🇭 Thai Only', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.englishOnly,
                        child: Text('🇬🇧 English Only', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                      DropdownMenuItem(
                        value: PrinterLanguageMode.threeLanguages,
                        child: Text('🌐 All 3 Languages', style: GoogleFonts.poppins(fontSize: 13)),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setModalState(() => languageMode = val);
                    },
                  ),
                  const SizedBox(height: 14),

                  // Category Routing
                  Text(
                    t?.translate('printer_routing_target') ?? 'Category Routing',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PrinterRoutingTarget>(
                    value: routingTarget,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: PrinterRoutingTarget.all,
                        child: Text(
                          '🍽️ ${t?.translate('printer_tag_all_items') ?? 'All Items (Full Order)'}',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                      DropdownMenuItem(
                        value: PrinterRoutingTarget.kitchenFoodOnly,
                        child: Text(
                          '🍳 ${t?.translate('printer_tag_food_only') ?? 'Kitchen Food Only'}',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                      DropdownMenuItem(
                        value: PrinterRoutingTarget.barDrinksOnly,
                        child: Text(
                          '🍹 ${t?.translate('printer_tag_drinks_only') ?? 'Bar & Drinks Only'}',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setModalState(() => routingTarget = val);
                    },
                  ),
                  const SizedBox(height: 14),

                  // Auto Print Trigger
                  Text(
                    t?.translate('printer_auto_trigger') ?? 'Auto-Print Trigger',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<AutoPrintTriggerState>(
                    value: autoPrintTrigger,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: AutoPrintTriggerState.onCookingStarted,
                        child: Text(
                          '🔥 ${t?.translate('printer_trigger_cooking') ?? 'Preparing Started'} (Kitchen Standard)',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                      DropdownMenuItem(
                        value: AutoPrintTriggerState.onPaymentSuccess,
                        child: Text(
                          '💵 ${t?.translate('printer_trigger_payment') ?? 'Payment Success'} (Cashier Standard)',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                      DropdownMenuItem(
                        value: AutoPrintTriggerState.onBoth,
                        child: Text(
                          '⚡ ${t?.translate('printer_trigger_both') ?? 'Payment & Preparing'}',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                      DropdownMenuItem(
                        value: AutoPrintTriggerState.manualOnly,
                        child: Text(
                          '🖐️ ${t?.translate('printer_trigger_manual') ?? 'Manual Print Only'}',
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setModalState(() => autoPrintTrigger = val);
                    },
                  ),
                  const SizedBox(height: 14),

                  // Print Logo Toggle
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade200),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SwitchListTile(
                      title: Text(
                        t?.translate('printer_print_logo') ?? 'Print MyTogether Logo',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      subtitle: Text(
                        t?.translate('printer_print_logo_sub') ?? 'Recommended: ON for Cashier, OFF for Kitchen/Bar to save paper',
                        style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
                      ),
                      value: printLogo,
                      activeColor: AppColors.primary,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      onChanged: (val) => setModalState(() => printLogo = val),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Save Button with AppColors.primaryGradient
                  Container(
                    width: double.infinity,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () async {
                        final newConfig = PrinterConfigModel(
                          id: existing?.id ?? 'printer_${DateTime.now().millisecondsSinceEpoch}',
                          name: nameController.text.trim().isNotEmpty
                              ? nameController.text.trim()
                              : 'Kitchen Food Printer',
                          connectionType: connectionType,
                          ipAddress: ipController.text.trim(),
                          port: int.tryParse(portController.text.trim()) ?? 9100,
                          bluetoothName: btNameController.text.trim(),
                          bluetoothMac: btMacController.text.trim(),
                          paperSize: paperSize,
                          languageMode: languageMode,
                          routingTarget: routingTarget,
                          autoPrintTrigger: autoPrintTrigger,
                          printLogo: printLogo,
                          isEnabled: existing?.isEnabled ?? true,
                        );

                        if (existing == null) {
                          await _storage.addPrinter(newConfig);
                        } else {
                          await _storage.updatePrinter(newConfig);
                        }
                        if (mounted) {
                          Navigator.pop(ctx);
                          _loadPrinters();
                        }
                      },
                      child: Text(
                        t?.translate('printer_save_config') ?? 'Save Printer Configuration',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          t?.translate('printer_screen_title') ?? 'Thermal Printers',
          style: GoogleFonts.poppins(
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        actions: [
          if (_printers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: _isTestingAll ? null : () => _handleTestAll(t),
                icon: _isTestingAll
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                      )
                    : const Icon(Icons.print_outlined, size: 18),
                label: Text(
                  t?.translate('printer_test_all') ?? 'Test All',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: _loadPrinters,
              color: AppColors.primary,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Bluetooth Concurrency Warning Card (if > 1 Bluetooth printer enabled)
                  if (_bluetoothPrinterCount > 1) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Bluetooth Notice: Multiple Bluetooth printers active. For reliable multi-station printing across kitchen and cashier, WiFi/LAN (Port 9100) is strongly recommended.',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                height: 1.4,
                                color: const Color(0xFF92400E),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Overview Banner with AppColors.primaryGradient
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.print_rounded, color: Colors.white, size: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                t?.translate('printer_banner_title') ?? 'Multi-Station Kitchen Printing',
                                style: GoogleFonts.poppins(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          t?.translate('printer_banner_desc') ??
                              'Simultaneous printing across Kitchen, Bar, and Cashier stations with 58mm/80mm paper and multi-language auto-translation.',
                          style: GoogleFonts.poppins(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _buildInfoBadge('58mm & 80mm ESC-POS'),
                            _buildInfoBadge('WiFi LAN & Bluetooth'),
                            _buildInfoBadge('Multi-Language'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Section Header: Configured Stations (X/3)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${t?.translate('printer_configured_stations') ?? 'CONFIGURED STATIONS'} (${_printers.length}/3)',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFF64748B),
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (_printers.length >= PrinterStorageService.maxPrinters) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFF59E0B)),
                              ),
                              child: Text(
                                t?.translate('printer_max_tag') ?? 'Max 3/3',
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_printers.length < PrinterStorageService.maxPrinters)
                        TextButton.icon(
                          onPressed: () => _openEditDialog(),
                          icon: const Icon(Icons.add_rounded, size: 16, color: AppColors.primary),
                          label: Text(
                            t?.translate('printer_add_station') ?? 'Add Printer',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Default Blank State (Empty)
                  if (_printers.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          style: BorderStyle.solid,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.primary.withValues(alpha: 0.12),
                                  AppColors.secondary.withValues(alpha: 0.12),
                                ],
                              ),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.print_outlined,
                              size: 44,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            t?.translate('printer_empty_title') ?? 'No thermal printers configured yet',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isDark ? Colors.white : const Color(0xFF1E293B),
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            t?.translate('printer_empty_desc') ??
                                'Connect up to 3 thermal printer stations (Kitchen, Bar, Cashier) for automated ticket and receipt printing.',
                            style: GoogleFonts.poppins(
                              color: Colors.grey.shade500,
                              fontSize: 12,
                              height: 1.4,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),

                          // Add Button
                          Container(
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.3),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => _openEditDialog(),
                              icon: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
                              label: Text(
                                t?.translate('printer_add_station') ?? 'Add Printer',
                                style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Quick Preset Button
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: AppColors.primary),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                            ),
                            onPressed: () => _handleApplyPresets(t),
                            icon: const Icon(Icons.layers_outlined, size: 16),
                            label: Text(
                              t?.translate('printer_preset_stations') ?? 'Preset 3 Stations',
                              style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._printers.map((printer) => _buildPrinterCard(printer, t, isDark)),
                ],
              ),
            ),
    );
  }

  Widget _buildInfoBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildPrinterCard(PrinterConfigModel printer, AppLocalizations? t, bool isDark) {
    final isTesting = _testingPrinterId == printer.id;
    final isLan = printer.connectionType == PrinterConnectionType.network;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: printer.isEnabled
              ? (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))
              : Colors.grey.shade300,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: printer.isEnabled
                        ? LinearGradient(
                            colors: [
                              AppColors.primary.withValues(alpha: 0.14),
                              AppColors.secondary.withValues(alpha: 0.14),
                            ],
                          )
                        : null,
                    color: printer.isEnabled ? null : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isLan ? Icons.wifi_rounded : Icons.bluetooth_rounded,
                    color: printer.isEnabled ? AppColors.primary : Colors.grey,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        printer.name,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: printer.isEnabled
                              ? (isDark ? Colors.white : const Color(0xFF1E293B))
                              : Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isLan
                            ? 'IP: ${printer.ipAddress}:${printer.port}'
                            : 'BT: ${printer.bluetoothName ?? printer.bluetoothMac ?? "Paired Device"}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: printer.isEnabled,
                  activeColor: AppColors.primary,
                  onChanged: (val) async {
                    final updated = printer.copyWith(isEnabled: val);
                    await _storage.updatePrinter(updated);
                    _loadPrinters();
                  },
                ),
              ],
            ),
            const Divider(height: 20),

            // Badges row
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildTag(
                  printer.paperSize == PrinterPaperSize.mm80 ? '80mm (Wide)' : '58mm (Receipt)',
                  const Color(0xFF0284C7),
                ),
                _buildTag(_resolveLangTag(printer.languageMode), const Color(0xFF9333EA)),
                _buildTag(_resolveRouteTag(printer.routingTarget, t), const Color(0xFF0D9488)),
                _buildTag(_resolveTriggerTag(printer.autoPrintTrigger, t), const Color(0xFFEA580C)),
                _buildTag(
                  printer.printLogo ? '🏷️ Logo: ON' : '🏷️ Logo: OFF',
                  printer.printLogo ? const Color(0xFF4F46E5) : Colors.grey,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Card Bottom Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: () => _openEditDialog(printer),
                  icon: const Icon(Icons.edit_outlined, size: 20, color: Colors.grey),
                  tooltip: 'Edit Settings',
                ),
                IconButton(
                  onPressed: () => _confirmDelete(printer, t),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.error),
                  tooltip: 'Delete Printer',
                ),
                const SizedBox(width: 8),
                Container(
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: isTesting ? null : () => _handleTestPrint(printer, t),
                    icon: isTesting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.print_rounded, size: 16),
                    label: Text(
                      t?.translate('printer_test_print') ?? 'Test Print',
                      style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTag(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(color: color, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }

  String _resolveLangTag(PrinterLanguageMode mode) {
    switch (mode) {
      case PrinterLanguageMode.dualThaiMyanmar:
        return '🇹🇭+🇲🇲 TH+MM';
      case PrinterLanguageMode.dualEnglishMyanmar:
        return '🇬🇧+🇲🇲 EN+MM';
      case PrinterLanguageMode.dualThaiEnglish:
        return '🇹🇭+🇬🇧 TH+EN';
      case PrinterLanguageMode.myanmarOnly:
        return '🇲🇲 MM Only';
      case PrinterLanguageMode.thaiOnly:
        return '🇹🇭 TH Only';
      case PrinterLanguageMode.englishOnly:
        return '🇬🇧 EN Only';
      case PrinterLanguageMode.threeLanguages:
        return '🌐 All 3';
    }
  }

  String _resolveRouteTag(PrinterRoutingTarget target, AppLocalizations? t) {
    switch (target) {
      case PrinterRoutingTarget.all:
        return '🍽️ ${t?.translate('printer_tag_all_items') ?? 'All Items'}';
      case PrinterRoutingTarget.kitchenFoodOnly:
        return '🍳 ${t?.translate('printer_tag_food_only') ?? 'Kitchen Food'}';
      case PrinterRoutingTarget.barDrinksOnly:
        return '🍹 ${t?.translate('printer_tag_drinks_only') ?? 'Bar & Drinks'}';
    }
  }

  String _resolveTriggerTag(AutoPrintTriggerState trigger, AppLocalizations? t) {
    switch (trigger) {
      case AutoPrintTriggerState.onCookingStarted:
        return '🔥 ${t?.translate('printer_trigger_cooking') ?? 'Preparing Started'}';
      case AutoPrintTriggerState.onPaymentSuccess:
        return '💵 ${t?.translate('printer_trigger_payment') ?? 'Payment Success'}';
      case AutoPrintTriggerState.onBoth:
        return '⚡ ${t?.translate('printer_trigger_both') ?? 'Both States'}';
      case AutoPrintTriggerState.manualOnly:
        return '🖐️ ${t?.translate('printer_trigger_manual') ?? 'Manual Only'}';
    }
  }
}
