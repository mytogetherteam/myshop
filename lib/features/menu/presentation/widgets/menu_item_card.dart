import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:my_shop/core/presentation/widgets/primary_gradient_switch.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../data/models/menu_item_model.dart';
import '../../../../core/presentation/widgets/global_modal.dart';
import '../../../../core/presentation/widgets/confirmation_sheet.dart';

import '../../../../core/utils/price_formatter.dart';
import '../../../../core/utils/app_colors.dart';
import '../../../../core/presentation/widgets/gradient_widgets.dart';
import 'package:my_shop/core/localization/app_localizations.dart';

/// MenuItemCard — Premium card style with wide, appetizing food thumbnails.
/// ═════════════════════════════════════════════════════════════════════════
class MenuItemCard extends StatefulWidget {
  final MenuItemModel item;
  final ValueChanged<bool>? onAvailabilityChanged;
  final ValueChanged<bool>? onPublishStatusChanged;
  final VoidCallback? onTap;

  const MenuItemCard({
    super.key,
    required this.item,
    this.onAvailabilityChanged,
    this.onPublishStatusChanged,
    this.onTap,
  });

  @override
  State<MenuItemCard> createState() => _MenuItemCardState();
}

class _MenuItemCardState extends State<MenuItemCard> {
  late bool _inStock;
  late bool _isPublished;

  @override
  void initState() {
    super.initState();
    _inStock = widget.item.isAvailable;
    _isPublished = widget.item.publishStatus == 'PUBLISHED';
  }

  @override
  void didUpdateWidget(MenuItemCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.isAvailable != widget.item.isAvailable) {
      _inStock = widget.item.isAvailable;
    }
    if (oldWidget.item.publishStatus != widget.item.publishStatus) {
      _isPublished = widget.item.publishStatus == 'PUBLISHED';
    }
  }

  // ─── helpers ────────────────────────────────────────────────────────────
  bool get _isActive => _isPublished && _inStock;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap?.call();
          },
          borderRadius: BorderRadius.circular(16),
          child: Opacity(
            opacity: _isActive ? 1.0 : 0.72,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // ── Thumbnail (Wider 92 × 80) ────────────────────────
                  _buildThumbnail(isDark),
                  const SizedBox(width: 12),

                  // ── Name & Price Info ────────────────────────────────
                  Expanded(
                    child: _buildInfo(isDark),
                  ),
                  const SizedBox(width: 8),

                  // ── Action switches ──────────────────────────────────
                  _buildActionSwitches(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 92 × 80 rounded thumbnail with status overlays ─────────────────────
  Widget _buildThumbnail(bool isDark) {
    const double imgWidth = 92;
    const double imgHeight = 80;

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: widget.item.imageUrl != null &&
                  widget.item.imageUrl!.isNotEmpty
              ? CachedNetworkImage(
                  imageUrl: widget.item.imageUrl!,
                  width: imgWidth,
                  height: imgHeight,
                  memCacheWidth: 250,
                  memCacheHeight: 220,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => _buildPlaceholder(imgWidth, imgHeight, isDark),
                  errorWidget: (_, __, ___) => _buildPlaceholder(imgWidth, imgHeight, isDark),
                )
              : _buildPlaceholder(imgWidth, imgHeight, isDark),
        ),
        // Overlay when unavailable / out of stock
        if (!_inStock)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Text(
                    'SOLD OUT',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (!_isPublished)
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.70),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'DRAFT',
                style: GoogleFonts.poppins(
                  color: const Color(0xFFFBBF24),
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlaceholder(double width, double height, bool isDark) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Icon(
          Icons.fastfood_rounded,
          color: isDark ? Colors.white30 : const Color(0xFFCBD5E1),
          size: 28,
        ),
      ),
    );
  }

  // ── Name + Myanmar name + price ────────────────────────────────────────
  Widget _buildInfo(bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // English / primary name
        Text(
          widget.item.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
            height: 1.25,
          ),
        ),

        // Myanmar name (secondary, only when different)
        if (widget.item.nameMm != null &&
            widget.item.nameMm!.isNotEmpty &&
            widget.item.nameMm != widget.item.nameEn) ...[
          const SizedBox(height: 2),
          Text(
            widget.item.nameMm!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w400,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.65)
                  : const Color(0xFF64748B),
              height: 1.2,
            ),
          ),
        ],

        const SizedBox(height: 6),

        // Price row
        _buildPriceRow(),
      ],
    );
  }

  Widget _buildPriceRow() {
    final hasDiscount = widget.item.originalPrice != null &&
        widget.item.price > 0 &&
        widget.item.originalPrice! > widget.item.price;

    if (hasDiscount) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.item.originalPrice!.toFormattedPrice(
              currency: widget.item.currency ?? 'K',
            ),
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF94A3B8),
              decoration: TextDecoration.lineThrough,
            ),
          ),
          const SizedBox(width: 6),
          GradientText(
            widget.item.price.toFormattedPrice(
              currency: widget.item.currency ?? 'K',
            ),
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      );
    }

    final displayPrice = widget.item.price > 0
        ? widget.item.price
        : widget.item.originalPrice;

    if (displayPrice != null && displayPrice > 0) {
      return GradientText(
        displayPrice.toFormattedPrice(
          currency: widget.item.currency ?? 'K',
        ),
        style: GoogleFonts.poppins(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    return const SizedBox.shrink();
  }

  // ── Publish + Available switches in a compact column ──────────────────
  Widget _buildActionSwitches() {
    final t = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildSwitch(
          value: _isPublished,
          label: _isPublished
              ? (t?.translate('published') ?? 'Published')
              : (t?.translate('draft') ?? 'Draft'),
          onChanged: (value) {
            HapticFeedback.lightImpact();
            GlobalModal.show(
              context: context,
              child: ConfirmationSheet(
                title: value
                    ? (t?.translate('publish_item') ?? 'Publish Item?')
                    : (t?.translate('unpublish_item') ?? 'Un-publish Item?'),
                message: value
                    ? (t?.translate('publish_item_desc') ??
                        'This item will be visible to customers on the app.')
                    : (t?.translate('unpublish_item_desc') ??
                        'This item will be hidden from customers and saved as a draft.'),
                confirmLabel: value
                    ? (t?.translate('publish') ?? 'Publish')
                    : (t?.translate('unpublish') ?? 'Un-publish'),
                confirmColor:
                    value ? AppColors.primary : AppColors.onSurfaceVariant,
                onConfirm: () {
                  setState(() => _isPublished = value);
                  widget.onPublishStatusChanged?.call(value);
                },
              ),
            );
          },
          activeColor: AppColors.primary,
        ),
        const SizedBox(height: 8),
        _buildSwitch(
          value: _inStock,
          label: _inStock
              ? (t?.translate('available') ?? 'Available')
              : (t?.translate('unavailable') ?? 'Unavailable'),
          onChanged: (value) {
            HapticFeedback.lightImpact();
            GlobalModal.show(
              context: context,
              child: ConfirmationSheet(
                title: value
                    ? (t?.translate('mark_available') ?? 'Mark as Available?')
                    : (t?.translate('mark_unavailable') ??
                        'Mark as Unavailable?'),
                message: value
                    ? (t?.translate('mark_available_desc') ??
                        'This item will be available for customers to order.')
                    : (t?.translate('mark_unavailable_desc') ??
                        'This item will be hidden or marked as unavailable for customers.'),
                confirmLabel: value
                    ? (t?.translate('mark_available_btn') ?? 'Mark Available')
                    : (t?.translate('mark_unavailable_btn') ??
                        'Mark Unavailable'),
                confirmColor: value ? AppColors.primary : AppColors.error,
                onConfirm: () {
                  setState(() => _inStock = value);
                  widget.onAvailabilityChanged?.call(value);
                },
              ),
            );
          },
          activeColor: AppColors.primary,
        ),
      ],
    );
  }

  Widget _buildSwitch({
    required bool value,
    required String label,
    required ValueChanged<bool> onChanged,
    required Color activeColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PrimaryGradientSwitch(value: value, onChanged: onChanged),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: value ? activeColor : const Color(0xFF94A3B8),
          ),
        ),
      ],
    );
  }
}
