import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/utils/order_alert_sound_manager.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';

class OrderCancelledDialog extends StatefulWidget {
  final OrderModel order;
  final VoidCallback onViewOrder;

  const OrderCancelledDialog({
    super.key,
    required this.order,
    required this.onViewOrder,
  });

  @override
  State<OrderCancelledDialog> createState() => _OrderCancelledDialogState();
}

class _OrderCancelledDialogState extends State<OrderCancelledDialog>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseScale;
  late Animation<double> _pulseOpacity;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    _pulseScale = Tween<double>(begin: 1.0, end: 1.5).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOut),
    );
    _pulseOpacity = Tween<double>(begin: 0.6, end: 0.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _dismissDialog() {
    HapticFeedback.lightImpact();
    OrderAlertSoundManager.instance.stopAlert();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _handleViewOrder() {
    HapticFeedback.mediumImpact();
    OrderAlertSoundManager.instance.stopAlert();
    widget.onViewOrder();
  }

  void _copyOrderNo(BuildContext context) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: widget.order.lastOrderNo));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Copied Order #${widget.order.lastOrderNo}',
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
        ),
        duration: const Duration(milliseconds: 1500),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E293B),
      ),
    );
  }

  IconData _getFoodIcon(int index) {
    const icons = [
      PhosphorIconsRegular.coffee,
      PhosphorIconsRegular.pizza,
      PhosphorIconsRegular.hamburger,
      PhosphorIconsRegular.cookingPot,
      PhosphorIconsRegular.cookie,
      PhosphorIconsRegular.iceCream,
      PhosphorIconsRegular.egg,
      PhosphorIconsRegular.brandy,
    ];
    return icons[index % icons.length];
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final langCode = t?.locale.languageCode ?? 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final titleText = t?.translate('order_cancelled') ?? 'Order Cancelled';

    final stopCookingWarning = langCode == 'my'
        ? 'ဤအော်ဒါကို ဆက်လက်မချက်ပြုတ်ပါနှင့်။ အော်ဒါပယ်ဖျက်ပြီးပါပြီ။'
        : (langCode == 'th'
            ? 'ไม่ต้องเตรียมออเดอร์นี้ คำสั่งซื้อถูกยกเลิกแล้ว'
            : 'DO NOT PREPARE THIS ORDER — ORDER CANCELLED');

    return Dialog.fullscreen(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        body: Column(
          children: [
            // 1. Fullscreen Urgent Red Hero Header with food overlay pattern
            _buildUrgentHeroHeader(context, t, titleText, stopCookingWarning, isDark),

            // 2. Scrollable Body (Clean cards without borders)
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                children: [
                  // Cancellation Reason Card
                  _buildReasonCard(context, t, langCode, isDark),
                  const SizedBox(height: 12),

                  // Customer & Delivery Info
                  _buildCustomerCard(context, t, langCode, isDark),
                  const SizedBox(height: 12),

                  // Cancelled Items List
                  _buildCancelledItemsCard(context, t, langCode, isDark),
                  const SizedBox(height: 12),

                  // Cancelled Bill Total Card
                  _buildFinancialSummaryCard(context, t, langCode, isDark),
                ],
              ),
            ),

            // 3. Compact Sticky Bottom Action Controls
            _buildStickyBottomBar(context, t, langCode, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildUrgentHeroHeader(
    BuildContext context,
    AppLocalizations? t,
    String titleText,
    String stopCookingWarning,
    bool isDark,
  ) {
    final topPadding = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFF991B1B),
            Color(0xFFDC2626),
            Color(0xFFEF4444),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x33DC2626),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // Background repeated food icons overlay pattern (like original modal style)
          Positioned.fill(
            child: Opacity(
              opacity: 0.13,
              child: ClipRect(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (i) => Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(8, (j) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      child: Icon(
                        _getFoodIcon(i * 8 + j),
                        color: Colors.white,
                        size: 22,
                      ),
                    )),
                  )),
                ),
              ),
            ),
          ),

          // Header Content
          Padding(
            padding: EdgeInsets.fromLTRB(20, topPadding + 8, 20, 18),
            child: Column(
              children: [
                // Top Close Button (Aligned right, NO badge on the left)
                Align(
                  alignment: Alignment.topRight,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: _dismissDialog,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        PhosphorIconsBold.x,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),

                // Glowing Pulsing Cancel Icon
                Center(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          return Transform.scale(
                            scale: _pulseScale.value,
                            child: Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: _pulseOpacity.value),
                              ),
                            ),
                          );
                        },
                      ),
                      Container(
                        width: 70,
                        height: 70,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Center(
                          child: Icon(
                            PhosphorIconsFill.xCircle,
                            color: Color(0xFFDC2626),
                            size: 42,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Title
                Text(
                  titleText,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),

                // Order Number with Copy action
                GestureDetector(
                  onTap: () => _copyOrderNo(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '#${widget.order.lastOrderNo}',
                          style: GoogleFonts.poppins(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          PhosphorIconsRegular.copy,
                          color: Colors.white70,
                          size: 14,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // High-visibility Stop Cooking Callout Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFFCA5A5).withValues(alpha: 0.5),
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        PhosphorIconsFill.handPalm,
                        color: Color(0xFFFCA5A5),
                        size: 17,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          stopCookingWarning,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Metadata Badges Row
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.order.isDeliveryFulfillment
                                ? PhosphorIconsFill.moped
                                : PhosphorIconsFill.shoppingBag,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            widget.order.isDeliveryFulfillment ? 'Delivery' : 'Pickup',
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(PhosphorIconsRegular.clock, size: 12, color: Colors.white),
                          const SizedBox(width: 5),
                          Text(
                            t?.translate('just_now') ?? 'Just now',
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReasonCard(
    BuildContext context,
    AppLocalizations? t,
    String langCode,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final hasReason = widget.order.cancelReason != null &&
        widget.order.cancelReason!.trim().isNotEmpty;

    final reasonTitle = langCode == 'my'
        ? 'ပယ်ဖျက်ရသည့် အကြောင်းပြချက်'
        : (langCode == 'th' ? 'เหตุผลการยกเลิก' : 'Cancellation Reason');

    final defaultReasonDesc = langCode == 'my'
        ? 'ဝယ်ယူသူ သို့မဟုတ် စနစ်မှ ပယ်ဖျက်လိုက်ပါသည်'
        : (langCode == 'th'
            ? 'ยกเลิกโดยลูกค้าหรือระบบ'
            : 'Order cancelled by customer or delivery dispatch system.');

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: null, // Removed border outline
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  PhosphorIconsBold.info,
                  color: Color(0xFFEF4444),
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                reasonTitle,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFEF4444),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: null,
            ),
            child: Text(
              hasReason ? widget.order.cancelReason!.trim() : defaultReasonDesc,
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF991B1B),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(
    BuildContext context,
    AppLocalizations? t,
    String langCode,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final hasAddress = widget.order.customerAddress != null &&
        widget.order.customerAddress!.trim().isNotEmpty;
    final avatarUrl = widget.order.customerAvatar;
    final hasAvatar = avatarUrl != null && avatarUrl.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: null, // Removed border outline
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Customer Avatar with Network Image + Fallback
              ClipOval(
                child: hasAvatar
                    ? CachedNetworkImage(
                        imageUrl: avatarUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        placeholder: (context, url) => Container(
                          width: 44,
                          height: 44,
                          color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                          child: const Center(
                            child: Icon(
                              PhosphorIconsBold.user,
                              color: Color(0xFF3B82F6),
                              size: 20,
                            ),
                          ),
                        ),
                        errorWidget: (context, url, error) => Container(
                          width: 44,
                          height: 44,
                          color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                          child: const Center(
                            child: Icon(
                              PhosphorIconsBold.user,
                              color: Color(0xFF3B82F6),
                              size: 20,
                            ),
                          ),
                        ),
                      )
                    : Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            PhosphorIconsBold.user,
                            color: Color(0xFF3B82F6),
                            size: 20,
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.order.customerName.isNotEmpty
                          ? widget.order.customerName
                          : 'Customer',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    if (widget.order.customerPhone.isNotEmpty &&
                        widget.order.customerPhone != '-')
                      Text(
                        widget.order.customerPhone,
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          color: isDark ? Colors.white60 : const Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (hasAddress) ...[
            const SizedBox(height: 12),
            Divider(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
              height: 1,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  PhosphorIconsBold.mapPin,
                  color: Color(0xFF64748B),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.order.customerAddress!,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      height: 1.4,
                      color: isDark ? Colors.white70 : const Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCancelledItemsCard(
    BuildContext context,
    AppLocalizations? t,
    String langCode,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: null, // Removed border outline
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CANCELLED ITEMS',
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: const Color(0xFFEF4444),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${widget.order.items.length} ${widget.order.items.length > 1 ? "items" : "item"}',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: widget.order.items.length,
            separatorBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Divider(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                height: 1,
              ),
            ),
            itemBuilder: (context, index) {
              final item = widget.order.items[index];
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Quantity Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${item.quantity}x',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFEF4444),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Item Name & Options
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayName,
                          style: GoogleFonts.poppins(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                            decoration: TextDecoration.lineThrough,
                            decorationColor: const Color(0xFFEF4444),
                          ),
                        ),
                        if (item.options.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              item.options.map((o) => o.name).join(', '),
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: isDark ? Colors.white54 : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Price
                  Text(
                    item.displayPrice,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white60 : const Color(0xFF64748B),
                      decoration: TextDecoration.lineThrough,
                      decorationColor: const Color(0xFFEF4444),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialSummaryCard(
    BuildContext context,
    AppLocalizations? t,
    String langCode,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: null, // Removed border outline
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                t?.translate('subtotal') ?? 'Subtotal',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  color: isDark ? Colors.white60 : const Color(0xFF64748B),
                ),
              ),
              Text(
                widget.order.displayTotalAmount,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : const Color(0xFF334155),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                t?.translate('delivery_fee') ?? 'Delivery Fee',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  color: isDark ? Colors.white60 : const Color(0xFF64748B),
                ),
              ),
              Text(
                widget.order.displayDeliveryFee.isNotEmpty
                    ? widget.order.displayDeliveryFee
                    : '0.00',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : const Color(0xFF334155),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
              height: 1,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Cancelled Total',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              Text(
                widget.order.displayTotalAmount,
                style: GoogleFonts.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBottomBar(
    BuildContext context,
    AppLocalizations? t,
    String langCode,
    bool isDark,
  ) {
    final viewOrderText = t?.translate('view_order') ?? 'View Order';
    final acknowledgeText = langCode == 'my'
        ? 'သိရှိပြီး ပိတ်မည်'
        : (langCode == 'th' ? 'รับทราบและปิด' : 'Acknowledge & Close');

    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        bottomInset > 0 ? bottomInset + 4 : 12,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Primary View Order Button (Red gradient)
          SizedBox(
            width: double.infinity,
            height: 50,
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFDC2626),
                    Color(0xFFEF4444),
                    Color(0xFFF87171),
                  ],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33EF4444),
                    blurRadius: 8,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: _handleViewOrder,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      PhosphorIconsBold.clipboardText,
                      color: Colors.white,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      viewOrderText,
                      style: GoogleFonts.poppins(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      PhosphorIconsBold.arrowRight,
                      color: Colors.white,
                      size: 17,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),

          // Secondary Acknowledge & Close Button with compact padding
          InkWell(
            onTap: _dismissDialog,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                acknowledgeText,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white60 : const Color(0xFF64748B),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
