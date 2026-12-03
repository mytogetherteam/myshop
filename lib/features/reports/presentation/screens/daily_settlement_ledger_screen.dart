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
  State<DailySettlementLedgerScreen> createState() => _DailySettlementLedgerScreenState();
}

class _DailySettlementLedgerScreenState extends State<DailySettlementLedgerScreen> {
  final ReportService _reportService = ReportService();
  late DateTime _selectedDate;
  bool _isLoading = true;
  DailySettlementModel? _settlement;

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
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black,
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
          AppDialog.showToast(context, 'အော်ဒါအချက်အလက် မတွေ့ရှိပါ', isError: true);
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
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          t?.translate('daily_settlement_ledger_title') ?? 'Daily Net Profit & Settlement',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        actions: [
          IconButton(
            icon: const Icon(PhosphorIconsRegular.calendarBlank),
            tooltip: t?.translate('select_date_tooltip') ?? 'Select Date',
            onPressed: _pickDate,
          ),
          IconButton(
            icon: const Icon(PhosphorIconsRegular.arrowsClockwise),
            tooltip: t?.translate('refresh_tooltip') ?? 'Refresh',
            onPressed: _loadSettlement,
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      children: [
                        _buildHeroPayoutCard(currency, t),
                        const SizedBox(height: 16),
                        _buildLedgerBreakdownCard(isDark, currency, t),
                        const SizedBox(height: 16),
                        _buildPayoutChannelsCard(isDark, currency, t),
                        const SizedBox(height: 20),
                        _buildOrdersSectionHeader(isDark, t),
                        const SizedBox(height: 10),
                        if (_settlement?.orders.isEmpty ?? true)
                          _buildEmptyOrdersCard(isDark, t)
                        else
                          ...(_settlement!.orders.map((o) => _buildOrderTile(o, isDark, currency, t))),
                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateSelectorBar(bool isDark, AppLocalizations? t) {
    final dateStr = DateFormat('yyyy MMM dd (EEE)').format(_selectedDate);
    final label = _isToday ? (t?.translate('today') ?? 'Today') : dateStr;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(PhosphorIconsBold.caretLeft, size: 20),
            onPressed: () => _changeDate(-1),
            tooltip: t?.translate('previous_day_tooltip') ?? 'Previous Day',
          ),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsRegular.calendarCheck,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              PhosphorIconsBold.caretRight,
              size: 20,
              color: _isToday ? Colors.grey : null,
            ),
            onPressed: _isToday ? null : () => _changeDate(1),
            tooltip: t?.translate('next_day_tooltip') ?? 'Next Day',
          ),
        ],
      ),
    );
  }

  Widget _buildHeroPayoutCard(String currency, AppLocalizations? t) {
    final net = _settlement?.netPayout ?? 0.0;
    final orderCount = _settlement?.orderCount ?? 0;
    final completedCount = _settlement?.completedOrderCount ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF047857), Color(0xFF10B981)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        PhosphorIconsBold.money,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t?.translate('net_payout_merchant') ?? 'Net Payout',
                        style: GoogleFonts.poppins(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$orderCount ${t?.translate('orders_count_unit') ?? 'Orders'}',
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _formatCurrency(net, currency),
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${t?.translate('completed_orders_label') ?? 'Completed Orders'}: $completedCount ${t?.translate('orders_count_unit') ?? 'Orders'}',
            style: GoogleFonts.poppins(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerBreakdownCard(bool isDark, String currency, AppLocalizations? t) {
    final food = _settlement?.grossFoodSales ?? 0.0;
    final delivery = _settlement?.deliveryCost ?? 0.0;
    final priorityTip = _settlement?.priorityTipFee ?? 0.0;
    final waitFee = _settlement?.waitTimeFee ?? 0.0;
    final net = _settlement?.netPayout ?? 0.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                PhosphorIconsRegular.calculator,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t?.translate('financial_ledger_calc') ?? 'Financial Ledger Breakdown',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildLedgerRow(
            icon: PhosphorIconsRegular.cookingPot,
            iconColor: const Color(0xFF10B981),
            title: t?.translate('gross_food_sales_label') ?? 'Gross Food Sales',
            amountStr: '+${_formatCurrency(food, currency)}',
            amountColor: const Color(0xFF059669),
            isDark: isDark,
          ),
          const SizedBox(height: 12),
          _buildLedgerRow(
            icon: PhosphorIconsRegular.moped,
            iconColor: const Color(0xFFF59E0B),
            title: t?.translate('less_lalamove_delivery') ?? 'Less: Lalamove Delivery Fee',
            amountStr: '-${_formatCurrency(delivery, currency)}',
            amountColor: const Color(0xFFD97706),
            isDark: isDark,
          ),
          if (priorityTip > 0) ...[
            const SizedBox(height: 12),
            _buildLedgerRow(
              icon: PhosphorIconsRegular.lightning,
              iconColor: const Color(0xFFFF9500),
              title: t?.translate('less_rider_priority_tip') ?? 'Less: Rider Priority Tip',
              amountStr: '-${_formatCurrency(priorityTip, currency)}',
              amountColor: const Color(0xFFD97706),
              isDark: isDark,
            ),
          ],
          const SizedBox(height: 12),
          _buildLedgerRow(
            icon: PhosphorIconsRegular.timer,
            iconColor: const Color(0xFFEF4444),
            title: t?.translate('less_wait_time_penalty') ?? 'Less: Wait Time Penalty',
            amountStr: waitFee > 0 ? '-${_formatCurrency(waitFee, currency)}' : '${currency}0.00',
            amountColor: waitFee > 0 ? const Color(0xFFDC2626) : Colors.grey,
            isDark: isDark,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              height: 1,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  t?.translate('net_payout_label') ?? 'Net Payout',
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
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF059669),
                ),
              ),
            ],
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
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: iconColor, size: 16),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
            ),
          ),
        ),
        Text(
          amountStr,
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: amountColor,
          ),
        ),
      ],
    );
  }

  Widget _buildPayoutChannelsCard(bool isDark, String currency, AppLocalizations? t) {
    final cod = _settlement?.codCashAmount ?? 0.0;
    final platformTransfer = _settlement?.platformPayoutAmount ?? 0.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                PhosphorIconsRegular.wallet,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t?.translate('settlement_split_title') ?? 'Settlement Split',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.12 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            PhosphorIconsRegular.handCoins,
                            color: Color(0xFFD97706),
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              t?.translate('cod_cash_income') ?? 'Cash (COD)',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFD97706),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _formatCurrency(cod, currency),
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t?.translate('cod_collected_merchant') ?? 'Collected by Merchant',
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.12 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            PhosphorIconsRegular.bank,
                            color: Color(0xFF2563EB),
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              t?.translate('bank_transfer_qr') ?? 'Bank Transfer (QR)',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF2563EB),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _formatCurrency(platformTransfer, currency),
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1D4ED8),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t?.translate('platform_transfer_label') ?? 'Transferred by Platform',
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersSectionHeader(bool isDark, AppLocalizations? t) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Icon(
                PhosphorIconsRegular.receipt,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t?.translate('itemized_orders_title') ?? 'Itemized Orders',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${_settlement?.orders.length ?? 0} ${t?.translate('orders_count_unit') ?? 'Orders'}',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyOrdersCard(bool isDark, AppLocalizations? t) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(
            PhosphorIconsRegular.receiptX,
            size: 48,
            color: isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 12),
          Text(
            t?.translate('no_orders_found') ?? 'No orders found for this date',
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderTile(DailySettlementOrderItemModel item, bool isDark, String currency, AppLocalizations? t) {
    final timeStr = DateFormat('hh:mm a').format(item.createdAt.toLocal());
    final isCod = item.paymentChannel == 'COD';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _navigateToOrder(item.id),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          item.orderNumber,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          timeStr,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isCod
                                ? const Color(0xFFF59E0B).withValues(alpha: 0.15)
                                : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isCod
                                ? (t?.translate('cod_cash_income') ?? 'Cash COD')
                                : 'PromptPay QR',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isCod ? const Color(0xFFD97706) : const Color(0xFF2563EB),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 16,
                          color: Colors.grey,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${t?.translate('food_label') ?? 'Food'}: ${_formatCurrency(item.foodAmount, currency)}'
                        '${item.deliveryFee > 0 ? ' | ${t?.translate('delivery_label') ?? 'Delivery'}: -${_formatCurrency(item.deliveryFee, currency)}' : ''}'
                        '${item.priorityTipFee > 0 ? ' | Tip: -${_formatCurrency(item.priorityTipFee, currency)}' : ''}'
                        '${item.waitTimeFee > 0 ? ' | ${t?.translate('wait_time_label') ?? 'Wait Fee'}: -${_formatCurrency(item.waitTimeFee, currency)}' : ''}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    Text(
                      _formatCurrency(item.netAmount, currency),
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF059669),
                      ),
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
}
