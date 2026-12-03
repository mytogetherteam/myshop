import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/core/presentation/widgets/primary_gradient_switch.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';

class DeliveryRulesPolicyPage extends StatefulWidget {
  const DeliveryRulesPolicyPage({super.key});

  @override
  State<DeliveryRulesPolicyPage> createState() => _DeliveryRulesPolicyPageState();
}

class _DeliveryRulesPolicyPageState extends State<DeliveryRulesPolicyPage> {
  bool _isLoading = true;
  bool _isUpdatingKitchen = false;

  // Dynamic Policy Values from Admin Panel (with safe defaults)
  int _riderWaitWarnMinutes = 7;
  int _riderWaitFineMinutes = 10;
  int _riderWaitFineThb = 40;
  int _maxUnpaidPenaltyStrikes = 3;
  bool _autoRedispatchOnEnRouteCancel = true;
  int _defaultPrepTimeMinutes = 15;
  int _busyModeExtraMinutes = 15;
  String? _policyTitleEn;
  String? _policyTitleMm;
  String? _policyTitleTh;
  String? _policyNotesEn;
  String? _policyNotesMm;
  String? _policyNotesTh;

  // Shop Penalty Status
  int _unpaidStrikesCount = 0;
  int _unpaidFineTotalThb = 0;
  bool _isLalamoveDispatchLocked = false;
  List<Map<String, dynamic>> _penalties = [];

  // Kitchen Busy Mode & Prep Time
  bool _busyModeEnabled = false;
  int _prepTimeMinutes = 15;

  @override
  void initState() {
    super.initState();
    _fetchPolicyAndShopStatus();
  }

  Future<void> _fetchPolicyAndShopStatus() async {
    setState(() => _isLoading = true);
    try {
      final res = await ApiClient().dio.get('/api/shop/orders/delivery-policy');
      final rawData = res.data is Map
          ? (res.data['data'] is Map ? res.data['data'] : res.data)
          : null;
      if (rawData is Map) {
        _applySummaryMap(Map<String, dynamic>.from(rawData));
      } else {
        await _fetchPublicPolicyFallback();
      }
    } catch (_) {
      await _fetchPublicPolicyFallback();
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchPublicPolicyFallback() async {
    try {
      final res = await ApiClient().dio.get('/api/delivery-range/policy');
      final data = res.data is Map
          ? (res.data['data'] is Map ? res.data['data'] : res.data)
          : null;
      if (data is Map && data['policy'] is Map) {
        _applyPolicyMap(Map<String, dynamic>.from(data['policy']));
      }
    } catch (_) {
      // Keep default values
    }
  }

  void _applySummaryMap(Map<String, dynamic> summary) {
    _unpaidStrikesCount =
        int.tryParse(summary['unpaidStrikesCount']?.toString() ?? '0') ?? 0;
    _unpaidFineTotalThb =
        int.tryParse(summary['unpaidFineTotalThb']?.toString() ?? '0') ?? 0;
    _isLalamoveDispatchLocked = summary['isLalamoveDispatchLocked'] == true;

    if (summary['policy'] is Map) {
      _applyPolicyMap(Map<String, dynamic>.from(summary['policy']));
    }
    if (summary['kitchenStatus'] is Map) {
      final k = Map<String, dynamic>.from(summary['kitchenStatus']);
      _busyModeEnabled = k['busyModeEnabled'] == true;
      _prepTimeMinutes =
          int.tryParse(k['prepTimeMinutes']?.toString() ?? '15') ??
              _defaultPrepTimeMinutes;
    }
    if (summary['penalties'] is List) {
      _penalties = (summary['penalties'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
  }

  void _applyPolicyMap(Map<String, dynamic> p) {
    _riderWaitWarnMinutes =
        int.tryParse(p['riderWaitWarnMinutes']?.toString() ?? '7') ?? 7;
    _riderWaitFineMinutes =
        int.tryParse(p['riderWaitFineMinutes']?.toString() ?? '10') ?? 10;
    _riderWaitFineThb =
        int.tryParse(p['riderWaitFineThb']?.toString() ?? '40') ?? 40;
    _maxUnpaidPenaltyStrikes =
        int.tryParse(p['maxUnpaidPenaltyStrikes']?.toString() ?? '3') ?? 3;
    _autoRedispatchOnEnRouteCancel =
        p['autoRedispatchOnEnRouteCancel'] != false;
    _defaultPrepTimeMinutes =
        int.tryParse(p['defaultPrepTimeMinutes']?.toString() ?? '15') ?? 15;
    _busyModeExtraMinutes =
        int.tryParse(p['busyModeExtraMinutes']?.toString() ?? '15') ?? 15;
    String? nonEmpty(dynamic v) {
      final s = v?.toString().trim();
      return (s != null && s.isNotEmpty) ? s : null;
    }
    _policyTitleEn = nonEmpty(p['policyTitleEn']) ?? _policyTitleEn;
    _policyTitleMm = nonEmpty(p['policyTitleMm']) ?? _policyTitleMm;
    _policyTitleTh = nonEmpty(p['policyTitleTh']) ?? _policyTitleTh;
    _policyNotesEn = nonEmpty(p['policyNotesEn']) ?? _policyNotesEn;
    _policyNotesMm = nonEmpty(p['policyNotesMm']) ?? _policyNotesMm;
    _policyNotesTh = nonEmpty(p['policyNotesTh']) ?? _policyNotesTh;
  }

  String _tr(
    BuildContext context,
    String key,
    String fallback, [
    Map<String, String> params = const {},
  ]) {
    final t = AppLocalizations.of(context);
    final raw = t?.translate(key);
    String text = (raw == null || raw == key) ? fallback : raw;
    params.forEach((k, v) {
      text = text.replaceAll('{$k}', v);
    });
    return text;
  }

  String _localizedPolicyTitle(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    if (lang == 'my' && _policyTitleMm != null) return _policyTitleMm!;
    if (lang == 'th' && _policyTitleTh != null) return _policyTitleTh!;
    if (lang == 'en' && _policyTitleEn != null) return _policyTitleEn!;
    return _tr(
      context,
      'delivery_rules_default_policy_title',
      'Lalamove Delivery Rules & Penalty Policy',
    );
  }

  String _localizedPolicyNotes(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    if (lang == 'my' && _policyNotesMm != null) return _policyNotesMm!;
    if (lang == 'th' && _policyNotesTh != null) return _policyNotesTh!;
    if (lang == 'en' && _policyNotesEn != null) return _policyNotesEn!;
    return _tr(
      context,
      'delivery_rules_default_policy_notes',
      'Dispatch Lalamove only when food is cooked and ready for packaging within 3 minutes. If a rider arrives at your store, waits beyond the maximum free waiting time, and cancels the delivery, a late-waiting penalty fine will be issued.',
    );
  }

  Future<void> _updateKitchenStatus({
    bool? busyMode,
    int? prepTime,
  }) async {
    if (_isUpdatingKitchen) return;
    final nextBusy = busyMode ?? _busyModeEnabled;
    final nextPrep = prepTime ?? _prepTimeMinutes;
    setState(() {
      _isUpdatingKitchen = true;
      _busyModeEnabled = nextBusy;
      _prepTimeMinutes = nextPrep;
    });
    HapticFeedback.lightImpact();

    try {
      await ApiClient().dio.post(
        '/api/shop/orders/kitchen-status',
        data: {
          'busyModeEnabled': nextBusy,
          'prepTimeMinutes': nextPrep,
        },
      );
      if (mounted) {
        AppDialog.showToast(
          context,
          nextBusy
              ? _tr(
                  context,
                  'delivery_rules_toast_busy_on',
                  'Kitchen Busy Mode enabled (+{mins} mins)',
                  {'mins': '$_busyModeExtraMinutes'},
                )
              : _tr(
                  context,
                  'delivery_rules_toast_prep_updated',
                  'Kitchen prep time updated ({mins}m)',
                  {'mins': '$nextPrep'},
                ),
          isError: false,
        );
      }
    } catch (_) {
      // Optimistic state already updated
    } finally {
      if (mounted) {
        setState(() => _isUpdatingKitchen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectivePrepMins = _busyModeEnabled
        ? _prepTimeMinutes + _busyModeExtraMinutes
        : _prepTimeMinutes;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Theme.of(context).cardColor,
        elevation: 0,
        centerTitle: false,
        leading: IconButton(
          icon: Icon(
            PhosphorIconsRegular.arrowLeft,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          _tr(
            context,
            'delivery_rules_page_title',
            'Delivery Rules & Penalty Policy',
          ),
          style: GoogleFonts.poppins(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _fetchPolicyAndShopStatus,
            icon: Icon(
              PhosphorIconsRegular.arrowsClockwise,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchPolicyAndShopStatus,
        color: AppColors.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Primary Gradient Hero Card: Shop Penalty & Strike Meter
              _buildHeroStrikeCard(),
              const SizedBox(height: 18),

              // 2. Standard Delivery App Kitchen Prep Time & Busy Mode Card
              _buildKitchenBusyModeCard(isDark, effectivePrepMins),
              const SizedBox(height: 18),

              // 3. Dynamic Admin-Controlled Lalamove Waiting & Penalty Rules
              _buildDynamicRulesSection(isDark),
              const SizedBox(height: 18),

              // 4. Shop Penalty History Section
              _buildPenaltyHistorySection(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroStrikeCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.32),
            blurRadius: 20,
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
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isLalamoveDispatchLocked
                            ? PhosphorIconsFill.lockKey
                            : PhosphorIconsFill.shieldCheck,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _isLalamoveDispatchLocked
                              ? _tr(
                                  context,
                                  'delivery_rules_dispatch_locked',
                                  'LALAMOVE DISPATCH LOCKED',
                                )
                              : _tr(
                                  context,
                                  'delivery_rules_dispatch_active',
                                  'LALAMOVE DISPATCH ACTIVE',
                                ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _tr(
                    context,
                    'delivery_rules_fine_badge',
                    'Fine: ฿{amount}',
                    {'amount': '$_unpaidFineTotalThb'},
                  ),
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _localizedPolicyTitle(context),
            style: GoogleFonts.poppins(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _localizedPolicyNotes(context),
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.92),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),

          // Visual Strike Meter
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        _tr(
                          context,
                          'delivery_rules_unpaid_strikes_label',
                          'Unpaid Penalty Strikes',
                        ),
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _tr(
                          context,
                          'delivery_rules_strikes_count',
                          '{count} / {max} Strikes',
                          {
                            'count': '$_unpaidStrikesCount',
                            'max': '$_maxUnpaidPenaltyStrikes',
                          },
                        ),
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: List.generate(_maxUnpaidPenaltyStrikes.clamp(1, 10), (index) {
                    final totalSlots = _maxUnpaidPenaltyStrikes.clamp(1, 10);
                    final isHit = index < _unpaidStrikesCount;
                    return Expanded(
                      child: Container(
                        height: 8,
                        margin: EdgeInsets.only(
                          right: index == totalSlots - 1 ? 0 : 6,
                        ),
                        decoration: BoxDecoration(
                          color: isHit
                              ? const Color(0xFFFDE047)
                              : Colors.white.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKitchenBusyModeCard(bool isDark, int effectivePrepMins) {
    final prepPresets = [15, 20, 25, 35];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _busyModeEnabled
              ? AppColors.primary.withValues(alpha: 0.45)
              : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
        ),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.transparent : Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  PhosphorIconsFill.cookingPot,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tr(
                        context,
                        'delivery_rules_kitchen_busy_title',
                        'Kitchen Busy Mode',
                      ),
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).textTheme.bodyLarge?.color,
                      ),
                    ),
                    Text(
                      _busyModeEnabled
                          ? _tr(
                              context,
                              'delivery_rules_kitchen_busy_on',
                              'Busy Mode ON • Total prep time ~{mins} mins',
                              {'mins': '$effectivePrepMins'},
                            )
                          : _tr(
                              context,
                              'delivery_rules_kitchen_busy_off',
                              'Normal Mode • Standard prep time ~{mins} mins',
                              {'mins': '$effectivePrepMins'},
                            ),
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        color: _busyModeEnabled
                            ? AppColors.primary
                            : Theme.of(context).textTheme.bodySmall?.color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              PrimaryGradientSwitch(
                value: _busyModeEnabled,
                onChanged: (val) => _updateKitchenStatus(busyMode: val),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _tr(
              context,
              'delivery_rules_prep_time_label',
              'Standard Prep Time',
            ),
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: prepPresets.map((mins) {
              final selected = _prepTimeMinutes == mins;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: mins == prepPresets.last ? 0 : 8),
                  child: InkWell(
                    onTap: () => _updateKitchenStatus(prepTime: mins),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        gradient: selected ? AppColors.primaryGradient : null,
                        color: selected
                            ? null
                            : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Text(
                          _tr(
                            context,
                            'delivery_rules_mins_short',
                            '{mins}m',
                            {'mins': '$mins'},
                          ),
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : Theme.of(context).textTheme.bodyLarge?.color,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildDynamicRulesSection(bool isDark) {
    final totalFineThb = _riderWaitFineThb * _maxUnpaidPenaltyStrikes;
    final rules = [
      {
        'icon': PhosphorIconsFill.bellRinging,
        'badge': _tr(
          context,
          'delivery_rules_rule1_badge',
          'After {warnMins} mins',
          {'warnMins': '$_riderWaitWarnMinutes'},
        ),
        'title': _tr(
          context,
          'delivery_rules_rule1_title',
          '1. Near-Timeout Warning',
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule1_desc',
          'Once a Lalamove rider has waited at your store for {warnMins} minutes, the Shop App will automatically send an alert notification and open a countdown warning modal.',
          {'warnMins': '$_riderWaitWarnMinutes'},
        ),
      },
      {
        'icon': PhosphorIconsFill.timer,
        'badge': _tr(
          context,
          'delivery_rules_rule2_badge',
          'Max {fineMins} mins',
          {'fineMins': '$_riderWaitFineMinutes'},
        ),
        'title': _tr(
          context,
          'delivery_rules_rule2_title',
          '2. Maximum Free Waiting Time',
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule2_desc',
          'Food must be handed over within {fineMins} minutes after the rider arrives at your store. Only tap "Dispatch Lalamove" when the order is cooked and almost ready.',
          {'fineMins': '$_riderWaitFineMinutes'},
        ),
      },
      {
        'icon': PhosphorIconsFill.gavel,
        'badge': _tr(
          context,
          'delivery_rules_rule3_badge',
          'Fine ฿{fineThb}',
          {'fineThb': '$_riderWaitFineThb'},
        ),
        'title': _tr(
          context,
          'delivery_rules_rule3_title',
          '3. Rider Cancellation Fine for Long Wait',
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule3_desc',
          'If a rider waits longer than {fineMins} minutes at your store without receiving the order and cancels the job, a waiting penalty fine of ฿{fineThb} will be charged to the store.',
          {
            'fineMins': '$_riderWaitFineMinutes',
            'fineThb': '$_riderWaitFineThb',
          },
        ),
      },
      {
        'icon': PhosphorIconsFill.lockKey,
        'badge': _tr(
          context,
          'delivery_rules_rule4_badge',
          'At {maxStrikes} strikes',
          {'maxStrikes': '$_maxUnpaidPenaltyStrikes'},
        ),
        'title': _tr(
          context,
          'delivery_rules_rule4_title',
          '4. Temporary Lalamove Lock ({maxStrikes}-Strike Rule)',
          {'maxStrikes': '$_maxUnpaidPenaltyStrikes'},
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule4_desc',
          'If unpaid penalties reach {maxStrikes} strikes (total ฿{totalFineThb}), Lalamove dispatch will be temporarily locked until you settle the balance with Admin.',
          {
            'maxStrikes': '$_maxUnpaidPenaltyStrikes',
            'totalFineThb': '$totalFineThb',
          },
        ),
      },
      {
        'icon': PhosphorIconsFill.arrowsClockwise,
        'badge': _autoRedispatchOnEnRouteCancel
            ? _tr(
                context,
                'delivery_rules_rule5_badge_auto',
                '฿0 Fine • Auto',
              )
            : _tr(
                context,
                'delivery_rules_rule5_badge_std',
                'Standard',
              ),
        'title': _tr(
          context,
          'delivery_rules_rule5_title',
          '5. En-Route Rider Cancel Protection',
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule5_desc',
          'If a rider cancels on the way to your store (or before {fineMins} minutes of waiting), your store will NOT be fined and the system will automatically find a new rider.',
          {'fineMins': '$_riderWaitFineMinutes'},
        ),
      },
      {
        'icon': PhosphorIconsFill.package,
        'badge': _tr(
          context,
          'delivery_rules_rule6_badge',
          'Max 40 Items / 20 kg',
        ),
        'title': _tr(
          context,
          'delivery_rules_rule6_title',
          '6. Handover Check & Motorcycle Box Limit',
        ),
        'desc': _tr(
          context,
          'delivery_rules_rule6_desc',
          'Orders must fit within Lalamove motorcycle box limits (20 kg / 40×40×40 cm / max 40 items). Always verify the order number and seal lids tightly before handing over to the rider.',
        ),
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _tr(
            context,
            'delivery_rules_section_title',
            'Live Platform Delivery Rules',
          ),
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        const SizedBox(height: 12),
        ...rules.map((r) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Icon(
                      r['icon'] as IconData,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          r['badge'] as String,
                          style: GoogleFonts.poppins(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        r['title'] as String,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).textTheme.bodyLarge?.color,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        r['desc'] as String,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPenaltyHistorySection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _tr(
            context,
            'delivery_rules_history_title',
            'Penalty History ({count})',
            {'count': '${_penalties.length}'},
          ),
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        const SizedBox(height: 10),
        if (_penalties.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              children: [
                const Icon(
                  PhosphorIconsFill.checkCircle,
                  size: 36,
                  color: Color(0xFF10B981),
                ),
                const SizedBox(height: 8),
                Text(
                  _tr(
                    context,
                    'delivery_rules_history_empty_title',
                    'No Penalty Records (Excellent!)',
                  ),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).textTheme.bodyLarge?.color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _tr(
                    context,
                    'delivery_rules_history_empty_desc',
                    'Your store has maintained an excellent record following Lalamove rider waiting guidelines.',
                  ),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
                ),
              ],
            ),
          )
        else
          ..._penalties.map((p) {
            final status = (p['status'] ?? 'UNPAID').toString().toUpperCase();
            final isUnpaid = status == 'UNPAID';
            final isPaid = status == 'PAID';
            final statusLabel = isUnpaid
                ? _tr(context, 'delivery_rules_status_unpaid', 'UNPAID')
                : isPaid
                    ? _tr(context, 'delivery_rules_status_paid', 'PAID')
                    : _tr(context, 'delivery_rules_status_waived', status);
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isUnpaid
                      ? const Color(0xFFFCA5A5)
                      : (isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isUnpaid
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Icon(
                        isUnpaid
                            ? PhosphorIconsFill.warningCircle
                            : PhosphorIconsFill.checkCircle,
                        color: isUnpaid
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF059669),
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _tr(
                            context,
                            'delivery_rules_penalty_item_title',
                            'Order #{orderRef} • Rider waited {mins} mins',
                            {
                              'orderRef': '${p['orderRef'] ?? p['orderId']}',
                              'mins': '${p['waitingMinutes'] ?? 0}',
                            },
                          ),
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).textTheme.bodyLarge?.color,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p['reason']?.toString() ?? '',
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: Theme.of(context).textTheme.bodySmall?.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '฿${p['fineAmountThb'] ?? _riderWaitFineThb}',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: isUnpaid
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF059669),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isUnpaid
                              ? const Color(0xFFFEE2E2)
                              : isPaid
                                  ? const Color(0xFFD1FAE5)
                                  : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusLabel,
                          style: GoogleFonts.poppins(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: isUnpaid
                                ? const Color(0xFFB91C1C)
                                : isPaid
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
