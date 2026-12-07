import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:my_shop/core/network/api_helper.dart';
import 'package:my_shop/core/presentation/widgets/app_dialog.dart';
import 'package:my_shop/core/presentation/widgets/back_title_app_bar.dart';
import 'package:my_shop/core/presentation/widgets/primary_gradient_button.dart';
import 'package:my_shop/core/presentation/widgets/primary_gradient_switch.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/features/menu/data/models/menu_item_model.dart';
import 'package:my_shop/features/menu/data/services/menu_service.dart';
import 'package:my_shop/features/menu/presentation/visibility_boost_flow.dart';

import '../../data/models/flash_event_model.dart';
import '../../data/services/flash_event_service.dart';

enum _DiscountKind { amount, percent }

class _DishDraft {
  final int menuItemId;
  final String name;
  final String? imageUrl;
  final double originalPrice;
  final String currency;
  _DiscountKind kind;
  final TextEditingController discount;

  _DishDraft({
    required this.menuItemId,
    required this.name,
    required this.imageUrl,
    required this.originalPrice,
    required this.currency,
    required this.kind,
    required this.discount,
  });

  void dispose() => discount.dispose();
}

class FlashEventEditorPage extends StatefulWidget {
  final ShopFlashKind kind;
  final int? eventId;

  const FlashEventEditorPage({
    super.key,
    required this.kind,
    this.eventId,
  });

  @override
  State<FlashEventEditorPage> createState() => _FlashEventEditorPageState();
}

class _FlashEventEditorPageState extends State<FlashEventEditorPage> {
  final FlashEventService _service = FlashEventService();
  final MenuService _menuService = MenuService();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final List<_DishDraft> _dishes = [];

  late DateTime _start;
  late DateTime _end;
  bool _active = true;
  bool _loading = false;
  bool _saving = false;
  String? _loadError;
  String? _formError;

  bool get _isDrop => widget.kind == ShopFlashKind.drop;
  bool get _isEditing => widget.eventId != null;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start = DateTime(now.year, now.month, now.day, now.hour + 1);
    _end = _start.add(const Duration(hours: 2));
    if (_isEditing) {
      _loading = true;
      _load();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    for (final dish in _dishes) {
      dish.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final event = await _service.getOne(widget.eventId!);
      if (!mounted) return;
      setState(() {
        _nameController.text = event.name;
        _descriptionController.text = event.description ?? '';
        _start = event.startTime;
        _end = event.endTime;
        _active = event.isActive;
        for (final dish in _dishes) {
          dish.dispose();
        }
        _dishes
          ..clear()
          ..addAll(event.items.map(_draftFromDish));
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = apiErrorText(error);
      });
    }
  }

  _DishDraft _draftFromDish(FlashDish dish) {
    final hasPercent = (dish.discountPercentage ?? 0) > 0;
    final value = hasPercent
        ? _trimNumber(dish.discountPercentage!)
        : (dish.discountAmount ?? 0) > 0
            ? _trimNumber(dish.discountAmount!)
            : '';
    return _DishDraft(
      menuItemId: dish.menuItemId,
      name: dish.displayName,
      imageUrl: dish.imageUrl,
      originalPrice: dish.originalPrice,
      currency: dish.currency,
      kind: hasPercent ? _DiscountKind.percent : _DiscountKind.amount,
      discount: TextEditingController(text: value),
    );
  }

  Future<void> _pickWhen({required bool start}) async {
    final current = start ? _start : _end;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    setState(() {
      final next = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      if (start) {
        _start = next;
        if (!_end.isAfter(_start)) {
          _end = _start.add(const Duration(hours: 2));
        }
      } else {
        _end = next;
      }
      _formError = null;
    });
  }

  Future<void> _addDishes() async {
    final picked = await showModalBottomSheet<List<MenuItemModel>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _DishPickerSheet(
        menuService: _menuService,
        alreadySelected: _dishes.map((dish) => dish.menuItemId).toSet(),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      for (final item in picked) {
        if (_dishes.any((dish) => dish.menuItemId == item.id)) continue;
        _dishes.add(
          _DishDraft(
            menuItemId: item.id,
            name: item.displayName,
            imageUrl: item.imageUrl,
            originalPrice: item.originalPrice ?? item.price,
            currency: item.currency ?? '฿',
            kind: _DiscountKind.amount,
            discount: TextEditingController(),
          ),
        );
      }
      _formError = null;
    });
  }

  String? _validate() {
    if (_nameController.text.trim().isEmpty) return 'Give this event a name.';
    if (!_end.isAfter(_start)) return 'The end time has to be after the start time.';
    if (!_isEditing && !_end.isAfter(DateTime.now())) {
      return 'The end time has to be in the future.';
    }
    if (_dishes.isEmpty) return 'Add at least one published dish.';
    for (final dish in _dishes) {
      final raw = dish.discount.text.trim();
      if (raw.isEmpty) continue;
      final value = double.tryParse(raw);
      if (value == null || value <= 0) {
        return 'Enter a discount greater than 0 for ${dish.name}, or leave it empty.';
      }
      if (dish.kind == _DiscountKind.percent && value > 100) {
        return 'The percent for ${dish.name} cannot be more than 100.';
      }
      if (dish.kind == _DiscountKind.amount && value > dish.originalPrice) {
        return 'The discount for ${dish.name} is higher than its price.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final problem = _validate();
    if (problem != null) {
      setState(() => _formError = problem);
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await _service.save(
        id: widget.eventId,
        kind: widget.kind,
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        startTime: _start,
        endTime: _end,
        active: _active,
        items: _dishes.map((dish) {
          final raw = dish.discount.text.trim();
          final value = raw.isEmpty ? null : double.tryParse(raw);
          final hasDiscount = value != null && value > 0;
          return {
            'menuItemId': dish.menuItemId,
            if (hasDiscount && dish.kind == _DiscountKind.amount) 'discountAmount': value,
            if (hasDiscount && dish.kind == _DiscountKind.percent)
              'discountPercentage': value,
          };
        }).toList(),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = apiErrorText(error);
      });
    }
  }

  Future<void> _delete() async {
    final confirmed = await AppDialog.showConfirm(
      context,
      title: 'Delete this event?',
      message: 'Customers will stop seeing it, and the credit comes back to your plan.',
      confirmLabel: 'Delete',
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.delete(widget.eventId!);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = apiErrorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: BackTitleAppBar(
        title: _isEditing
            ? (_isDrop ? 'Edit flash drop' : 'Edit flash sale')
            : (_isDrop ? 'New flash drop' : 'New flash sale'),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _loadError!,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(fontSize: 14),
                        ),
                        const SizedBox(height: 16),
                        TextButton(onPressed: () {
                          setState(() {
                            _loading = true;
                            _loadError = null;
                          });
                          _load();
                        }, child: const Text('Try again')),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: [
                          Text(
                            _isDrop
                                ? 'Hidden until the start time, then customers can order these dishes.'
                                : 'Shown before it starts. Customers can order once it is live.',
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              height: 1.45,
                              color: Theme.of(context).textTheme.bodySmall?.color,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _label('Name'),
                          TextField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.sentences,
                            style: GoogleFonts.poppins(fontSize: 15),
                            decoration: _fieldDecoration(isDark, 'Midnight ramen drop'),
                          ),
                          const SizedBox(height: 14),
                          _label('Description'),
                          TextField(
                            controller: _descriptionController,
                            minLines: 2,
                            maxLines: 4,
                            style: GoogleFonts.poppins(fontSize: 14),
                            decoration: _fieldDecoration(isDark, 'Optional note for your team'),
                          ),
                          const SizedBox(height: 14),
                          _TimeRow(
                            label: 'Starts',
                            value: _start,
                            onTap: () => _pickWhen(start: true),
                          ),
                          const SizedBox(height: 8),
                          _TimeRow(
                            label: 'Ends',
                            value: _end,
                            onTap: () => _pickWhen(start: false),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Theme.of(context).cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Active',
                                        style: GoogleFonts.poppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Paused events stay hidden from customers.',
                                        style: GoogleFonts.poppins(
                                          fontSize: 12,
                                          color: Theme.of(context).textTheme.bodySmall?.color,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                PrimaryGradientSwitch(
                                  value: _active,
                                  onChanged: (value) => setState(() => _active = value),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(child: _label('Dishes')),
                              TextButton.icon(
                                onPressed: _addDishes,
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(
                                  'Add',
                                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                          if (_dishes.isEmpty)
                            Text(
                              'Only published, available dishes from this shop can be added.',
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                color: Theme.of(context).textTheme.bodySmall?.color,
                              ),
                            ),
                          for (var i = 0; i < _dishes.length; i++)
                            _DishCard(
                              dish: _dishes[i],
                              isDark: isDark,
                              canMoveUp: i > 0,
                              canMoveDown: i < _dishes.length - 1,
                              onChanged: () => setState(() {}),
                              onMoveUp: () => _move(i, -1),
                              onMoveDown: () => _move(i, 1),
                              onRemove: () {
                                final removed = _dishes.removeAt(i);
                                removed.dispose();
                                setState(() {});
                              },
                            ),
                          if (_formError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _formError!,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                color: AppColors.error,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: PrimaryGradientButton(
                          text: _isEditing ? 'Save changes' : 'Create',
                          isLoading: _saving,
                          onPressed: _saving ? null : _save,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  void _move(int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= _dishes.length) return;
    setState(() {
      final dish = _dishes.removeAt(index);
      _dishes.insert(next, dish);
    });
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  InputDecoration _fieldDecoration(bool isDark, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.poppins(fontSize: 14, color: const Color(0xFF94A3B8)),
      filled: true,
      fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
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
    );
  }
}

class _TimeRow extends StatelessWidget {
  final String label;
  final DateTime value;
  final VoidCallback onTap;

  const _TimeRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                DateFormat('d MMM yyyy, HH:mm').format(value),
                style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, size: 18, color: Color(0xFF94A3B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DishCard extends StatelessWidget {
  final _DishDraft dish;
  final bool isDark;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onChanged;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;

  const _DishCard({
    required this.dish,
    required this.isDark,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onChanged,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final preview = _preview(dish);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _thumb(dish.imageUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dish.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      preview,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Theme.of(context).textTheme.bodySmall?.color,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Move up',
                onPressed: canMoveUp ? onMoveUp : null,
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              IconButton(
                tooltip: 'Move down',
                onPressed: canMoveDown ? onMoveDown : null,
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _kindChip(context, 'Amount', _DiscountKind.amount),
              const SizedBox(width: 8),
              _kindChip(context, 'Percent', _DiscountKind.percent),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: dish.discount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  onChanged: (_) => onChanged(),
                  style: GoogleFonts.poppins(fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: dish.kind == _DiscountKind.amount ? 'Off ${dish.currency}' : 'Off %',
                    hintStyle: GoogleFonts.poppins(fontSize: 13),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kindChip(BuildContext context, String label, _DiscountKind kind) {
    final selected = dish.kind == kind;
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : null,
        ),
      ),
      selected: selected,
      selectedColor: AppColors.primary,
      onSelected: (_) {
        dish.kind = kind;
        onChanged();
      },
    );
  }

  Widget _thumb(String? url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 44,
        height: 44,
        child: url == null || url.isEmpty
            ? const ColoredBox(
                color: Color(0xFFF1F5F9),
                child: Icon(Icons.restaurant, size: 18, color: Color(0xFF94A3B8)),
              )
            : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
      ),
    );
  }
}

String _preview(_DishDraft dish) {
  final raw = dish.discount.text.trim();
  final usual = _money(dish.originalPrice, dish.currency);
  if (raw.isEmpty) return 'Everyday price $usual';
  final value = double.tryParse(raw);
  if (value == null || value <= 0) return 'Enter a discount, or leave it empty';
  if (dish.kind == _DiscountKind.percent) {
    if (value > 100) return 'Percent cannot be more than 100';
    return 'Flash price ${_money(dish.originalPrice * (1 - value / 100), dish.currency)}';
  }
  if (value > dish.originalPrice) return 'Higher than the dish price $usual';
  return 'Flash price ${_money(dish.originalPrice - value, dish.currency)}';
}

String _money(double value, String currency) {
  final text = value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
  return '$currency$text';
}

String _trimNumber(double value) {
  return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

class _DishPickerSheet extends StatefulWidget {
  final MenuService menuService;
  final Set<int> alreadySelected;

  const _DishPickerSheet({
    required this.menuService,
    required this.alreadySelected,
  });

  @override
  State<_DishPickerSheet> createState() => _DishPickerSheetState();
}

class _DishPickerSheetState extends State<_DishPickerSheet> {
  final TextEditingController _search = TextEditingController();
  List<MenuItemModel> _items = [];
  final Set<int> _picked = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final collected = <MenuItemModel>[];
    try {
      for (var page = 1; page <= 5; page++) {
        final batch = await widget.menuService.getMenuItems(page: page, limit: 100);
        if (batch == null) {
          throw ApiException(message: 'Could not load the menu.');
        }
        collected.addAll(batch.where(_canAdd));
        if (batch.length < 100) break;
      }
      if (!mounted) return;
      setState(() {
        _items = collected;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = apiErrorText(error);
      });
    }
  }

  bool _canAdd(MenuItemModel item) {
    if (!item.isAvailable) return false;
    if (item.publishStatus != null && item.publishStatus != 'PUBLISHED') return false;
    if (item.pendingStatus != null && item.pendingStatus != 'APPROVED') return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _items.where((item) {
      if (query.isEmpty) return true;
      return item.displayName.toLowerCase().contains(query);
    }).toList();
    final height = MediaQuery.sizeOf(context).height * 0.82;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Add dishes',
                    style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: _picked.isEmpty
                      ? null
                      : () {
                          final chosen = _items.where((item) => _picked.contains(item.id)).toList();
                          Navigator.pop(context, chosen);
                        },
                  child: Text(
                    _picked.isEmpty ? 'Done' : 'Add ${_picked.length}',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search dishes',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _pickerBody(visible)),
        ],
      ),
    );
  }

  Widget _pickerBody(List<MenuItemModel> visible) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (visible.isEmpty) {
      return Center(
        child: Text(
          'No published dishes match.',
          style: GoogleFonts.poppins(fontSize: 14),
        ),
      );
    }
    return ListView.builder(
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final item = visible[index];
        final selected = _picked.contains(item.id) || widget.alreadySelected.contains(item.id);
        final locked = widget.alreadySelected.contains(item.id);
        return ListTile(
          enabled: !locked,
          title: Text(item.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(_money(item.originalPrice ?? item.price, item.currency ?? '฿')),
          trailing: Icon(
            selected ? Icons.check_circle : Icons.circle_outlined,
            color: selected ? AppColors.primary : const Color(0xFFCBD5E1),
          ),
          onTap: locked
              ? null
              : () {
                  setState(() {
                    if (_picked.contains(item.id)) {
                      _picked.remove(item.id);
                    } else {
                      _picked.add(item.id);
                    }
                  });
                },
        );
      },
    );
  }
}
