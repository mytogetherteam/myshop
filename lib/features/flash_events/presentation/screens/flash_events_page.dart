import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:my_shop/core/network/api_helper.dart';
import 'package:my_shop/core/presentation/widgets/back_title_app_bar.dart';
import 'package:my_shop/core/presentation/widgets/empty_state.dart';
import 'package:my_shop/core/presentation/widgets/skeleton.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/features/menu/presentation/visibility_boost_flow.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../data/models/flash_event_model.dart';
import '../../data/services/flash_event_service.dart';
import 'flash_event_editor_page.dart';

class FlashEventsPage extends StatefulWidget {
  final ShopFlashKind kind;

  const FlashEventsPage({super.key, required this.kind});

  @override
  State<FlashEventsPage> createState() => _FlashEventsPageState();
}

class _FlashEventsPageState extends State<FlashEventsPage> {
  final FlashEventService _service = FlashEventService();
  final TextEditingController _searchController = TextEditingController();
  final List<FlashEventSummary> _items = [];
  Timer? _searchDebounce;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  int _page = 1;
  bool _hasMore = true;
  String _search = '';
  String? _status;
  String? _error;
  int _loadGeneration = 0;

  bool get _isDrop => widget.kind == ShopFlashKind.drop;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    final generation = ++_loadGeneration;
    if (refresh) {
      setState(() {
        _page = 1;
        _hasMore = true;
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final result = await _service.list(
        kind: widget.kind,
        page: refresh ? 1 : _page,
        search: _search,
        status: _status,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (refresh) {
          _items
            ..clear()
            ..addAll(result.items);
        } else {
          _items.addAll(result.items);
        }
        _hasMore = result.hasMore;
        _isLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _error = apiErrorText(error);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore || _isLoading) return;
    final generation = _loadGeneration;
    final nextPage = _page + 1;
    setState(() => _isLoadingMore = true);
    try {
      final result = await _service.list(
        kind: widget.kind,
        page: nextPage,
        search: _search,
        status: _status,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _page = nextPage;
        _items.addAll(result.items);
        _hasMore = result.hasMore;
        _isLoadingMore = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoadingMore = false;
        _error = apiErrorText(error);
      });
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      final next = value.trim();
      if (next == _search) return;
      setState(() => _search = next);
      _load(refresh: true);
    });
  }

  Future<void> _openEditor({int? id}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => FlashEventEditorPage(kind: widget.kind, eventId: id),
      ),
    );
    if (saved == true) _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: BackTitleAppBar(title: _isDrop ? 'Flash Drops' : 'Flash Sales'),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(
          _isDrop ? 'New drop' : 'New sale',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isDrop
                      ? 'A drop stays hidden until it starts. Customers can order the dishes while it is live. Creating one uses a Flash Drop credit.'
                      : 'A sale can be seen before it starts, and ordered while it is live. Nearby customers get one notice in the last hour. Creating one uses a Flash Sale credit.',
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    height: 1.45,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  style: GoogleFonts.poppins(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search by name',
                    hintStyle: GoogleFonts.poppins(fontSize: 14),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _FilterChip(
                      label: 'All',
                      selected: _status == null,
                      onTap: () => _setStatus(null),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Active',
                      selected: _status == 'ACTIVE',
                      onTap: () => _setStatus('ACTIVE'),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Paused',
                      selected: _status == 'INACTIVE',
                      onTap: () => _setStatus('INACTIVE'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildBody(isDark)),
        ],
      ),
    );
  }

  void _setStatus(String? status) {
    if (_status == status) return;
    setState(() => _status = status);
    _load(refresh: true);
  }

  Widget _buildBody(bool isDark) {
    if (_isLoading) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: const [
          _SkeletonCard(),
          _SkeletonCard(),
          _SkeletonCard(),
        ],
      );
    }
    if (_error != null && _items.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _load(refresh: true),
        child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 48),
          EmptyState(
            scrollable: false,
            icon: Icon(PhosphorIconsFill.warningCircle, size: 42, color: AppColors.error),
            title: 'Could not load these events',
            subtitle: _error,
          ),
          Center(
            child: TextButton(
              onPressed: () => _load(refresh: true),
              child: Text(
                'Try again',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
            ),
          ),
        ],
        ),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _load(refresh: true),
        child: EmptyState(
          icon: Icon(
            _isDrop ? PhosphorIconsFill.lightning : PhosphorIconsFill.tag,
            size: 42,
            color: AppColors.primary,
          ),
          title: _isDrop ? 'No flash drops yet' : 'No flash sales yet',
          subtitle: _isDrop
              ? 'Create a drop, pick the dishes, and choose when it goes live.'
              : 'Create a sale, pick the dishes, and choose when customers can order them.',
        ),
      );
    }
    return Column(
      children: [
        if (_error != null)
          Material(
            color: AppColors.error.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: GoogleFonts.poppins(fontSize: 12.5, color: AppColors.error),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _load(refresh: true),
                    child: Text(
                      'Retry',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: _items.length + (_isLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _items.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (index == _items.length - 1 && _hasMore && !_isLoadingMore) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
          }
          return _EventCard(
            event: _items[index],
            isDark: isDark,
            onTap: () => _openEditor(id: _items[index].id),
          );
        },
      ),
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppColors.primary : const Color(0xFFE2E8F0),
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : Theme.of(context).textTheme.bodyMedium?.color,
            ),
          ),
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Skeleton(height: 16, width: 180),
          SizedBox(height: 10),
          Skeleton(height: 12, width: 220),
          SizedBox(height: 12),
          Skeleton(height: 22, width: 72),
        ],
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  final FlashEventSummary event;
  final bool isDark;
  final VoidCallback onTap;

  const _EventCard({
    required this.event,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final when = DateFormat('d MMM, HH:mm');
    final phase = _phaseStyle(event.phase);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        event.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: phase.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        phase.label,
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: phase.color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${when.format(event.startTime)}  –  ${when.format(event.endTime)}',
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  event.itemCount == 1 ? '1 dish' : '${event.itemCount} dishes',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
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

({String label, Color color}) _phaseStyle(String phase) {
  switch (phase) {
    case 'LIVE':
      return (label: 'Live', color: const Color(0xFF059669));
    case 'UPCOMING':
      return (label: 'Upcoming', color: const Color(0xFFD97706));
    case 'ENDED':
      return (label: 'Ended', color: const Color(0xFF64748B));
    case 'PAUSED':
      return (label: 'Paused', color: const Color(0xFF7C3AED));
    default:
      return (label: phase, color: const Color(0xFF64748B));
  }
}
