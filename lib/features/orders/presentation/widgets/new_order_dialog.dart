import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/network/websocket_service.dart';
import 'package:my_shop/core/notifications/notification_service.dart';
import 'package:my_shop/core/utils/order_alert_sound_manager.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';

class NewOrderDialog extends StatefulWidget {
  final OrderModel order;
  final VoidCallback onViewOrder;

  const NewOrderDialog({
    super.key,
    required this.order,
    required this.onViewOrder,
  });

  @override
  State<NewOrderDialog> createState() => _NewOrderDialogState();
}

class _NewOrderDialogState extends State<NewOrderDialog> with TickerProviderStateMixin {
  StreamSubscription? _wsSubscription;
  late AnimationController _bellAnimController;
  late Animation<double> _bellRotation;
  late AnimationController _pulseAnimController;
  late Animation<double> _pulseScale;
  late Animation<double> _pulseOpacity;
  late AnimationController _hintAnimController;
  late Animation<double> _hintOpacity;
  late Animation<Offset> _hintOffset;

  @override
  void initState() {
    super.initState();

    // Ringing bell swing animation
    _bellAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..repeat(reverse: true);
    _bellRotation = Tween<double>(begin: -0.18, end: 0.18).animate(
      CurvedAnimation(parent: _bellAnimController, curve: Curves.easeInOut),
    );

    // Glowing radar wave pulse animation
    _pulseAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _pulseScale = Tween<double>(begin: 1.0, end: 1.6).animate(
      CurvedAnimation(parent: _pulseAnimController, curve: Curves.easeOut),
    );
    _pulseOpacity = Tween<double>(begin: 0.6, end: 0.0).animate(
      CurvedAnimation(parent: _pulseAnimController, curve: Curves.easeOut),
    );

    // Subtle breathing & floating animation for tap hint
    _hintAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _hintOpacity = Tween<double>(begin: 0.55, end: 1.0).animate(
      CurvedAnimation(parent: _hintAnimController, curve: Curves.easeInOut),
    );
    _hintOffset = Tween<Offset>(
      begin: const Offset(0, 0),
      end: const Offset(0, 4),
    ).animate(
      CurvedAnimation(parent: _hintAnimController, curve: Curves.easeInOut),
    );

    // WebSocket auto-dismiss when acknowledged or cancelled from another screen
    _wsSubscription = WebSocketService().orderUpdates.listen((event) {
      final orderId = event['orderId']?.toString() ?? event['order']?['id']?.toString();
      final status = event['order']?['status']?.toString() ?? event['status']?.toString();
      final type = event['type']?.toString();

      if (orderId == widget.order.id.toString()) {
        final upperStatus = status?.toUpperCase();
        final resolvedOutOfPending = upperStatus != null &&
            upperStatus.isNotEmpty &&
            upperStatus != 'PENDING' &&
            upperStatus != 'NEW';
        if (type == 'ORDER_ACKNOWLEDGED' || resolvedOutOfPending) {
          if (mounted) {
            NotificationService.stopGlobalAlert();
            OrderAlertSoundManager.instance.stopAlert();
            NotificationService().cancelNotification(99999);
            Navigator.of(context).maybePop();
          }
        }
      }
    });
  }

  @override
  void dispose() {
    _wsSubscription?.cancel();
    _bellAnimController.dispose();
    _pulseAnimController.dispose();
    _hintAnimController.dispose();
    super.dispose();
  }

  void _dismissDialog() {
    HapticFeedback.lightImpact();
    // Pause locally; do NOT acknowledge on backend so 30s reminders continue until Accepted/Canceled.
    OrderAlertSoundManager.instance.stopAlert();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _acceptAndViewOrder() {
    HapticFeedback.heavyImpact();
    OrderAlertSoundManager.instance.stopAlert();
    widget.onViewOrder();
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
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final titleText = langCode == 'my'
        ? 'အော်ဒါအသစ် ရောက်ရှိပါသည်!'
        : (langCode == 'th' ? 'มีคำสั่งซื้อใหม่เข้ามา!' : 'New Order Received!');

    final tapHintText = langCode == 'my'
        ? 'အော်ဒါကြည့်ရှုရန် မျက်နှာပြင်ကို နှိပ်ပါ'
        : (langCode == 'th'
            ? 'แตะที่ใดก็ได้เพื่อดูคำสั่งซื้อ'
            : 'Tap anywhere to view order');

    return Dialog.fullscreen(
      backgroundColor: const Color(0xFFED3973),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _acceptAndViewOrder,
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFFE11D48),
                  Color(0xFFED3973),
                  Color(0xFFFF6B6B),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                // 1. Food Icons Background Pattern Overlay across entire screen
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.12,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(
                        8,
                        (i) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: List.generate(
                            6,
                            (j) => Icon(
                              _getFoodIcon(i * 6 + j),
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 2. Top Dismiss (X) Button (to silence/dismiss without navigating if needed)
                Positioned(
                  top: topPadding + 10,
                  right: 20,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: _dismissDialog,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        PhosphorIconsBold.x,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),

                // 3. Center Alert Presentation
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(28, topPadding + 50, 28, bottomPadding + 30),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Spacer(),

                        // Ringing Bell Icon with animated pulse radar
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseAnimController,
                              builder: (context, child) {
                                return Transform.scale(
                                  scale: _pulseScale.value,
                                  child: Container(
                                    width: 104,
                                    height: 104,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(alpha: _pulseOpacity.value),
                                    ),
                                  ),
                                );
                              },
                            ),
                            Container(
                              width: 92,
                              height: 92,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.22),
                                    blurRadius: 24,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: AnimatedBuilder(
                                  animation: _bellRotation,
                                  builder: (context, child) {
                                    return Transform.rotate(
                                      angle: _bellRotation.value,
                                      child: const Icon(
                                        PhosphorIconsFill.bellRinging,
                                        color: Color(0xFFED3973),
                                        size: 46,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),

                        // Title Text
                        Text(
                          titleText,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.4,
                            shadows: [
                              Shadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                offset: const Offset(0, 2),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Order Quick Summary (Items count • Total price)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${widget.order.items.length} ${widget.order.items.length > 1 ? "items" : "item"}',
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                                width: 4,
                                height: 4,
                                decoration: const BoxDecoration(
                                  color: Colors.white70,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Text(
                                widget.order.displayTotalAmount,
                                style: GoogleFonts.poppins(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Badges Row (Fulfillment, Payment)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            // Fulfillment
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.order.isDeliveryFulfillment
                                        ? PhosphorIconsFill.moped
                                        : PhosphorIconsFill.shoppingBag,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    widget.order.isDeliveryFulfillment ? 'Delivery' : 'Pickup',
                                    style: GoogleFonts.poppins(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Payment
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: widget.order.isCodPayment
                                    ? const Color(0xFF10B981)
                                    : Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.order.isCodPayment
                                        ? PhosphorIconsFill.money
                                        : PhosphorIconsFill.creditCard,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    widget.order.isCodPayment ? 'Cash on Delivery' : 'Direct Payment',
                                    style: GoogleFonts.poppins(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        const Spacer(),

                        // 4. Animated "Tap anywhere to view order" (Soft floating & breathing hint, no button style)
                        AnimatedBuilder(
                          animation: _hintAnimController,
                          builder: (context, child) {
                            return Transform.translate(
                              offset: _hintOffset.value,
                              child: Opacity(
                                opacity: _hintOpacity.value,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      PhosphorIconsRegular.handTap,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      tapHintText,
                                      style: GoogleFonts.poppins(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      PhosphorIconsBold.caretRight,
                                      color: Colors.white,
                                      size: 14,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
