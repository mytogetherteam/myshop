import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:intl/intl.dart';
import 'package:calendar_date_picker2/calendar_date_picker2.dart';
import 'package:my_shop/core/presentation/widgets/skeleton.dart';
import 'package:my_shop/features/reports/presentation/widgets/best_seller_tile.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/core/presentation/widgets/gradient_widgets.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import '../../data/models/report_model.dart';
import '../../data/services/report_service.dart';

class TopSellingItemsScreen extends StatefulWidget {
  final int initialFilterIndex;
  final DateTimeRange? initialDateRange;

  const TopSellingItemsScreen({
    super.key,
    this.initialFilterIndex = 0,
    this.initialDateRange,
  });

  @override
  State<TopSellingItemsScreen> createState() => _TopSellingItemsScreenState();
}

class _TopSellingItemsScreenState extends State<TopSellingItemsScreen> {
  final ScrollController _scrollController = ScrollController();
  final ReportService _reportService = ReportService();
  List<BestSellerModel> _items = [];
  bool _isLoading = true;
  late int _selectedFilterIndex;
  final List<String> _filters = [
    "Today",
    "Yesterday",
    "This Week",
    "This Month",
    "Custom",
  ];
  final List<String> _filterKeys = [
    "today",
    "yesterday",
    "this_week",
    "this_month",
    "custom",
  ];
  DateTimeRange? _selectedDateRange;

  @override
  void initState() {
    super.initState();
    _selectedFilterIndex = widget.initialFilterIndex.clamp(0, _filters.length - 1);
    _selectedDateRange = widget.initialDateRange;
    _loadInitialData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  ({DateTime start, DateTime end}) _computeRange() {
    DateTime end = DateTime.now();
    DateTime start;
    switch (_selectedFilterIndex) {
      case 0: // Today
        start = DateTime(end.year, end.month, end.day);
        break;
      case 1: // Yesterday
        start = DateTime(end.year, end.month, end.day)
            .subtract(const Duration(days: 1));
        end = DateTime(end.year, end.month, end.day)
            .subtract(const Duration(seconds: 1));
        break;
      case 2: // This Week (rolling 7 days including today)
        start = DateTime(end.year, end.month, end.day)
            .subtract(const Duration(days: 6));
        break;
      case 3: // This Month
        start = DateTime(end.year, end.month, 1);
        break;
      case 4: // Custom
        if (_selectedDateRange != null) {
          start = _selectedDateRange!.start;
          end = _selectedDateRange!.end;
        } else {
          start = DateTime(end.year, end.month, end.day);
        }
        break;
      default:
        start = DateTime(end.year, end.month, end.day);
    }
    return (start: start, end: end);
  }

  Future<void> _loadInitialData() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _items = [];
      });
    }

    final range = _computeRange();
    final items = await _reportService.getBestSellers(
      start: range.start,
      end: range.end,
      limit: 50,
    );

    if (mounted) {
      setState(() {
        _items = items;
        _isLoading = false;
      });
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
            String rangeText = t?.translate('custom') ?? "Select Dates";
            if (tempValues.length == 2 &&
                tempValues[0] != null &&
                tempValues[1] != null) {
              final start = tempValues[0]!;
              final end = tempValues[1]!;
              if (start.month == end.month) {
                rangeText =
                    "${DateFormat('dd').format(start)} - ${DateFormat('dd MMM').format(end)}";
              } else {
                rangeText =
                    "${DateFormat('dd MMM').format(start)} - ${DateFormat('dd MMM').format(end)}";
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
                            t?.translate('custom') ?? "Choose Revenue Period",
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).textTheme.bodyLarge?.color,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        SizedBox(width: 48),
                      ],
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    rangeText,
                    style: GoogleFonts.poppins(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                    ),
                  ),
                  SizedBox(height: 16),
                  CalendarDatePicker2(
                    config: CalendarDatePicker2Config(
                      calendarType: CalendarDatePicker2Type.range,
                      selectedDayHighlightColor: AppColors.primary,
                      selectedRangeHighlightColor: AppColors.primary.withValues(alpha: 0.25),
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
                        color: Theme.of(context).cardColor,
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
                  SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            t?.translate('cancel').toUpperCase() ?? "CANCEL",
                            style: GoogleFonts.poppins(
                              color: Theme.of(context).textTheme.bodySmall?.color,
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
                            "OK",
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
      });
      _loadInitialData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).cardColor : Colors.white,
      appBar: AppBar(
        backgroundColor: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).cardColor : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          t?.translate('best_sellers') ?? 'Top Selling items',
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        centerTitle: false,
        actions: const [SizedBox(width: 8)],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: List.generate(_filters.length, (index) {
                final isSelected = _selectedFilterIndex == index;
                return Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkWell(
                    onTap: () {
                      setState(() => _selectedFilterIndex = index);
                      if (index == 4) {
                        _showCustomDatePicker();
                      } else {
                        _loadInitialData();
                      }
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFED3973)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFFED3973)
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Text(
                        (t?.translate(_filterKeys[index]) == _filterKeys[index]
                            ? _filters[index]
                            : (t?.translate(_filterKeys[index]) ?? _filters[index])),
                        style: GoogleFonts.poppins(
                          color: isSelected
                              ? Colors.white
                              : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFCBD5E1) : const Color(0xFF64748B)),
                          fontSize: 14,
                          fontWeight: isSelected
                              ? FontWeight.w500
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          Divider(color: Theme.of(context).dividerColor.withValues(alpha: 0.3), height: 32, thickness: 1),
          if (_selectedFilterIndex == 4 && _selectedDateRange != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16, left: 20, right: 20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Theme.of(context).dividerColor),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const GradientWidget(
                          child: PhosphorIcon(
                            PhosphorIconsRegular.calendar,
                            size: 18,
                          ),
                        ),
                        SizedBox(width: 8),
                        GestureDetector(
                          onTap: _showCustomDatePicker,
                          child: GradientText(
                            "${DateFormat('MMM dd, yyyy').format(_selectedDateRange!.start)} - ${DateFormat('MMM dd, yyyy').format(_selectedDateRange!.end)}",
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedDateRange = null;
                              _selectedFilterIndex = 0;
                            });
                            _loadInitialData();
                          },
                          child: Icon(
                            Icons.close,
                            size: 16,
                            color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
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
              onRefresh: _loadInitialData,
              color: const Color(0xFFED3973),
              child: _isLoading
                  ? _buildSkeletons()
                  : _items.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 80),
                              child: Center(
                                child: Text(
                                  t?.translate('no_top_selling_items_yet') ??
                                      "No sales data for this period",
                                  style: GoogleFonts.poppins(
                                    color: Theme.of(context).textTheme.bodySmall?.color,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          itemCount: _items.length,
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            final maxSold = _items.first.soldCount;
                            return BestSellerTile(
                              rank: index + 1,
                              name: item.name,
                              soldCount: item.soldCount,
                              revenue: item.revenue,
                              progress:
                                  maxSold > 0 ? item.soldCount / maxSold : 0,
                              // Make progress top three looking if rank is 1-3
                              isTopThree: index < 3,
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletons() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: 8,
      itemBuilder: (context, index) {
        return Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              Skeleton(width: 28, height: 28, borderRadius: 14),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(height: 16, width: double.infinity),
                    SizedBox(height: 12),
                    Skeleton(height: 6, width: double.infinity),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
