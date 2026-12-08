import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/core/presentation/widgets/custom_loading_indicator.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/features/orders/data/services/order_service.dart';
import 'package:my_shop/features/orders/presentation/screens/order_detail_screen.dart';
import '../../data/models/report_model.dart';
import '../../data/services/report_service.dart';

class DailySettlementLedgerScreen extends StatefulWidget {
  final DateTime? initialDate;

  const DailySettlementLedgerScreen({super.key, this.initialDate});

  @override
  State<DailySettlementLedgerScreen> createState() =>
      _DailySettlementLedgerScreenState();
}

class _DailySettlementLedgerScreenState
    extends State<DailySettlementLedgerScreen> {
  final ReportService _reportService = ReportService();
  late DateTime _selectedDate;
  bool _isLoading = true;
  DailySettlementModel? _settlement;

  static const LinearGradient _heroPrimaryGradient = LinearGradient(
    colors: [AppColors.primary, AppColors.secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateTime.now();
    _loadSettlement();
  }

  Future<void> _loadSettlement() async {
    setState(() => _isLoading = true);
    final data = await _reportService.getDailySettlement(date: _selectedDate);
    if (mounted) {
      setState(() {
        _settlement = data;
        _isLoading = false;
      });
    }
  }

  void _changeDate(int offsetDays) {
    final next = _selectedDate.add(Duration(days: offsetDays));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final candidate = DateTime(next.year, next.month, next.day);

    if (candidate.isAfter(today)) return; // Don't allow future dates

    setState(() {
      _selectedDate = next;
    });
    _loadSettlement();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: isDark
                ? const ColorScheme.dark(
                    primary: AppColors.primary,
                    onPrimary: Colors.white,
                    surface: Color(0xFF1E293B),
                    onSurface: Colors.white,
                  )
                : const ColorScheme.light(
                    primary: AppColors.primary,
                    onPrimary: Colors.white,
                    onSurface: Color(0xFF0F172A),
                  ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
      _loadSettlement();
    }
  }

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  String _formatCurrency(double val, [String currency = '฿']) {
    final f = NumberFormat('#,##0.00');
    final prefix = val < 0 ? '-' : '';
    return '$prefix$currency${f.format(val.abs())}';
  }

  String _tr(AppLocalizations? t, String key, String fallback) {
    final raw = t?.translate(key);
    return (raw == null || raw == key) ? fallback : raw;
  }

  Future<void> _navigateToOrder(int orderId) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CustomLoadingIndicator(size: 40, color: Colors.white),
      ),
    );

    try {
      final order = await OrderService().getOrderDetail(orderId.toString());
      if (mounted) {
        Navigator.pop(context); // Close loading
        if (order != null) {
          await Navigator.push(
            context,
            CupertinoPageRoute(
              builder: (_) => OrderDetailScreen(order: order),
            ),
          );
          _loadSettlement(); // Refresh on return
        } else {
          AppDialog.showToast(
            context,
            'အော်ဒါအချက်အလက် မတွေ့ရှိပါ',
            isError: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        AppDialog.showToast(context, 'အမှားဖြစ်ပေါ်ပါသည်: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = _settlement?.currency ?? '฿';
    final t = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7FB),
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(
            PhosphorIconsBold.arrowLeft,
            size: 20,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            _tr(t, 'daily_settlement_ledger_title', 'Daily Net Profit & Settlement'),
            maxLines: 1,
            style: GoogleFonts.poppins(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7FB),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Tooltip(
              message: _tr(t, 'refresh_tooltip', 'Refresh'),
              child: Material(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : Colors.white,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _loadSettlement,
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
                    child: const Icon(
                      PhosphorIconsBold.arrowsClockwise,
                      size: 17,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildDateSelectorBar(isDark, t),
          Expanded(
            child: _isLoading
                ? const Center(child: CustomLoadingIndicator(size: 40))
                : RefreshIndicator(
                    onRefresh: _loadSettlement,
                    color: AppColors.primary,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                      children: [
                        _buildHeroPayoutCard(currency, t),
                        const SizedBox(height: 16),
                        _buildLedgerBreakdownCard(isDark, currency, t),
                        const SizedBox(height: 16),
                        _buildPayoutChannelsCard(isDark, currency, t),
                        const SizedBox(height: 22),
                        _buildOrdersSectionHeader(isDark, t),
                        const SizedBox(height: 12),
                        if (_settlement?.orders.isEmpty ?? true)
                          _buildEmptyOrdersCard(isDark, t)
                        else
                          ...(_settlement!.orders.map(
                            (o) => _buildOrderTile(o, isDark, currency, t),
                          )),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGradientIconBadge(IconData icon, {double size = 34, double iconSize = 18}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: _heroPrimaryGradient,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Center(
        child: Icon(icon, color: Colors.white, size: iconSize),
      ),
    );
  }

  Widget _buildDateSelectorBar(bool isDark, AppLocalizations? t) {
    final fullDateStr = DateFormat('dd MMM yyyy • EEE').format(_selectedDate);
    final primaryLabel = _isToday
        ? '${_tr(t, 'today', 'Today')} • ${DateFormat('dd MMM').format(_selectedDate)}'
        : fullDateStr;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            _buildDateNavButton(
              icon: PhosphorIconsBold.caretLeft,
              isDark: isDark,
              enabled: true,
              tooltip: _tr(t, 'previous_day_tooltip', 'Previous Day'),
              onTap: () => _changeDate(-1),
            ),
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(11),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: isDark ? 0.2 : 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            PhosphorIconsFill.calendarCheck,
                            size: 14,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            primaryLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          PhosphorIconsBold.caretDown,
                          size: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _buildDateNavButton(
              icon: PhosphorIconsBold.caretRight,
              isDark: isDark,
              enabled: !_isToday,
              tooltip: _tr(t, 'next_day_tooltip', 'Next Day'),
              onTap: _isToday ? null : () => _changeDate(1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateNavButton({
    required IconData icon,
    required bool isDark,
    required bool enabled,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled
            ? (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: 15,
              color: enabled
                  ? (isDark ? Colors.white : const Color(0xFF1E293B))
                  : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroPayoutCard(String currency, AppLocalizations? t) {
    final net = _settlement?.netPayout ?? 0.0;
    final grossFood = _settlement?.grossFoodSales ?? 0.0;
    final totalDeductions = (_settlement?.deliveryCost ?? 0.0) +
        (_settlement?.priorityTipFee ?? 0.0) +
        (_settlement?.waitTimeFee ?? 0.0);
    final orderCount = _settlement?.orderCount ?? 0;
    final completedCount = _settlement?.completedOrderCount ?? 0;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: _heroPrimaryGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.34),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Subtle decorative ambient glows
            Positioned(
              top: -36,
              right: -28,
              child: Container(
                width: 132,
                height: 132,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.11),
                ),
              ),
            ),
            Positioned(
              bottom: -44,
              right: 48,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.07),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          PhosphorIconsFill.coins,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _tr(t, 'net_payout_merchant', 'Net Payout'),
                          style: GoogleFonts.poppins(
                            color: Colors.white.withValues(alpha: 0.95),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              PhosphorIconsFill.receipt,
                              color: Colors.white,
                              size: 13,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '$orderCount ${_tr(t, 'orders_count_unit', 'Orders')}',
                              style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _formatCurrency(net, currency),
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        height: 1.1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Frosted quick-stats strip
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildHeroMiniStat(
                            label: _tr(t, 'food_label', 'Food'),
                            value: _formatCurrency(grossFood, currency),
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        Expanded(
                          child: _buildHeroMiniStat(
                            label: _tr(t, 'delivery_label', 'Fees'),
                            value: totalDeductions > 0
                                ? '-${_formatCurrency(totalDeductions, currency)}'
                                : '${currency}0.00',
                            centered: true,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        Expanded(
                          child: _buildHeroMiniStat(
                            label: _tr(t, 'completed_orders_label', 'Completed'),
                            value: '$completedCount/$orderCount',
                            alignEnd: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroMiniStat({
    required String label,
    required String value,
    bool centered = false,
    bool alignEnd = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: alignEnd
            ? CrossAxisAlignment.end
            : centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              color: Colors.white.withValues(alpha: 0.84),
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerBreakdownCard(
    bool isDark,
    String currency,
    AppLocalizations? t,
  ) {
    final food = _settlement?.grossFoodSales ?? 0.0;
    final delivery = _settlement?.deliveryCost ?? 0.0;
    final priorityTip = _settlement?.priorityTipFee ?? 0.0;
    final waitFee = _settlement?.waitTimeFee ?? 0.0;
    final net = _settlement?.netPayout ?? 0.0;
    final dividerColor =
        isDark ? const Color(0xFF334155).withValues(alpha: 0.7) : const Color(0xFFF1F5F9);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE8ECF4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildGradientIconBadge(
                PhosphorIconsFill.calculator,
                size: 36,
                iconSize: 18,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  _tr(t, 'financial_ledger_calc', 'Financial Ledger Breakdown'),
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: dividerColor),
          const SizedBox(height: 12),
          _buildLedgerRow(
            icon: PhosphorIconsFill.cookingPot,
            iconColor: const Color(0xFF10B981),
            title: _tr(t, 'gross_food_sales_label', 'Gross Food Sales'),
            amountStr: food > 0
                ? '+${_formatCurrency(food, currency)}'
                : _formatCurrency(0, currency),
            amountColor: food > 0
                ? const Color(0xFF059669)
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
            isDark: isDark,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, thickness: 1, color: dividerColor),
          ),
          _buildLedgerRow(
            icon: PhosphorIconsFill.moped,
            iconColor: AppColors.secondary,
            title: _tr(t, 'less_lalamove_delivery', 'Less: Lalamove Delivery Fee'),
            amountStr: delivery > 0
                ? '-${_formatCurrency(delivery, currency)}'
                : '${currency}0.00',
            amountColor: delivery > 0
                ? const Color(0xFFD97706)
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
            isDark: isDark,
          ),
          if (priorityTip > 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Divider(height: 1, thickness: 1, color: dividerColor),
            ),
            _buildLedgerRow(
              icon: PhosphorIconsFill.lightning,
              iconColor: const Color(0xFFF97316),
              title: _tr(t, 'less_rider_priority_tip', 'Less: Rider Priority Tip'),
              amountStr: '-${_formatCurrency(priorityTip, currency)}',
              amountColor: const Color(0xFFEA580C),
              isDark: isDark,
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, thickness: 1, color: dividerColor),
          ),
          _buildLedgerRow(
            icon: PhosphorIconsFill.timer,
            iconColor: const Color(0xFFEF4444),
            title: _tr(t, 'less_wait_time_penalty', 'Less: Wait Time Penalty'),
            amountStr: waitFee > 0
                ? '-${_formatCurrency(waitFee, currency)}'
                : '${currency}0.00',
            amountColor: waitFee > 0
                ? const Color(0xFFDC2626)
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
            isDark: isDark,
          ),
          const SizedBox(height: 16),
          // High-contrast Net Payout summary footer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.primary.withValues(alpha: isDark ? 0.2 : 0.08),
                  AppColors.secondary.withValues(alpha: isDark ? 0.14 : 0.06),
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: isDark ? 0.35 : 0.22),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    gradient: _heroPrimaryGradient,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _tr(t, 'net_payout_label', 'Net Payout'),
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatCurrency(net, currency),
                  style: GoogleFonts.poppins(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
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

  Widget _buildLedgerRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String amountStr,
    required Color amountColor,
    required bool isDark,
  }) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: isDark ? 0.18 : 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Icon(icon, color: iconColor, size: 17),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          amountStr,
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: amountColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildPayoutChannelsCard(
    bool isDark,
    String currency,
    AppLocalizations? t,
  ) {
    final cod = _settlement?.codCashAmount ?? 0.0;
    final platformTransfer = _settlement?.platformPayoutAmount ?? 0.0;
    final showCod = (_settlement?.codEnabled ?? false) || cod > 0;
    final totalSplit = (showCod && cod > 0 ? cod : 0.0) +
        (platformTransfer > 0 ? platformTransfer : 0.0);
    final codRatio =
        showCod && totalSplit > 0 ? (cod / totalSplit).clamp(0.0, 1.0) : 0.0;
    final qrRatio = totalSplit > 0 ? (1.0 - codRatio) : 0.5;
    final codPct = showCod && totalSplit > 0 ? (codRatio * 100).round() : 0;
    final qrPct = totalSplit > 0 ? (100 - codPct) : 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE8ECF4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildGradientIconBadge(
                PhosphorIconsFill.wallet,
                size: 36,
                iconSize: 18,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  _tr(t, 'settlement_split_title', 'Settlement Split'),
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (showCod) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 6,
                child: totalSplit > 0
                    ? Row(
                        children: [
                          if (codRatio > 0)
                            Expanded(
                              flex: (codRatio * 100).round().clamp(1, 100),
                              child: Container(color: AppColors.secondary),
                            ),
                          if (codRatio > 0 && qrRatio > 0)
                            const SizedBox(width: 2),
                          if (qrRatio > 0)
                            Expanded(
                              flex: (qrRatio * 100).round().clamp(1, 100),
                              child: Container(color: AppColors.primary),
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
            const SizedBox(height: 14),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildChannelTile(
                      icon: PhosphorIconsFill.handCoins,
                      accent: AppColors.secondary,
                      title: _tr(t, 'cod_cash_income', 'Cash on Delivery (COD)'),
                      amount: _formatCurrency(cod, currency),
                      subtitle: _tr(
                        t,
                        'cod_collected_merchant',
                        'Collected by Merchant',
                      ),
                      percentLabel: '$codPct%',
                      isActive: cod > 0,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildChannelTile(
                      icon: PhosphorIconsFill.bank,
                      accent: AppColors.primary,
                      title: _tr(t, 'bank_transfer_qr', 'Bank Transfer (App QR)'),
                      amount: _formatCurrency(platformTransfer, currency),
                      subtitle: _tr(
                        t,
                        'platform_transfer_label',
                        'Transferred by Platform',
                      ),
                      percentLabel: '$qrPct%',
                      isActive: platformTransfer > 0,
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: isDark ? 0.11 : 0.055),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.18),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Center(
                      child: Icon(
                        PhosphorIconsFill.bank,
                        color: AppColors.primary,
                        size: 19,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _tr(t, 'bank_transfer_qr', 'Bank Transfer (App QR)'),
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _tr(
                            t,
                            'platform_transfer_label',
                            'Transferred by Platform',
                          ),
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _formatCurrency(platformTransfer, currency),
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: isDark ? Colors.white : AppColors.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChannelTile({
    required IconData icon,
    required Color accent,
    required String title,
    required String amount,
    required String subtitle,
    required String percentLabel,
    required bool isActive,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.11 : 0.055),
        borderRadius: BorderRadius.circular(16),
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
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Center(
                  child: Icon(icon, color: accent, size: 16),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? accent.withValues(alpha: isDark ? 0.24 : 0.14)
                      : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0).withValues(alpha: 0.7)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  percentLabel,
                  style: GoogleFonts.poppins(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isActive
                        ? accent
                        : (isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.28,
              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              style: GoogleFonts.poppins(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: GoogleFonts.poppins(
              fontSize: 10.5,
              height: 1.25,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersSectionHeader(bool isDark, AppLocalizations? t) {
    final count = _settlement?.orders.length ?? 0;
    return Row(
      children: [
        _buildGradientIconBadge(
          PhosphorIconsFill.receipt,
          size: 32,
          iconSize: 16,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _tr(t, 'itemized_orders_title', 'Itemized Orders'),
            style: GoogleFonts.poppins(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: isDark ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: isDark ? 0.3 : 0.16),
            ),
          ),
          child: Text(
            '$count ${_tr(t, 'orders_count_unit', 'Orders')}',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyOrdersCard(bool isDark, AppLocalizations? t) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE8ECF4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.primary.withValues(alpha: isDark ? 0.2 : 0.12),
                  AppColors.secondary.withValues(alpha: isDark ? 0.18 : 0.12),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Icon(
                PhosphorIconsFill.receiptX,
                size: 27,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _tr(t, 'no_orders_found', 'No orders found for this date'),
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _tr(
              t,
              'no_orders_found_hint',
              'Try another date above to view past settlements',
            ),
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderTile(
    DailySettlementOrderItemModel item,
    bool isDark,
    String currency,
    AppLocalizations? t,
  ) {
    final timeStr = DateFormat('hh:mm a').format(item.createdAt.toLocal());
    final isCod = item.paymentChannel == 'COD';
    final channelColor = isCod ? AppColors.secondary : AppColors.primary;
    final dividerColor =
        isDark ? const Color(0xFF334155).withValues(alpha: 0.7) : const Color(0xFFF1F5F9);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE8ECF4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.035),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _navigateToOrder(item.id),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        gradient: _heroPrimaryGradient,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.orderNumber,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            timeStr,
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: channelColor.withValues(alpha: isDark ? 0.18 : 0.11),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isCod ? PhosphorIconsFill.handCoins : PhosphorIconsFill.bank,
                            size: 11,
                            color: channelColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isCod ? 'COD' : 'QR',
                            style: GoogleFonts.poppins(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: channelColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      PhosphorIconsBold.caretRight,
                      size: 14,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, thickness: 1, color: dividerColor),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _buildOrderChip(
                            label:
                                '${_tr(t, 'food_label', 'Food')} ${_formatCurrency(item.foodAmount, currency)}',
                            color: const Color(0xFF059669),
                            isDark: isDark,
                          ),
                          if (item.deliveryFee > 0)
                            _buildOrderChip(
                              label:
                                  '${_tr(t, 'delivery_label', 'Delivery')} -${_formatCurrency(item.deliveryFee, currency)}',
                              color: const Color(0xFFD97706),
                              isDark: isDark,
                            ),
                          if (item.priorityTipFee > 0)
                            _buildOrderChip(
                              label:
                                  'Tip -${_formatCurrency(item.priorityTipFee, currency)}',
                              color: const Color(0xFFEA580C),
                              isDark: isDark,
                            ),
                          if (item.waitTimeFee > 0)
                            _buildOrderChip(
                              label:
                                  '${_tr(t, 'wait_time_label', 'Wait Fee')} -${_formatCurrency(item.waitTimeFee, currency)}',
                              color: const Color(0xFFDC2626),
                              isDark: isDark,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _tr(t, 'net_payout_label', 'Net'),
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          _formatCurrency(item.netAmount, currency),
                          style: GoogleFonts.poppins(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: isDark ? Colors.white : AppColors.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderChip({
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
