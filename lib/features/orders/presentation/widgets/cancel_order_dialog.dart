import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/presentation/widgets/keyboard_padding_wrapper.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

class CancelReasonItem {
  final String id;
  final String en;
  final String my;
  final String th;
  final IconData icon;

  const CancelReasonItem({
    required this.id,
    required this.en,
    required this.my,
    required this.th,
    required this.icon,
  });

  String getLocalized(String langCode) {
    switch (langCode) {
      case 'my':
        return my;
      case 'th':
        return th;
      default:
        return en;
    }
  }
}

class CancelOrderDialog extends StatefulWidget {
  const CancelOrderDialog({super.key});

  @override
  State<CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<CancelOrderDialog> {
  late final TextEditingController _customReasonController;
  late final FocusNode _customFocusNode;

  static const List<CancelReasonItem> _predefinedReasons = [
    CancelReasonItem(
      id: 'out_of_stock',
      en: 'Item out of stock / Ingredients unavailable',
      my: 'ကုန်ပစ္စည်း / ဟင်းပွဲ ပါဝင်ပစ္စည်းများ ပြတ်လပ်နေပါသည်',
      th: 'สินค้าหมด / วัตถุดิบหมด',
      icon: PhosphorIconsRegular.package,
    ),
    CancelReasonItem(
      id: 'kitchen_busy',
      en: 'Kitchen too busy / High order volume',
      my: 'မီးဖိုချောင် အော်ဒါများပြားလွန်းနေပါသည်',
      th: 'คิวยาว ออเดอร์ล้น မီးဖိုချောင်မအားပါ',
      icon: PhosphorIconsRegular.cookingPot,
    ),
    CancelReasonItem(
      id: 'outside_delivery',
      en: 'Outside delivery area / Rider unavailable',
      my: 'ပို့ဆောင်ရမည့်နေရာ ဝေးလွန်း/မရောက်နိုင်ပါ',
      th: 'อยู่นอกพื้นที่จัดส่ง / ไม่มีไรเดอร์',
      icon: PhosphorIconsRegular.mapPin,
    ),
    CancelReasonItem(
      id: 'shop_closing',
      en: 'Shop is closing soon / Already closed',
      my: 'ဆိုင်ပိတ်ချိန်နီးကပ် / ဆိုင်ပိတ်သွားပါပြီ',
      th: 'ร้านใกล้จะปิด / ปิดแล้ว',
      icon: PhosphorIconsRegular.storefront,
    ),
    CancelReasonItem(
      id: 'customer_request',
      en: 'Customer requested cancellation',
      my: 'ဝယ်ယူသူမှ အော်ဒါဖျက်သိမ်းပေးရန် တောင်းဆိုထားပါသည်',
      th: 'ลูกค้าร้องขอยกเลิกออเดอร์',
      icon: PhosphorIconsRegular.userCircle,
    ),
    CancelReasonItem(
      id: 'menu_error',
      en: 'Price or menu item error',
      my: 'ဈေးနှုန်း သို့မဟုတ် မီနူးအချက်အလက် မှားယွင်းခြင်း',
      th: 'ราคาหรือรายการอาหารผิดพลาด',
      icon: PhosphorIconsRegular.tag,
    ),
    CancelReasonItem(
      id: 'other',
      en: 'Other reason (Specify)',
      my: 'အခြားအကြောင်းပြချက် (ကိုယ်တိုင်ဖြည့်စွက်မည်)',
      th: 'เหตุผลอื่นๆ (ระบุเอง)',
      icon: PhosphorIconsRegular.chatText,
    ),
  ];

  String _selectedReasonId = 'out_of_stock';

  @override
  void initState() {
    super.initState();
    _customReasonController = TextEditingController();
    _customFocusNode = FocusNode();
  }

  @override
  void dispose() {
    final controllerToDispose = _customReasonController;
    final focusNodeToDispose = _customFocusNode;
    Future.delayed(const Duration(milliseconds: 500), () {
      controllerToDispose.dispose();
      focusNodeToDispose.dispose();
    });
    super.dispose();
  }

  String _getFinalReason(String langCode) {
    if (_selectedReasonId == 'other') {
      final customText = _customReasonController.text.trim();
      if (customText.isNotEmpty) {
        return customText;
      }
      return 'Other reason';
    }
    final match = _predefinedReasons.firstWhere(
      (r) => r.id == _selectedReasonId,
      orElse: () => _predefinedReasons.first,
    );
    return match.getLocalized(langCode);
  }

  bool get _canSubmit {
    if (_selectedReasonId == 'other') {
      return _customReasonController.text.trim().isNotEmpty;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final langCode = t?.locale.languageCode ?? 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryRed = const Color(0xFFEF4444);

    return KeyboardPaddingWrapper(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.12),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top Drag Handle & Title Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white24 : Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: primaryRed.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          PhosphorIconsBold.warningCircle,
                          color: primaryRed,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t?.translate('cancel_order') ?? 'Cancel Order',
                              style: GoogleFonts.poppins(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).textTheme.bodyLarge?.color,
                              ),
                            ),
                            Text(
                              langCode == 'my'
                                  ? 'အော်ဒါပယ်ဖျက်ရခြင်း အကြောင်းပြချက် ရွေးချယ်ပေးပါ'
                                  : (langCode == 'th'
                                      ? 'กรุณาเลือกเหตุผลในการยกเลิกออเดอร์'
                                      : 'Select cancellation reason below'),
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
                  const SizedBox(height: 14),
                  Divider(color: Theme.of(context).dividerColor.withValues(alpha: 0.5), height: 1),
                ],
              ),
            ),

            // Scrollable List of Predefined Reasons
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      langCode == 'my'
                          ? 'အကြောင်းပြချက်များ (ကလစ်နှိပ်၍ ရွေးပါ):'
                          : (langCode == 'th'
                              ? 'เลือกเหตุผล:'
                              : 'Cancellation Reason (Auto-Select):'),
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Predefined Reason Cards
                    ..._predefinedReasons.map((reason) {
                      final isSelected = _selectedReasonId == reason.id;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            setState(() {
                              _selectedReasonId = reason.id;
                            });
                            if (reason.id == 'other') {
                              Future.delayed(const Duration(milliseconds: 100), () {
                                if (mounted) {
                                  _customFocusNode.requestFocus();
                                }
                              });
                            } else {
                              FocusScope.of(context).unfocus();
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? primaryRed.withValues(alpha: isDark ? 0.16 : 0.08)
                                  : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? primaryRed
                                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                width: isSelected ? 1.6 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  reason.icon,
                                  size: 19,
                                  color: isSelected ? primaryRed : const Color(0xFF94A3B8),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    reason.getLocalized(langCode),
                                    style: GoogleFonts.poppins(
                                      fontSize: 13.5,
                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                      color: isSelected
                                          ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected ? primaryRed : const Color(0xFFCBD5E1),
                                      width: isSelected ? 5.5 : 1.5,
                                    ),
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                    // Custom input when "other" is selected
                    if (_selectedReasonId == 'other') ...[
                      const SizedBox(height: 6),
                      TextField(
                        controller: _customReasonController,
                        focusNode: _customFocusNode,
                        maxLines: 3,
                        onChanged: (_) => setState(() {}),
                        style: GoogleFonts.poppins(fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: langCode == 'my'
                              ? 'အခြားအကြောင်းပြချက်ကို ဤနေရာတွင် ရေးပါ...'
                              : (langCode == 'th'
                                  ? 'พิมพ์เหตุผลอื่นๆ ที่นี่...'
                                  : 'Type custom cancellation reason here...'),
                          hintStyle: GoogleFonts.poppins(
                            fontSize: 13,
                            color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                          ),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: primaryRed.withValues(alpha: 0.5)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: primaryRed, width: 1.8),
                          ),
                          contentPadding: const EdgeInsets.all(14),
                        ),
                      ),
                    ],

                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),

            // Bottom Buttons (No Go Back / Yes Cancel)
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.of(context).padding.bottom + 16,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color: isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            t?.translate('no_go_back') ?? 'No, Go Back',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white70
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _canSubmit
                            ? () {
                                FocusScope.of(context).unfocus();
                                final reason = _getFinalReason(langCode);
                                Navigator.pop(context, reason);
                              }
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryRed,
                          disabledBackgroundColor: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: isDark
                              ? Colors.white38
                              : const Color(0xFF94A3B8),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            t?.translate('yes_cancel_order') ??
                                'Yes, Cancel Order',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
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
}
