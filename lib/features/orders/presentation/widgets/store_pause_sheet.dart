import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';

class StorePauseSheet extends StatefulWidget {
  final bool initialIsPaused;
  final int initialRemainingMinutes;
  final ValueChanged<bool>? onStatusChanged;

  const StorePauseSheet({
    super.key,
    required this.initialIsPaused,
    required this.initialRemainingMinutes,
    this.onStatusChanged,
  });

  static Future<bool?> show(
    BuildContext context, {
    required bool isPaused,
    required int remainingMinutes,
    ValueChanged<bool>? onStatusChanged,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StorePauseSheet(
        initialIsPaused: isPaused,
        initialRemainingMinutes: remainingMinutes,
        onStatusChanged: onStatusChanged,
      ),
    );
  }

  @override
  State<StorePauseSheet> createState() => _StorePauseSheetState();
}

class _StorePauseSheetState extends State<StorePauseSheet> {
  late int _selectedMinutes;
  bool _isSaving = false;

  final List<Map<String, dynamic>> _presets = [
    {
      'minutes': 15,
      'title': '15 Mins',
      'titleMm': '၁၅ မိနစ်',
      'desc': 'Quick rush',
      'icon': PhosphorIconsBold.timer,
    },
    {
      'minutes': 30,
      'title': '30 Mins',
      'titleMm': 'မိနစ် ၃၀',
      'desc': 'Recommended rush',
      'icon': PhosphorIconsBold.coffee,
    },
    {
      'minutes': 60,
      'title': '1 Hour',
      'titleMm': '၁ နာရီ',
      'desc': 'Restock prep',
      'icon': PhosphorIconsBold.clockCountdown,
    },
    {
      'minutes': 120,
      'title': '2 Hours',
      'titleMm': '၂ နာရီ',
      'desc': 'Extended pause',
      'icon': PhosphorIconsBold.hourglassMedium,
    },
    {
      'minutes': -1,
      'title': 'Rest of Today',
      'titleMm': 'ယနေ့တစ်နေ့လုံး',
      'desc': 'Reopens tomorrow 4AM',
      'icon': PhosphorIconsBold.moonStars,
    },
    {
      'minutes': 0,
      'title': 'Open Now',
      'titleMm': 'ချက်ချင်းပြန်ဖွင့်မည်',
      'desc': 'Resume orders now',
      'icon': PhosphorIconsBold.storefront,
    },
  ];

  @override
  void initState() {
    super.initState();
    _selectedMinutes = widget.initialIsPaused
        ? (widget.initialRemainingMinutes > 0 ? widget.initialRemainingMinutes : 30)
        : 30;
  }

  Future<void> _applyPause() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    try {
      await ApiClient().dio.post(
        '/api/shop/orders/store-pause',
        data: {
          'pauseMinutes': _selectedMinutes,
        },
      );

      final isPaused = _selectedMinutes != 0;
      widget.onStatusChanged?.call(isPaused);

      if (mounted) {
        Navigator.pop(context, isPaused);
        AppDialog.showToast(
          context,
          isPaused
              ? 'Store paused for ${_selectedMinutes == -1 ? "today" : "$_selectedMinutes mins"}. Orders temporarily paused.'
              : 'Store is now LIVE and accepting orders!',
          isError: false,
        );
      }
    } catch (e) {
      if (mounted) {
        AppDialog.showToast(
          context,
          'Failed to update store pause status. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 14,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: widget.initialIsPaused
                      ? const Color(0xFFFEF3C7)
                      : const Color(0xFFECFDF5),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  widget.initialIsPaused
                      ? PhosphorIconsBold.pauseCircle
                      : PhosphorIconsBold.storefront,
                  color: widget.initialIsPaused
                      ? const Color(0xFFD97706)
                      : const Color(0xFF059669),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Store Pause / Snooze',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).textTheme.bodyLarge?.color,
                      ),
                    ),
                    Text(
                      'ဆိုင်ခေတ္တပိတ်ထားမည့် အချိန်သတ်မှတ်ပါ',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Live Status Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: widget.initialIsPaused
                  ? (isDark ? const Color(0xFF78350F).withValues(alpha: 0.3) : const Color(0xFFFFFBEB))
                  : (isDark ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFFF0FDF4)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: widget.initialIsPaused
                    ? const Color(0xFFFBBF24)
                    : const Color(0xFF34D399),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  widget.initialIsPaused
                      ? PhosphorIconsBold.warningCircle
                      : PhosphorIconsBold.checkCircle,
                  color: widget.initialIsPaused
                      ? const Color(0xFFD97706)
                      : const Color(0xFF059669),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.initialIsPaused
                        ? 'Current status: Paused (approx. ${widget.initialRemainingMinutes} mins left)'
                        : 'Current status: OPEN & accepting delivery orders',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: widget.initialIsPaused
                          ? const Color(0xFFB45309)
                          : const Color(0xFF047857),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Text(
            'SELECT PAUSE DURATION (BADGE OPTIONS):',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 10),

          // Badge Card Style Grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _presets.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.2,
            ),
            itemBuilder: (context, index) {
              final preset = _presets[index];
              final minutes = preset['minutes'] as int;
              final isSelected = _selectedMinutes == minutes;
              final isResumeCard = minutes == 0;

              return InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedMinutes = minutes);
                },
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isResumeCard
                            ? const Color(0xFF10B981).withValues(alpha: 0.15)
                            : AppColors.primary.withValues(alpha: 0.12))
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected
                          ? (isResumeCard ? const Color(0xFF10B981) : AppColors.primary)
                          : (isDark ? const Color(0xFF475569) : const Color(0xFFE2E8F0)),
                      width: isSelected ? 2.0 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? (isResumeCard ? const Color(0xFF10B981) : AppColors.primary)
                              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          preset['icon'] as IconData,
                          size: 16,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF64748B)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              preset['title'] as String,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                color: isSelected
                                    ? (isResumeCard ? const Color(0xFF047857) : AppColors.primary)
                                    : Theme.of(context).textTheme.bodyLarge?.color,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              preset['desc'] as String,
                              style: GoogleFonts.poppins(
                                fontSize: 9.5,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (isSelected)
                        Icon(
                          PhosphorIconsBold.checkCircle,
                          size: 16,
                          color: isResumeCard ? const Color(0xFF10B981) : AppColors.primary,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 20),

          // Apply button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isSaving ? null : _applyPause,
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedMinutes == 0
                    ? const Color(0xFF10B981)
                    : AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _selectedMinutes == 0
                              ? PhosphorIconsBold.play
                              : PhosphorIconsBold.pause,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _selectedMinutes == 0
                              ? 'Resume Store (ဆိုင်ပြန်ဖွင့်မည်)'
                              : 'Set Pause for ${_selectedMinutes == -1 ? "Today" : "$_selectedMinutes Mins"}',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
