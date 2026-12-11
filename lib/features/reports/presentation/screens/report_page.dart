import 'dart:ui';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/presentation/widgets/skeleton.dart';
import 'package:my_shop/features/reports/presentation/widgets/revenue_card.dart';
import 'package:my_shop/features/reports/presentation/widgets/best_seller_tile.dart';
import 'package:my_shop/features/reports/presentation/widgets/order_history_item.dart';
import 'package:my_shop/features/reports/presentation/screens/all_order_history_screen.dart';
import 'package:my_shop/features/reports/presentation/screens/daily_settlement_ledger_screen.dart';
import 'package:my_shop/features/reports/presentation/screens/top_selling_items_screen.dart';
import 'package:my_shop/core/presentation/widgets/gradient_widgets.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:intl/intl.dart';
import 'package:calendar_date_picker2/calendar_date_picker2.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/features/orders/presentation/screens/order_detail_screen.dart';
import 'package:my_shop/features/orders/data/services/order_service.dart';
import 'package:my_shop/features/printer/data/services/printer_storage_service.dart';
import 'package:my_shop/features/printer/data/services/thermal_printer_manager.dart';
import 'package:my_shop/core/presentation/widgets/custom_loading_indicator.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';
import '../../data/models/report_model.dart';
import '../../data/services/report_service.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});

  @override
  State<ReportPage> createState() => ReportPageState();
}

class ReportPageState extends State<ReportPage>
    with AutomaticKeepAliveClientMixin {
  final ReportService _reportService = ReportService();

  bool _isLoading = true;
  bool _isPrintingZReport = false;
  // 0: Today, 1: Yesterday, 2: This Week, 3: This Month, 4: Custom
  int _selectedFilterIndex = 0;
  DateTimeRange? _selectedDateRange;

  SalesSummaryModel? _summary;
  List<BestSellerModel> _bestSellers = [];
  List<OrderHistoryModel> _orderHistory = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDateRange = DateTimeRange(
      start: DateTime(now.year, now.month, now.day),
      end: now,
    );
    _loadData();
  }

  Future<void> refresh() async {
    await _loadData();
  }

  String _tr(AppLocalizations? t, String key, String fallback) {
    final raw = t?.translate(key);
    return (raw == null || raw == key) ? fallback : raw;
  }

  ({DateTime start, DateTime end}) _currentRange() {
    final now = DateTime.now();
    DateTime start;
    DateTime end = now;

    switch (_selectedFilterIndex) {
      case 0: // Today
        start = DateTime(now.year, now.month, now.day);
        break;
      case 1: // Yesterday
        start = DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 1));
        end = DateTime(now.year, now.month, now.day)
            .subtract(const Duration(seconds: 1));
        break;
      case 2: // This Week (rolling 7 days including today)
        start = DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 6));
        break;
      case 3: // This Month (1st of current month to today)
        start = DateTime(now.year, now.month, 1);
        break;
      case 4: // Custom
        if (_selectedDateRange != null) {
          start = _selectedDateRange!.start;
          end = _selectedDateRange!.end;
        } else {
          start = DateTime(now.year, now.month, now.day);
        }
        break;
      default:
        start = DateTime(now.year, now.month, now.day);
    }
    return (start: start, end: end);
  }

  String _formatDateRangeLabel() {
    final range = _currentRange();
    if (range.start.year == range.end.year &&
        range.start.month == range.end.month &&
        range.start.day == range.end.day) {
      return DateFormat('dd MMM yyyy').format(range.start);
    }
    return '${DateFormat('dd MMM').format(range.start)} - ${DateFormat('dd MMM yyyy').format(range.end)}';
  }

  Future<void> _navigateToOrder(int orderId) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CustomLoadingIndicator(size: 40, color: Colors.white),
      ),
    );

    final order = await OrderService().getOrderDetail(orderId.toString());

    if (mounted) {
      Navigator.pop(context);
      if (order != null) {
        await Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) =>
                OrderDetailScreen(order: order),
            transitionsBuilder: (context, animation, secondaryAnimation, child) {
              const begin = Offset(1.0, 0.0);
              const end = Offset.zero;
              const curve = Curves.easeOut;
              var tween =
                  Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
              return SlideTransition(
                  position: animation.drive(tween), child: child);
            },
            reverseTransitionDuration: Duration.zero,
          ),
        );
      } else {
        AppDialog.showToast(
          context,
          _tr(
            AppLocalizations.of(context),
            'could_not_find_order_details',
            'Could not find order details.',
          ),
          isError: true,
        );
      }
    }
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _isLoading = true);

    final range = _currentRange();

    try {
      final results = await Future.wait([
        _reportService.getSummary(start: range.start, end: range.end),
        _reportService.getBestSellers(start: range.start, end: range.end),
        _reportService.getOrders(start: range.start, end: range.end),
      ]);

      if (mounted) {
        setState(() {
          _summary = results[0] as SalesSummaryModel?;
          _bestSellers = results[1] as List<BestSellerModel>;
          _orderHistory = results[2] as List<OrderHistoryModel>;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _copyReportSummary() async {
    final s = _summary;
    if (s == null) return;
    final t = AppLocalizations.of(context);
    final fmt = NumberFormat('#,##0.00');
    final rangeLabel = _formatDateRangeLabel();
    final showCod = s.codEnabled ||
        s.paymentSplit.codAmount > 0 ||
        s.paymentSplit.codCount > 0;
    final lines = <String>[
      '=== SALES REPORT ($rangeLabel) ===',
      'Gross Food Sales : ฿${fmt.format(s.grossFoodSales)}',
      'Deductions       : -฿${fmt.format(s.totalDeductions)}',
      'Net Payout       : ฿${fmt.format(s.netPayout)}',
      '--------------------------------',
      'Orders           : ${s.orders} (Completed: ${s.completedOrders}, Cancelled: ${s.cancelledCount})',
      'Avg Order Value  : ฿${fmt.format(s.avgOrderValue)}',
      'Items Sold       : ${s.itemsSold}',
      '--------------------------------',
      if (showCod)
        'Cash (COD)       : ฿${fmt.format(s.paymentSplit.codAmount)} (${s.paymentSplit.codCount})',
      'QR / Online      : ฿${fmt.format(s.paymentSplit.qrOnlineAmount)} (${s.paymentSplit.qrOnlineCount})',
      'Delivery         : ฿${fmt.format(s.orderTypeSplit.deliveryAmount)} (${s.orderTypeSplit.deliveryCount})',
      'Pick-Up          : ฿${fmt.format(s.orderTypeSplit.pickupAmount)} (${s.orderTypeSplit.pickupCount})',
      if (s.cancelBreakdown.lostRevenue > 0)
        'Cancelled Loss   : -฿${fmt.format(s.cancelBreakdown.lostRevenue)}',
      if (s.peakHour != null)
        'Peak Hour        : ${s.peakHour!.label} (${s.peakHour!.orders} orders)',
    ];
    if (_bestSellers.isNotEmpty) {
      lines.add('--------------------------------');
      lines.add('Top Items:');
      for (int i = 0; i < _bestSellers.length; i++) {
        final item = _bestSellers[i];
        final revPart = item.revenue > 0
            ? ' (฿${NumberFormat('#,##0').format(item.revenue)})'
            : '';
        lines.add('${i + 1}. ${item.name} x${item.soldCount}$revPart');
      }
    }

    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) {
      AppDialog.showToast(
        context,
        _tr(t, 'summary_copied', 'Sales summary copied to clipboard'),
      );
    }
  }

  Future<void> _printZReport() async {
    final s = _summary;
    if (s == null || _isPrintingZReport) return;
    final t = AppLocalizations.of(context);
    setState(() => _isPrintingZReport = true);

    try {
      final fmt = NumberFormat('#,##0.00');
      final rangeLabel = _formatDateRangeLabel();
      final showCod = s.codEnabled ||
          s.paymentSplit.codAmount > 0 ||
          s.paymentSplit.codCount > 0;
      final lines = <String>[
        '================================',
        '       SALES Z-REPORT           ',
        rangeLabel,
        '================================',
        'Gross Food  : THB ${fmt.format(s.grossFoodSales)}',
        'Deductions  : -THB ${fmt.format(s.totalDeductions)}',
        'NET PAYOUT  : THB ${fmt.format(s.netPayout)}',
        '--------------------------------',
        'Total Orders: ${s.orders}',
        'Completed   : ${s.completedOrders}',
        'Cancelled   : ${s.cancelledCount}',
        'Items Sold  : ${s.itemsSold}',
        'Avg Order   : THB ${fmt.format(s.avgOrderValue)}',
        '--------------------------------',
        if (showCod)
          'Cash (COD)  : THB ${fmt.format(s.paymentSplit.codAmount)} (${s.paymentSplit.codCount})',
        'QR / Online : THB ${fmt.format(s.paymentSplit.qrOnlineAmount)} (${s.paymentSplit.qrOnlineCount})',
        'Delivery    : THB ${fmt.format(s.orderTypeSplit.deliveryAmount)} (${s.orderTypeSplit.deliveryCount})',
        'Pick-Up     : THB ${fmt.format(s.orderTypeSplit.pickupAmount)} (${s.orderTypeSplit.pickupCount})',
        if (s.peakHour != null) 'Peak Hour   : ${s.peakHour!.label}',
        if (s.cancelBreakdown.lostRevenue > 0)
          'Cancel Loss : -THB ${fmt.format(s.cancelBreakdown.lostRevenue)}',
        '--------------------------------',
        'Printed: ${DateFormat('dd MMM yyyy HH:mm').format(DateTime.now())}',
        '================================',
      ];
      final report = await ThermalPrinterManager.instance.printZReportLines(lines);
      if (!mounted) return;
      if (report.totalPrinters == 0) {
        AppDialog.showToast(
          context,
          _tr(t, 'z_report_no_printer', 'No enabled thermal printer found'),
          isError: true,
        );
      } else if (report.isAllSuccess) {
        AppDialog.showToast(
          context,
          _tr(t, 'z_report_printed', 'Z-Report sent to printer'),
        );
      } else {
        AppDialog.showToast(
          context,
          'Printer error: ${report.failedPrinters.values.first}',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        AppDialog.showToast(context, 'Print failed: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isPrintingZReport = false);
    }
  }

  Future<void> _showCustomDatePicker() async {
    final t = AppLocalizations.of(context);
    List<DateTime?>? results = await showModalBottomSheet<List<DateTime?>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        List<DateTime?> tempValues = _selectedDateRange != null
            ? [_selectedDateRange!.start, _selectedDateRange!.end]
            : [
                DateTime.now().subtract(const Duration(days: 6)),
                DateTime.now(),
              ];

        return StatefulBuilder(
          builder: (context, setModalState) {
            String rangeText = _tr(t, 'custom', 'Select Dates');
            if (tempValues.length == 2 &&
                tempValues[0] != null &&
                tempValues[1] != null) {
              final start = tempValues[0]!;
              final end = tempValues[1]!;
              if (start.month == end.month) {
                rangeText =
                    '${DateFormat('dd').format(start)} - ${DateFormat('dd MMM').format(end)}';
              } else {
                rangeText =
                    '${DateFormat('dd MMM').format(start)} - ${DateFormat('dd MMM').format(end)}';
              }
            }

            return Container(
              padding: EdgeInsets.only(
                top: 16,
                bottom: MediaQuery.of(context).padding.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(
                            Icons.expand_more,
                            color: Theme.of(context).textTheme.bodySmall?.color,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _tr(t, 'custom', 'Choose Revenue Period'),
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color:
                                  Theme.of(context).textTheme.bodyLarge?.color,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    rangeText,
                    style: GoogleFonts.poppins(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                    ),
                  ),
                  const SizedBox(height: 12),
                  CalendarDatePicker2(
                    config: CalendarDatePicker2Config(
                      calendarType: CalendarDatePicker2Type.range,
                      selectedDayHighlightColor: AppColors.primary,
                      selectedRangeHighlightColor:
                          AppColors.primary.withValues(alpha: 0.25),
                      dayBorderRadius: BorderRadius.circular(8),
                      centerAlignModePicker: true,
                      controlsHeight: 50,
                      dayMaxWidth: 45,
                      modePickersGap: 16,
                      disableVibration: true,
                      rangeBidirectional: true,
                      weekdayLabelTextStyle: GoogleFonts.poppins(
                        color: Theme.of(context).textTheme.bodySmall?.color,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                      controlsTextStyle: GoogleFonts.poppins(
                        color: Theme.of(context).textTheme.bodyLarge?.color,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                      dayTextStyle: GoogleFonts.poppins(
                        color: Theme.of(context).textTheme.bodyLarge?.color,
                        fontWeight: FontWeight.w400,
                      ),
                      selectedDayTextStyle: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                      todayTextStyle: GoogleFonts.poppins(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      firstDate: DateTime(2025, 1, 1),
                      lastDate: DateTime.now(),
                    ),
                    value: tempValues,
                    onValueChanged: (values) {
                      setModalState(() => tempValues = values);
                    },
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            _tr(t, 'cancel', 'Cancel').toUpperCase(),
                            style: GoogleFonts.poppins(
                              color:
                                  Theme.of(context).textTheme.bodySmall?.color,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            if (tempValues.length == 2 &&
                                tempValues[0] != null &&
                                tempValues[1] != null) {
                              Navigator.pop(context, tempValues);
                            }
                          },
                          child: const GradientText(
                            'OK',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (results != null &&
        results.length == 2 &&
        results[0] != null &&
        results[1] != null) {
      setState(() {
        _selectedDateRange = DateTimeRange(
          start: results[0]!,
          end: results[1]!,
        );
        _selectedFilterIndex = 4;
      });
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canPop = Navigator.canPop(context);

    final filterTexts = [
      _tr(t, 'today', 'Today'),
      _tr(t, 'yesterday', 'Yesterday'),
      _tr(t, 'this_week', 'This Week'),
      _tr(t, 'this_month', 'This Month'),
      _tr(t, 'custom', 'Custom'),
    ];

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7FB),
      appBar: canPop
          ? AppBar(
              titleSpacing: 0,
              title: Text(
                _tr(t, 'report', 'Reports & Analytics'),
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: Theme.of(context).textTheme.bodyLarge?.color,
                ),
              ),
              centerTitle: false,
              elevation: 0,
              scrolledUnderElevation: 0,
              backgroundColor:
                  isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7FB),
              leading: IconButton(
                icon: Icon(
                  PhosphorIconsBold.arrowLeft,
                  size: 20,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                onPressed: () => Navigator.pop(context),
              ),
              actions: _buildHeaderActions(t, isDark),
            )
          : null,
      body: SafeArea(
        top: !canPop,
        child: Column(
          children: [
            // Sleek Period Filter Strip
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: List.generate(filterTexts.length, (index) {
                          final isSelected = _selectedFilterIndex == index;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  setState(() => _selectedFilterIndex = index);
                                  if (index == 4) {
                                    _showCustomDatePicker();
                                  } else {
                                    _loadData();
                                  }
                                },
                                borderRadius: BorderRadius.circular(20),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: isSelected
                                        ? AppColors.primaryGradient
                                        : null,
                                    color: isSelected
                                        ? null
                                        : (isDark
                                            ? const Color(0xFF1E293B)
                                            : Colors.white),
                                    borderRadius: BorderRadius.circular(20),
                                    border: isSelected
                                        ? null
                                        : Border.all(
                                            color: isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFE2E8F0),
                                          ),
                                  ),
                                  child: Text(
                                    filterTexts[index],
                                    style: GoogleFonts.poppins(
                                      color: isSelected
                                          ? Colors.white
                                          : (isDark
                                              ? const Color(0xFFCBD5E1)
                                              : const Color(0xFF475569)),
                                      fontSize: 12.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                  if (!canPop) ..._buildHeaderActions(t, isDark),
                ],
              ),
            ),

            // Active Custom Range Pill
            if (_selectedFilterIndex == 4 && _selectedDateRange != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const PhosphorIcon(
                          PhosphorIconsFill.calendarCheck,
                          size: 15,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 7),
                        GestureDetector(
                          onTap: _showCustomDatePicker,
                          child: Text(
                            _formatDateRangeLabel(),
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedDateRange = null;
                              _selectedFilterIndex = 0;
                            });
                            _loadData();
                          },
                          child: Icon(
                            Icons.close,
                            size: 15,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadData,
                color: AppColors.primary,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
                  children: _isLoading
                      ? _buildSkeletons()
                      : _buildContent(isDark, t),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildHeaderActions(AppLocalizations? t, bool isDark) {
    return [
      ValueListenableBuilder<bool>(
        valueListenable: PrinterStorageService.instance.isFeatureEnabledNotifier,
        builder: (context, printerEnabled, _) {
          if (!printerEnabled) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: _buildCircleIconAction(
              tooltip: _tr(t, 'print_z_report', 'Print Z-Report'),
              isDark: isDark,
              onTap: (_isLoading || _summary == null || _isPrintingZReport)
                  ? null
                  : _printZReport,
              child: _isPrintingZReport
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      PhosphorIconsBold.printer,
                      size: 16,
                      color: AppColors.primary,
                    ),
            ),
          );
        },
      ),
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: _buildCircleIconAction(
          tooltip: _tr(t, 'copy_summary', 'Copy Summary'),
          isDark: isDark,
          onTap: (_isLoading || _summary == null) ? null : _copyReportSummary,
          child: Icon(
            PhosphorIconsBold.shareNetwork,
            size: 16,
            color: isDark ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    ];
  }

  Widget _buildCircleIconAction({
    required String tooltip,
    required bool isDark,
    required VoidCallback? onTap,
    required Widget child,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(bool isDark, AppLocalizations? t) {
    final currencyFormat = NumberFormat('#,##0');
    final s = _summary;
    final trendRaw = s?.revenueTrend ?? '0%';
    final isTrendNegative = trendRaw.trim().startsWith('-');
    final range = _currentRange();
    final showCod = s != null &&
        (s.codEnabled ||
            s.paymentSplit.codAmount > 0 ||
            s.paymentSplit.codCount > 0);

    String getRevenueCardTitle() {
      switch (_selectedFilterIndex) {
        case 0:
          return _tr(t, 'todays_revenue', "Today's Revenue");
        case 1:
          return _tr(t, 'yesterdays_revenue', "Yesterday's Revenue");
        case 2:
          return _tr(t, 'weekly_revenue', 'Weekly Revenue');
        case 3:
          return _tr(t, 'monthly_revenue', 'Monthly Revenue');
        case 4:
          return _tr(t, 'custom_revenue', 'Custom Revenue');
        default:
          return _tr(t, 'todays_revenue', "Today's Revenue");
      }
    }

    return [
      // 1. Hero Revenue Card (Gross Food Sales, Net Payout, Orders, Avg Order + Ledger shortcut)
      RevenueCard(
        title: getRevenueCardTitle(),
        dateRange: _formatDateRangeLabel(),
        revenue: currencyFormat.format(s?.grossFoodSales ?? 0),
        trend: '$trendRaw ${_tr(t, 'from_last_period', 'From Last Period')}',
        isTrendNegative: isTrendNegative,
        orders: (s?.orders ?? 0).toString(),
        cancelled: (s?.cancelledCount ?? 0).toString(),
        avgOrderValue: '฿${currencyFormat.format(s?.avgOrderValue ?? 0)}',
        netPayout: '฿${currencyFormat.format(s?.netPayout ?? 0)}',
        onTapLedger: () {
          Navigator.push(
            context,
            CupertinoPageRoute(
              builder: (_) => DailySettlementLedgerScreen(
                initialDate: _selectedFilterIndex == 1 ? range.start : null,
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 14),

      // 2. Unified Operations Snapshot (Completed, Cancelled + Lost ฿ + Reasons, Items Sold, Avg Wait)
      _buildOperationsSnapshotCard(s, isDark, t),

      // 3. Sales Trend & Peak Hour Chart
      if (s != null && s.salesSeries.isNotEmpty) ...[
        const SizedBox(height: 14),
        _buildSalesChartCard(s, isDark, t),
      ],

      // 4. Unified Channels Card (Delivery vs Pick-Up, plus COD vs QR ONLY when COD is enabled)
      if (s != null) ...[
        const SizedBox(height: 14),
        _buildChannelsCard(s, showCod: showCod, isDark: isDark, t: t),
      ],

      // 5. Best Sellers (Qty + Revenue)
      const SizedBox(height: 22),
      _buildSectionHeader(
        icon: PhosphorIconsFill.crown,
        title: _tr(t, 'best_sellers', 'Best Sellers'),
        actionLabel: _bestSellers.isNotEmpty
            ? _tr(t, 'view_all', 'See all')
            : null,
        onAction: _bestSellers.isNotEmpty
            ? () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TopSellingItemsScreen(
                      initialFilterIndex: _selectedFilterIndex,
                      initialDateRange: _selectedDateRange,
                    ),
                  ),
                );
              }
            : null,
        isDark: isDark,
      ),
      const SizedBox(height: 10),
      if (_bestSellers.isEmpty)
        _buildSectionEmpty(
          icon: PhosphorIconsRegular.forkKnife,
          text: _tr(
            t,
            'no_top_selling_items_yet',
            'No sales data for this period',
          ),
          isDark: isDark,
        )
      else
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: _cardDecoration(isDark),
          child: Column(
            children: List.generate(_bestSellers.length, (index) {
              final item = _bestSellers[index];
              final maxSold = _bestSellers.first.soldCount;
              return Column(
                children: [
                  BestSellerTile(
                    rank: index + 1,
                    name: item.name,
                    soldCount: item.soldCount,
                    revenue: item.revenue,
                    progress: maxSold > 0 ? item.soldCount / maxSold : 0,
                    isTopThree: index < 3,
                  ),
                  if (index < _bestSellers.length - 1)
                    Divider(
                      height: 1,
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFF1F5F9),
                    ),
                ],
              );
            }),
          ),
        ),

      // 6. Recent Order History
      const SizedBox(height: 22),
      _buildSectionHeader(
        icon: PhosphorIconsFill.receipt,
        title: _tr(t, 'order_history', 'Order History'),
        actionLabel: _orderHistory.isNotEmpty
            ? _tr(t, 'view_all', 'See all')
            : null,
        onAction: _orderHistory.isNotEmpty
            ? () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AllOrderHistoryScreen(
                      initialMonth: range.start,
                    ),
                  ),
                );
              }
            : null,
        isDark: isDark,
      ),
      const SizedBox(height: 10),
      if (_orderHistory.isEmpty)
        _buildSectionEmpty(
          icon: PhosphorIconsRegular.receiptX,
          text: _tr(t, 'no_orders_yet', 'No orders found'),
          isDark: isDark,
        )
      else
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: _cardDecoration(isDark),
          child: Column(
            children: List.generate(_orderHistory.length, (idx) {
              final order = _orderHistory[idx];
              final upperStatus = order.status.toUpperCase();
              final isCancelled =
                  upperStatus == 'CANCELED' || upperStatus == 'CANCELLED';
              final isFinished =
                  upperStatus == 'DELIVERED' || upperStatus == 'PICKED_UP';
              final statusColor = isCancelled
                  ? const Color(0xFFEF4444)
                  : isFinished
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B);
              return Column(
                children: [
                  OrderHistoryItem(
                    orderId: order.orderNumber,
                    time: DateFormat('hh:mm a').format(order.createdAt.toLocal()),
                    status: order.status,
                    amount: currencyFormat.format(order.totalAmount),
                    statusColor: statusColor,
                    onTap: () => _navigateToOrder(order.id),
                  ),
                  if (idx < _orderHistory.length - 1)
                    Divider(
                      height: 1,
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFF1F5F9),
                    ),
                ],
              );
            }),
          ),
        ),
      const SizedBox(height: 20),
    ];
  }

  /// Single sleek 2x2 KPI card (replaces 4 separate SummaryCards + duplicate Cancelled Loss card).
  Widget _buildOperationsSnapshotCard(
    SalesSummaryModel? s,
    bool isDark,
    AppLocalizations? t,
  ) {
    final fmt = NumberFormat('#,##0');
    final completed = s?.completedOrders ?? 0;
    final totalOrders = s?.orders ?? 0;
    final completionRate =
        totalOrders > 0 ? '${((completed / totalOrders) * 100).round()}%' : null;
    final cancelled = s?.cancelledCount ?? 0;
    final lostRev = s?.cancelBreakdown.lostRevenue ?? 0;
    final itemsSold = s?.itemsSold ?? 0;
    final avgWait = s?.avgWaitTime ?? 0;
    final dividerColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9);
    final cancel = s?.cancelBreakdown;

    return Container(
      decoration: _cardDecoration(isDark),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _buildKpiCell(
                    icon: PhosphorIconsFill.checkCircle,
                    iconColor: const Color(0xFF10B981),
                    label: _tr(t, 'completed', 'Completed'),
                    value: '$completed',
                    badge: completionRate,
                    badgeColor: const Color(0xFF10B981),
                    isDark: isDark,
                  ),
                ),
                VerticalDivider(width: 1, thickness: 1, color: dividerColor),
                Expanded(
                  child: _buildKpiCell(
                    icon: PhosphorIconsFill.xCircle,
                    iconColor: const Color(0xFFEF4444),
                    label: _tr(t, 'cancelled', 'Cancelled'),
                    value: '$cancelled',
                    badge: lostRev > 0 ? '-฿${fmt.format(lostRev)}' : null,
                    badgeColor: const Color(0xFFEF4444),
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: dividerColor),
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _buildKpiCell(
                    icon: PhosphorIconsFill.shoppingBagOpen,
                    iconColor: const Color(0xFF6366F1),
                    label: _tr(t, 'items_sold', 'Items Sold'),
                    value: '$itemsSold',
                    isDark: isDark,
                  ),
                ),
                VerticalDivider(width: 1, thickness: 1, color: dividerColor),
                Expanded(
                  child: _buildKpiCell(
                    icon: PhosphorIconsFill.timer,
                    iconColor: const Color(0xFFF59E0B),
                    label: _tr(t, 'avg_wait_time', 'Avg Wait'),
                    value: '$avgWait',
                    unit: 'min',
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ),
          // Inline cancellation reason footer (only when cancellations occurred)
          if (cancelled > 0 && cancel != null) ...[
            Divider(height: 1, thickness: 1, color: dividerColor),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444)
                    .withValues(alpha: isDark ? 0.1 : 0.045),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(20),
                ),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Icon(
                    PhosphorIconsFill.warningCircle,
                    size: 14,
                    color: Color(0xFFEF4444),
                  ),
                  if (cancel.bySystemMissed > 0)
                    _buildCancelReasonTag(
                      'Missed: ${cancel.bySystemMissed}',
                      isDark,
                    ),
                  if (cancel.byCustomer > 0)
                    _buildCancelReasonTag(
                      'Customer: ${cancel.byCustomer}',
                      isDark,
                    ),
                  if (cancel.byShop > 0)
                    _buildCancelReasonTag('Shop: ${cancel.byShop}', isDark),
                  if (cancel.byAdmin > 0)
                    _buildCancelReasonTag('Admin: ${cancel.byAdmin}', isDark),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiCell({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    String? unit,
    String? badge,
    Color? badgeColor,
    required bool isDark,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.18 : 0.11),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: GoogleFonts.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
              const Spacer(),
              if (badge != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: (badgeColor ?? iconColor)
                        .withValues(alpha: isDark ? 0.18 : 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge,
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: badgeColor ?? iconColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCancelReasonTag(String text, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F172A)
            : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    String? actionLabel,
    VoidCallback? onAction,
    required bool isDark,
  }) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            gradient: AppColors.primaryGradient,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: Colors.white),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  Text(
                    actionLabel,
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const PhosphorIcon(
                    PhosphorIconsBold.caretRight,
                    size: 13,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  BoxDecoration _cardDecoration(bool isDark) {
    return BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE8ECF4),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  Widget _buildSectionEmpty({
    required IconData icon,
    required String text,
    required bool isDark,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: _cardDecoration(isDark),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 18,
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: GoogleFonts.poppins(
                fontSize: 13,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalesChartCard(
    SalesSummaryModel s,
    bool isDark,
    AppLocalizations? t,
  ) {
    final series = s.salesSeries;
    double maxY = 0;
    for (final pt in series) {
      if (pt.amount > maxY) maxY = pt.amount;
    }
    final hasAnySales = maxY > 0;
    final chartMaxY = (hasAnySales ? maxY : 100) * 1.22;
    final labelStep = series.length <= 7
        ? 1
        : series.length <= 16
            ? 3
            : 5;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  PhosphorIconsFill.chartBar,
                  color: Colors.white,
                  size: 15,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.isHourlySeries
                      ? _tr(t, 'hourly_sales_title', 'Hourly Sales & Peak Time')
                      : _tr(t, 'sales_trend_title', 'Daily Sales Trend'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (s.peakHour != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondary
                        .withValues(alpha: isDark ? 0.16 : 0.11),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        PhosphorIconsFill.fire,
                        size: 12,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        s.peakHour!.label,
                        style: GoogleFonts.poppins(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (!hasAnySales) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _tr(
                  t,
                  'no_top_selling_items_yet',
                  'No sales data for this period',
                ),
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 155,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: chartMaxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: chartMaxY / 4,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFF1F5F9),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF1E293B),
                      tooltipBorderRadius: BorderRadius.circular(10),
                      fitInsideHorizontally: true,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final pt = series[group.x.toInt()];
                        return BarTooltipItem(
                          '${pt.label}\n฿${NumberFormat('#,##0').format(pt.amount)} (${pt.orders})',
                          GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        getTitlesWidget: (val, meta) {
                          final idx = val.toInt();
                          if (idx < 0 || idx >= series.length) {
                            return const SizedBox.shrink();
                          }
                          if (idx % labelStep != 0 &&
                              idx != series.length - 1) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              series[idx].label,
                              style: GoogleFonts.poppins(
                                fontSize: 10,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(series.length, (i) {
                    final pt = series[i];
                    final barWidth = series.length > 20
                        ? 6.0
                        : series.length > 10
                            ? 10.0
                            : 18.0;
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: pt.amount,
                          width: barWidth,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                          gradient: pt.amount > 0
                              ? AppColors.primaryGradient
                              : LinearGradient(
                                  colors: [
                                    isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0),
                                    isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0),
                                  ],
                                ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Unified Channels Card: always shows Delivery vs Pick-Up; includes COD vs QR
  /// section ONLY when COD is enabled on backend (eliminating duplicate revenue cards).
  Widget _buildChannelsCard(
    SalesSummaryModel s, {
    required bool showCod,
    required bool isDark,
    required AppLocalizations? t,
  }) {
    final dividerColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSplitSection(
            icon: PhosphorIconsFill.moped,
            title: _tr(t, 'order_types_title', 'Order Types'),
            leftLabel: _tr(t, 'delivery_label', 'Delivery'),
            leftAmount: s.orderTypeSplit.deliveryAmount,
            leftCount: s.orderTypeSplit.deliveryCount,
            leftColor: const Color(0xFF0EA5E9),
            rightLabel: _tr(t, 'pickup_label', 'Pick-Up'),
            rightAmount: s.orderTypeSplit.pickupAmount,
            rightCount: s.orderTypeSplit.pickupCount,
            rightColor: const Color(0xFF10B981),
            isDark: isDark,
            t: t,
          ),
          if (showCod) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, thickness: 1, color: dividerColor),
            ),
            _buildSplitSection(
              icon: PhosphorIconsFill.wallet,
              title: _tr(t, 'payment_methods_title', 'Payment Breakdown'),
              leftLabel: _tr(t, 'cod_cash_income', 'Cash (COD)'),
              leftAmount: s.paymentSplit.codAmount,
              leftCount: s.paymentSplit.codCount,
              leftColor: AppColors.secondary,
              rightLabel: _tr(t, 'bank_transfer_qr', 'Bank Transfer (App QR)'),
              rightAmount: s.paymentSplit.qrOnlineAmount,
              rightCount: s.paymentSplit.qrOnlineCount,
              rightColor: AppColors.primary,
              isDark: isDark,
              t: t,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSplitSection({
    required IconData icon,
    required String title,
    required String leftLabel,
    required double leftAmount,
    required int leftCount,
    required Color leftColor,
    required String rightLabel,
    required double rightAmount,
    required int rightCount,
    required Color rightColor,
    required bool isDark,
    required AppLocalizations? t,
  }) {
    final total = leftAmount + rightAmount;
    final leftPct = total > 0 ? ((leftAmount / total) * 100).round() : 0;
    final rightPct = total > 0 ? (100 - leftPct) : 0;
    final fmt = NumberFormat('#,##0');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: Colors.white, size: 15),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 6,
            child: total > 0
                ? Row(
                    children: [
                      if (leftPct > 0)
                        Expanded(
                          flex: leftPct.clamp(1, 100),
                          child: Container(color: leftColor),
                        ),
                      if (leftPct > 0 && rightPct > 0)
                        const SizedBox(width: 2),
                      if (rightPct > 0)
                        Expanded(
                          flex: rightPct.clamp(1, 100),
                          child: Container(color: rightColor),
                        ),
                    ],
                  )
                : Container(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFF1F5F9),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildSplitTile(
                  label: leftLabel,
                  amount: '฿${fmt.format(leftAmount)}',
                  meta:
                      '$leftCount ${_tr(t, 'orders_count_unit', 'Orders')} • $leftPct%',
                  accent: leftColor,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildSplitTile(
                  label: rightLabel,
                  amount: '฿${fmt.format(rightAmount)}',
                  meta:
                      '$rightCount ${_tr(t, 'orders_count_unit', 'Orders')} • $rightPct%',
                  accent: rightColor,
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSplitTile({
    required String label,
    required String amount,
    required String meta,
    required Color accent,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.28 : 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: isDark
                        ? const Color(0xFFE2E8F0)
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              style: GoogleFonts.poppins(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 3),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 10.5,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSkeletons() {
    return const [
      Skeleton(height: 188, borderRadius: 24),
      SizedBox(height: 14),
      Skeleton(height: 162, borderRadius: 20),
      SizedBox(height: 14),
      Skeleton(height: 195, borderRadius: 20),
      SizedBox(height: 14),
      Skeleton(height: 135, borderRadius: 20),
    ];
  }
}
