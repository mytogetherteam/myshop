import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/utils/app_colors.dart';

class StatusProgressIndicator extends StatefulWidget {
  final String status;
  final bool isPickup;
  final bool isVerifiedDelivery;

  const StatusProgressIndicator({
    super.key,
    required this.status,
    this.isPickup = false,
    this.isVerifiedDelivery = false,
  });

  @override
  State<StatusProgressIndicator> createState() => _StatusProgressIndicatorState();
}

class _StatusProgressIndicatorState extends State<StatusProgressIndicator> with TickerProviderStateMixin {
  late AnimationController _lineController;

  @override
  void initState() {
    super.initState();
    _lineController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _lineController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isVerifiedDelivery) {
      return _buildVerifiedDeliveryProgress();
    }
    if (widget.isPickup) {
      return _buildPickupProgress();
    }
    return _buildDeliveryProgress();
  }

  Widget _buildVerifiedDeliveryProgress() {
    int activeStep = 0;
    switch (widget.status.toUpperCase()) {
      case 'PENDING':
      case 'REVISED':
      case 'PAYMENT_PENDING':
      case 'PAYMENT_SLIP_REQUESTED':
        activeStep = 0;
        break;
      case 'PAYMENT_VERIFIED':
      case 'COOKING':
        activeStep = 1;
        break;
      case 'READY_FOR_PICKUP':
        activeStep = 2;
        break;
      case 'ON_THE_WAY':
      case 'DELIVERING':
        activeStep = 3;
        break;
      case 'DELIVERED':
      case 'PICKED_UP':
      case 'COMPLETED':
        activeStep = 4;
        break;
      case 'CANCELED':
        activeStep = 0;
        break;
    }

    final t = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStep(0, activeStep, PhosphorIconsRegular.receipt, PhosphorIconsFill.receipt, t?.translate('step_new') ?? 'New'),
          _buildLine(0, activeStep, terminalStatus: 'DELIVERED'),
          _buildStep(1, activeStep, PhosphorIconsRegular.cookingPot, PhosphorIconsFill.cookingPot, t?.translate('step_preparing') ?? 'Preparing'),
          _buildLine(1, activeStep, terminalStatus: 'DELIVERED'),
          _buildStep(2, activeStep, PhosphorIconsRegular.package, PhosphorIconsFill.package, t?.translate('step_ready') ?? 'Ready'),
          _buildLine(2, activeStep, terminalStatus: 'DELIVERED'),
          _buildStep(3, activeStep, PhosphorIconsRegular.moped, PhosphorIconsFill.moped, t?.translate('step_on_way') ?? 'On way'),
          _buildLine(3, activeStep, terminalStatus: 'DELIVERED'),
          _buildStep(4, activeStep, PhosphorIconsRegular.houseLine, PhosphorIconsFill.houseLine, t?.translate('step_done') ?? 'Done'),
        ],
      ),
    );
  }

  Widget _buildPickupProgress() {
    int activeStep = 0;
    switch (widget.status) {
      case 'PENDING':
      case 'REVISED':
        activeStep = 0;
        break;
      case 'PAYMENT_SLIP_REQUESTED':
      case 'AWAITING_APPROVAL':
      case 'PAYMENT_VERIFIED':
        activeStep = 1;
        break;
      case 'COOKING':
        activeStep = 2;
        break;
      case 'READY_FOR_PICKUP':
        activeStep = 3;
        break;
      case 'PICKED_UP':
        activeStep = 4;
        break;
      case 'CANCELED':
        activeStep = 0;
        break;
    }

    final t = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStep(0, activeStep, PhosphorIconsRegular.check, PhosphorIconsFill.check, t?.translate('step_new') ?? 'New'),
          _buildLine(0, activeStep, terminalStatus: 'PICKED_UP'),
          _buildStep(1, activeStep, PhosphorIconsRegular.wallet, PhosphorIconsFill.wallet, t?.translate('step_payment') ?? 'Payment'),
          _buildLine(1, activeStep, terminalStatus: 'PICKED_UP'),
          _buildStep(2, activeStep, PhosphorIconsRegular.cookingPot, PhosphorIconsFill.cookingPot, t?.translate('step_preparing') ?? 'Preparing'),
          _buildLine(2, activeStep, terminalStatus: 'PICKED_UP'),
          _buildStep(3, activeStep, PhosphorIconsRegular.shoppingBag, PhosphorIconsFill.shoppingBag, t?.translate('step_ready') ?? 'Ready'),
          _buildLine(3, activeStep, terminalStatus: 'PICKED_UP'),
          _buildStep(4, activeStep, PhosphorIconsRegular.checkCircle, PhosphorIconsFill.checkCircle, t?.translate('tab_picked_up') ?? 'Picked up'),
        ],
      ),
    );
  }

  Widget _buildDeliveryProgress() {
    int activeStep = 0;
    switch (widget.status) {
      case 'PENDING':
      case 'REVISED':
        activeStep = 0;
        break;
      case 'PAYMENT_SLIP_REQUESTED':
      case 'AWAITING_APPROVAL':
      case 'PAYMENT_VERIFIED':
        activeStep = 1;
        break;
      case 'COOKING':
      case 'READY_FOR_PICKUP':
        activeStep = 2;
        break;
      case 'ON_THE_WAY':
        activeStep = 3;
        break;
      case 'DELIVERED':
        activeStep = 4;
        break;
      case 'CANCELED':
        activeStep = 0;
        break;
    }

    final t = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStep(0, activeStep, PhosphorIconsRegular.check, PhosphorIconsFill.check, t?.translate('step_new') ?? 'New'),
          _buildLine(0, activeStep),
          _buildStep(1, activeStep, PhosphorIconsRegular.wallet, PhosphorIconsFill.wallet, t?.translate('step_payment') ?? 'Payment'),
          _buildLine(1, activeStep),
          _buildStep(2, activeStep, PhosphorIconsRegular.cookingPot, PhosphorIconsFill.cookingPot, t?.translate('step_preparing') ?? 'Preparing'),
          _buildLine(2, activeStep),
          _buildStep(3, activeStep, PhosphorIconsRegular.moped, PhosphorIconsFill.moped, t?.translate('step_on_way') ?? 'On way'),
          _buildLine(3, activeStep),
          _buildStep(4, activeStep, PhosphorIconsRegular.houseLine, PhosphorIconsFill.houseLine, t?.translate('step_done') ?? 'Done'),
        ],
      ),
    );
  }

  bool get _isTerminalStatus {
    final status = widget.status.toUpperCase();
    if (widget.isVerifiedDelivery) {
      return status == 'DELIVERED' || status == 'PICKED_UP' || status == 'COMPLETED';
    }
    if (widget.isPickup) return status == 'PICKED_UP';
    return status == 'DELIVERED';
  }

  String get _terminalStatus =>
      widget.isPickup ? 'PICKED_UP' : 'DELIVERED';

  Widget _buildStep(int step, int activeStep, IconData icon, IconData activeIcon, String label) {
    final bool isActive = step <= activeStep;
    final bool isCurrent =
        step == activeStep && !_isTerminalStatus && widget.status != 'CANCELED';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: isActive ? null : (Theme.of(context).brightness == Brightness.dark ? Theme.of(context).cardColor : (Theme.of(context).brightness == Brightness.dark ? Theme.of(context).cardColor : (Theme.of(context).brightness == Brightness.dark ? Theme.of(context).cardColor : const Color(0xFFF1F5F9)))),
            gradient: isActive
                ? LinearGradient(
                    colors: AppColors.primaryGradient.colors
                        .map((c) => c.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.3 : 0.15))
                        .toList(),
                  )
                : null,
            shape: BoxShape.circle,
            boxShadow: isCurrent
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.2),
                      blurRadius: 8,
                      spreadRadius: 2,
                    )
                  ]
                : null,
            border: Border.all(
              color: isActive ? AppColors.primary.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.4 : 0.2) : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : Theme.of(context).dividerColor),
              width: 2,
            ),
          ),
          child: isActive
              ? ShaderMask(
                  shaderCallback: (bounds) => AppColors.primaryGradient.createShader(bounds),
                  child: Icon(
                    activeIcon,
                    size: 18,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  icon,
                  size: 18,
                  color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                ),
        ),
        SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
            color: isCurrent 
                ? (Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF1E293B))
                : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
          ),
        ),
      ],
    );
  }

  Widget _buildLine(int step, int activeStep, {String? terminalStatus}) {
    final terminal = terminalStatus ?? _terminalStatus;
    final bool isCompleted = step < activeStep;
    final bool isProcessing =
        step == activeStep &&
        widget.status.toUpperCase() != terminal &&
        widget.status != 'CANCELED';
    
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 18.0),
        child: SizedBox(
          height: 3,
          child: Stack(
            children: [
              // Background track
              Container(
                height: 3,
                color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : Theme.of(context).dividerColor,
              ),
              if (isCompleted)
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                  ),
                ),
              if (isProcessing)
                AnimatedBuilder(
                  animation: _lineController,
                  builder: (context, child) {
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        return Stack(
                          clipBehavior: Clip.none,
                          fit: StackFit.loose,
                          children: [
                            // Growing fill line with gradient
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                width: width * _lineController.value,
                                height: 3,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(2),
                                  gradient: LinearGradient(
                                    colors: [
                                      AppColors.primary.withValues(alpha: 0.1),
                                      AppColors.primary,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
