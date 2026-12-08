import 'dart:ui';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/presentation/widgets/skeleton.dart';
import 'package:my_shop/features/reports/presentation/widgets/revenue_card.dart';
import 'package:my_shop/features/reports/presentation/widgets/summary_card.dart';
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
      return DateFormat('MMM dd, yyyy').format(range.start);
    }
    return '${DateFormat('MMM dd').format(range.start)} - ${DateFormat('MMM dd, yyyy').format(range.end)}';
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
        final revPart =
            item.revenue > 0 ? ' (฿${NumberFormat('#,##0').format(item.revenue)})' : '';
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
              title: Text(
                _tr(t, 'report', 'Reports & Analytics'),
                style: GoogleFonts.poppins(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).textTheme.bodyLarge?.color,
                ),
              ),
              centerTitle: false,
              elevation: 0,
              scrolledUnderElevation: 0,
              backgroundColor:
                  isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7FB),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_ios_new, size: 19),
                onPressed: () => Navigator.pop(context),
              ),
              actions: _buildHeaderActions(t, isDark),
            )
          : null,
      body: SafeArea(
        top: !canPop,
        child: Column(
          children: [
            Container(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: List.generate(filterTexts.length, (index) {
                          final isSelected = _selectedFilterIndex == index;
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: InkWell(
                              onTap: () {
                                setState(() => _selectedFilterIndex = index);
                                if (index == 4) {
                                  _showCustomDatePicker();
                                } else {
                                  _loadData();
                                }
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  gradient: isSelected
                                      ? AppColors.primaryGradient
                                      : null,
                                  color: isSelected ? null : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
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
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B)),
                                    fontSize: 13,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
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
            if (_selectedFilterIndex == 4 && _selectedDateRange != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Theme.of(context).dividerColor),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const GradientWidget(
                            child: PhosphorIcon(
                              PhosphorIconsRegular.calendar,
                              size: 17,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _showCustomDatePicker,
                            child: GradientText(
                              '${DateFormat('MMM dd, yyyy').format(_selectedDateRange!.start)} - ${DateFormat('MMM dd, yyyy').format(_selectedDateRange!.end)}',
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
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
                              size: 16,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadData,
                color: AppColors.primary,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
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
          return IconButton(
            tooltip: _tr(t, 'print_z_report', 'Print Z-Report'),
            onPressed: (_isLoading || _summary == null || _isPrintingZReport)
                ? null
                : _printZReport,
            icon: _isPrintingZReport
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    PhosphorIconsRegular.printer,
                    size: 20,
                    color: AppColors.primary,
                  ),
          );
        },
      ),
      IconButton(
        tooltip: _tr(t, 'copy_summary', 'Copy Summary'),
        onPressed: (_isLoading || _summary == null) ? null : _copyReportSummary,
        icon: Icon(
          PhosphorIconsRegular.shareNetwork,
          size: 20,
          color: isDark ? Colors.white : const Color(0xFF334155),
        ),
      ),
      const SizedBox(width: 4),
    ];
  }

  List<Widget> _buildContent(bool isDark, AppLocalizations? t) {
    final currencyFormat = NumberFormat('#,##0');
    final s = _summary;
    final trendRaw = s?.revenueTrend ?? '0%';
    final isTrendNegative = trendRaw.trim().startsWith('-');
    final range = _currentRange();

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
      const SizedBox(height: 16),

      // 2x2 Operational KPIs
      Row(
        children: [
          Expanded(
            child: SummaryCard(
              label: _tr(t, 'completed', 'Completed'),
              value: (s?.completedOrders ?? 0).toString(),
              trend: s != null && s.orders > 0
                  ? '${((s.completedOrders / s.orders) * 100).round()}%'
                  : 'Success',
              isPositive: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SummaryCard(
              label: _tr(t, 'cancelled', 'Cancelled'),
              value: (s?.cancelledCount ?? 0).toString(),
              trend: (s?.cancelBreakdown.lostRevenue ?? 0) > 0
                  ? '-฿${currencyFormat.format(s!.cancelBreakdown.lostRevenue)}'
                  : 'Total',
              isPositive: false,
              isTrendPositive: false,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: SummaryCard(
              label: _tr(t, 'avg_wait_time', 'Avg Wait Time'),
              value: (s?.avgWaitTime ?? 0).toString(),
              unit: 'min',
              trend: _tr(t, 'period', 'Period'),
              isPositive: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SummaryCard(
              label: _tr(t, 'items_sold', 'Items Sold'),
              value: (s?.itemsSold ?? 0).toString(),
              trend: _tr(t, 'period', 'Period'),
              isPositive: true,
            ),
          ),
        ],
      ),

      // Sales Chart + Peak Hour Card
      if (s != null && s.salesSeries.isNotEmpty) ...[
        const SizedBox(height: 16),
        _buildSalesChartCard(s, isDark, t),
      ],

      // Payment Breakdown (shows COD split only when COD is enabled on backend or present in historical orders)
      if (s != null) ...[
        const SizedBox(height: 16),
        if (s.codEnabled ||
            s.paymentSplit.codAmount > 0 ||
            s.paymentSplit.codCount > 0)
          _buildBreakdownCard(
            isDark: isDark,
            icon: PhosphorIconsFill.wallet,
            title: _tr(t, 'payment_methods_title', 'Payment Breakdown'),
            leftLabel: _tr(t, 'cod_cash_income', 'Cash (COD)'),
            leftAmount: s.paymentSplit.codAmount,
            leftCount: s.paymentSplit.codCount,
            leftColor: AppColors.secondary,
            rightLabel: _tr(t, 'bank_transfer_qr', 'QR / Online'),
            rightAmount: s.paymentSplit.qrOnlineAmount,
            rightCount: s.paymentSplit.qrOnlineCount,
            rightColor: AppColors.primary,
            t: t,
          )
        else
          _buildSinglePaymentCard(
            isDark: isDark,
            title: _tr(t, 'payment_methods_title', 'Payment Breakdown'),
            channelLabel: _tr(t, 'bank_transfer_qr', 'Bank Transfer (App QR)'),
            amount: s.paymentSplit.qrOnlineAmount,
            count: s.paymentSplit.qrOnlineCount,
            t: t,
          ),
        const SizedBox(height: 12),
        _buildBreakdownCard(
          isDark: isDark,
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
          t: t,
        ),
      ],

      // Cancelled / Lost Revenue Insights
      if (s != null && s.cancelledCount > 0) ...[
        const SizedBox(height: 12),
        _buildCancellationLossCard(s, isDark, t),
      ],

      // Best Sellers
      const SizedBox(height: 26),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _tr(t, 'best_sellers', 'Best Sellers'),
            style: GoogleFonts.poppins(
              fontSize: 17.5,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
          if (_bestSellers.isNotEmpty)
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => TopSellingItemsScreen(
                      initialFilterIndex: _selectedFilterIndex,
                      initialDateRange: _selectedDateRange,
                    ),
                  ),
                );
              },
              child: Row(
                children: [
                  Text(
                    _tr(t, 'view_all', 'See more'),
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const PhosphorIcon(
                    PhosphorIconsRegular.arrowRight,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_bestSellers.isEmpty)
        _buildSectionEmpty(
          _tr(t, 'no_top_selling_items_yet', 'No sales data for this period'),
          isDark,
        )
      else
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: _cardDecoration(isDark),
          child: Column(
            children: List.generate(_bestSellers.length, (index) {
              final item = _bestSellers[index];
              final maxSold = _bestSellers.first.soldCount;
              return BestSellerTile(
                rank: index + 1,
                name: item.name,
                soldCount: item.soldCount,
                revenue: item.revenue,
                progress: maxSold > 0 ? item.soldCount / maxSold : 0,
                isTopThree: index < 3,
              );
            }),
          ),
        ),

      // Order History
      const SizedBox(height: 26),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _tr(t, 'order_history', 'Order History'),
            style: GoogleFonts.poppins(
              fontSize: 17.5,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
          if (_orderHistory.isNotEmpty)
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AllOrderHistoryScreen(
                      initialMonth: range.start,
                    ),
                  ),
                );
              },
              child: Row(
                children: [
                  Text(
                    _tr(t, 'view_all', 'See more'),
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const PhosphorIcon(
                    PhosphorIconsRegular.arrowRight,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_orderHistory.isEmpty)
        _buildSectionEmpty(
          _tr(t, 'no_orders_yet', 'No orders found'),
          isDark,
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
              return Column(
                children: [
                  OrderHistoryItem(
                    orderId: order.orderNumber,
                    time: DateFormat('hh:mm a').format(order.createdAt.toLocal()),
                    status: order.status,
                    amount: currencyFormat.format(order.totalAmount),
                    statusColor: isCancelled
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF22C55E),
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
      const SizedBox(height: 24),
    ];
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

  Widget _buildSectionEmpty(String text, bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: _cardDecoration(isDark),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(
          fontSize: 13,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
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
    if (maxY <= 0) maxY = 100;
    final chartMaxY = maxY * 1.22;
    final labelStep = series.length <= 7
        ? 1
        : series.length <= 16
            ? 3
            : 5;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  PhosphorIconsFill.chartBar,
                  color: Colors.white,
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.isHourlySeries
                      ? _tr(t, 'hourly_sales_title', 'Hourly Sales & Peak Time')
                      : _tr(t, 'sales_trend_title', 'Daily Sales Trend'),
                  style: GoogleFonts.poppins(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          if (s.peakHour != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.secondary.withValues(alpha: isDark ? 0.16 : 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    PhosphorIconsFill.fire,
                    size: 14,
                    color: AppColors.secondary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${_tr(t, 'peak_hour_label', 'Peak Hour')}: ${s.peakHour!.label}  •  ${s.peakHour!.orders} ${_tr(t, 'orders_count_unit', 'Orders')}',
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 165,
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
                    getTooltipColor: (_) =>
                        isDark ? const Color(0xFF0F172A) : const Color(0xFF1E293B),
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
                      reservedSize: 24,
                      getTitlesWidget: (val, meta) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= series.length) {
                          return const SizedBox.shrink();
                        }
                        if (idx % labelStep != 0 && idx != series.length - 1) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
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
      ),
    );
  }

  Widget _buildSinglePaymentCard({
    required bool isDark,
    required String title,
    required String channelLabel,
    required double amount,
    required int count,
    required AppLocalizations? t,
  }) {
    final fmt = NumberFormat('#,##0');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  PhosphorIconsFill.wallet,
                  color: Colors.white,
                  size: 16,
                ),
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
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: isDark ? 0.12 : 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.18),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    PhosphorIconsFill.bank,
                    color: AppColors.primary,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channelLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count ${_tr(t, 'orders_count_unit', 'Orders')}',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '฿${fmt.format(amount)}',
                  style: GoogleFonts.poppins(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : AppColors.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownCard({
    required bool isDark,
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
    required AppLocalizations? t,
  }) {
    final total = leftAmount + rightAmount;
    final leftPct = total > 0 ? ((leftAmount / total) * 100).round() : 0;
    final rightPct = total > 0 ? (100 - leftPct) : 0;
    final fmt = NumberFormat('#,##0');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: Colors.white, size: 16),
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
                  child: _buildSplitPill(
                    label: leftLabel,
                    amount: '฿${fmt.format(leftAmount)}',
                    meta: '$leftCount ${_tr(t, 'orders_count_unit', 'Orders')} • $leftPct%',
                    accent: leftColor,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildSplitPill(
                    label: rightLabel,
                    amount: '฿${fmt.format(rightAmount)}',
                    meta: '$rightCount ${_tr(t, 'orders_count_unit', 'Orders')} • $rightPct%',
                    accent: rightColor,
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitPill({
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

  Widget _buildCancellationLossCard(
    SalesSummaryModel s,
    bool isDark,
    AppLocalizations? t,
  ) {
    final c = s.cancelBreakdown;
    final fmt = NumberFormat('#,##0');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.35 : 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                PhosphorIconsFill.warningCircle,
                color: Color(0xFFEF4444),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _tr(t, 'cancelled_loss_title', 'Cancelled & Missed Revenue'),
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF991B1B),
                  ),
                ),
              ),
              Text(
                '-฿${fmt.format(c.lostRevenue)}',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFDC2626),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (c.bySystemMissed > 0)
                _buildLossChip('Missed (Auto): ${c.bySystemMissed}', isDark),
              if (c.byCustomer > 0)
                _buildLossChip('Customer: ${c.byCustomer}', isDark),
              if (c.byShop > 0) _buildLossChip('Shop: ${c.byShop}', isDark),
              if (c.byAdmin > 0) _buildLossChip('Admin: ${c.byAdmin}', isDark),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLossChip(String label, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B)
            : Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
        ),
      ),
    );
  }

  List<Widget> _buildSkeletons() {
    return [
      const Skeleton(height: 195, borderRadius: 24),
      const SizedBox(height: 16),
      Row(
        children: const [
          Expanded(child: Skeleton(height: 96, borderRadius: 16)),
          SizedBox(width: 12),
          Expanded(child: Skeleton(height: 96, borderRadius: 16)),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: const [
          Expanded(child: Skeleton(height: 96, borderRadius: 16)),
          SizedBox(width: 12),
          Expanded(child: Skeleton(height: 96, borderRadius: 16)),
        ],
      ),
      const SizedBox(height: 16),
      const Skeleton(height: 210, borderRadius: 20),
      const SizedBox(height: 16),
      const Skeleton(height: 140, borderRadius: 20),
    ];
  }
}
