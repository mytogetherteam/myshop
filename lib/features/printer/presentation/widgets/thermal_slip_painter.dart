import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../data/models/printer_config_model.dart';
import '../../../orders/data/models/order_model.dart';

class ThermalSlipRasterizer {
  /// Converts an OrderModel into ESC/POS monochrome raster bitmap bytes
  /// according to the specified PrinterConfigModel.
  static Future<Uint8List> generateEscPosBytes({
    required OrderModel order,
    required PrinterConfigModel config,
    bool isTestPrint = false,
  }) async {
    final int width = config.paperWidthDots;
    final List<OrderItemModel> routedItems = _filterItemsForTarget(order.items, config.routingTarget);

    // 1. First pass: Measure total canvas height
    final double measuredHeight = _measureContentHeight(
      order: order,
      items: routedItems,
      config: config,
      width: width.toDouble(),
      isTestPrint: isTestPrint,
    );

    final int height = measuredHeight.ceil();

    // 2. Second pass: Paint onto off-screen PictureRecorder
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));

    // Draw white background
    final Paint whitePaint = Paint()..color = const Color(0xFFFFFFFF);
    canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), whitePaint);

    // Paint content
    _paintSlipContent(
      canvas: canvas,
      order: order,
      items: routedItems,
      config: config,
      width: width.toDouble(),
      isTestPrint: isTestPrint,
    );

    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(width, height);
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);

    if (byteData == null) {
      throw Exception('Failed to rasterize thermal slip into bitmap byte data.');
    }

    final Uint8List rgbaBytes = byteData.buffer.asUint8List();
    return _convertRgbaToEscPosRaster(rgbaBytes, width, height);
  }

  /// Filters items based on kitchen vs bar station routing
  static List<OrderItemModel> _filterItemsForTarget(
    List<OrderItemModel> items,
    PrinterRoutingTarget target,
  ) {
    if (target == PrinterRoutingTarget.all) return items;

    return items.where((item) {
      final isBar = _isBarOrBeverage(item);
      if (target == PrinterRoutingTarget.barDrinksOnly) {
        return isBar;
      } else {
        // kitchenFoodOnly
        return !isBar;
      }
    }).toList();
  }

  static bool _isBarOrBeverage(OrderItemModel item) {
    final cat = (item.categoryName ?? '').toLowerCase();
    final text = '${item.menuItemName} ${item.menuItemNameMm ?? ''} ${item.menuItemNameTh ?? ''}'.toLowerCase();
    const keywords = [
      'drink', 'beverage', 'bar', 'coffee', 'tea', 'juice', 'smoothie', 'soda', 'beer', 'dessert', 'ice cream', 'water',
      'အအေး', 'ဖျော်ရည်', 'လက်ဖက်ရည်', 'ကော်ဖီ', 'အချိုပွဲ', 'ရေခဲမုန့်',
      'เครื่องดื่ม', 'ชา', 'กาแฟ', 'น้ำ', 'ของหวาน', 'เบียร์'
    ];
    return keywords.any((kw) => cat.contains(kw) || text.contains(kw));
  }

  /// Estimates the vertical height in pixels
  static double _measureContentHeight({
    required OrderModel order,
    required List<OrderItemModel> items,
    required PrinterConfigModel config,
    required double width,
    required bool isTestPrint,
  }) {
    // Header + Meta + Payment + Footer base estimate + variable item rows
    double h = 260.0;
    if (config.printLogo) {
      h += 48.0;
    }
    if (order.isCodPayment) {
      h += 60.0;
    } else {
      h += 50.0;
    }

    if (items.isEmpty) {
      h += 60.0;
    } else {
      for (final item in items) {
        h += 65.0; // Item primary name + qty
        if (_hasSecondary(item, config.languageMode)) h += 24.0;
        if (item.options.isNotEmpty) h += (item.options.length * 20.0);
        if (item.variant != null) h += 22.0;
        if (item.specialInstructions?.isNotEmpty == true) h += 36.0;
      }
    }

    h += 100.0; // Padding & paper feed margin
    return h;
  }

  static bool _hasSecondary(OrderItemModel item, PrinterLanguageMode mode) {
    return mode == PrinterLanguageMode.dualThaiMyanmar ||
        mode == PrinterLanguageMode.dualEnglishMyanmar ||
        mode == PrinterLanguageMode.dualThaiEnglish;
  }

  /// Paints all elements onto the 1-bit canvas
  static void _paintSlipContent({
    required Canvas canvas,
    required OrderModel order,
    required List<OrderItemModel> items,
    required PrinterConfigModel config,
    required double width,
    required bool isTestPrint,
  }) {
    double y = 16.0;
    final bool is80mm = config.paperSize == PrinterPaperSize.mm80;
    final double padding = is80mm ? 20.0 : 12.0;
    final double contentWidth = width - (padding * 2);

    // 1. MyTogether Logo Banner (Standard: ON for Cashier, OFF for Kitchen)
    if (config.printLogo) {
      final double bannerWidth = contentWidth * 0.78;
      final double bannerX = padding + (contentWidth - bannerWidth) / 2;
      final double bannerHeight = is80mm ? 34.0 : 28.0;
      final RRect bannerRRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(bannerX, y, bannerWidth, bannerHeight),
        const Radius.circular(6.0),
      );
      final Paint blackPaint = Paint()..color = const Color(0xFF000000);
      canvas.drawRRect(bannerRRect, blackPaint);

      final textSpan = TextSpan(
        text: '★ MYTOGETHER ★',
        style: TextStyle(
          color: const Color(0xFFFFFFFF),
          fontSize: is80mm ? 15.0 : 13.0,
          fontWeight: FontWeight.w900,
          letterSpacing: 2.0,
        ),
      );
      final textPainter = TextPainter(
        text: textSpan,
        textAlign: TextAlign.center,
        textDirection: ui.TextDirection.ltr,
      );
      textPainter.layout(maxWidth: bannerWidth);
      textPainter.paint(
        canvas,
        Offset(bannerX + (bannerWidth - textPainter.width) / 2, y + (bannerHeight - textPainter.height) / 2),
      );

      y += bannerHeight + 6.0;
    }

    // 2. Header Title
    y = _drawText(
      canvas: canvas,
      text: isTestPrint ? '*** PRINTER TEST SLIP ***' : '[ MYTOGETHER KITCHEN SLIP ]',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 20.0 : 16.0,
      fontWeight: FontWeight.bold,
      align: TextAlign.center,
    );

    y += 4.0;
    y = _drawText(
      canvas: canvas,
      text: 'Station: ${config.name}',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: 12.0,
      align: TextAlign.center,
    );

    y += 6.0;
    _drawDivider(canvas, padding, y, width - padding, isDouble: true);
    y += 8.0;

    // 2. Order Number & PIN
    final orderNo = '#${order.id}';
    y = _drawText(
      canvas: canvas,
      text: 'ORDER NO: $orderNo',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 26.0 : 22.0,
      fontWeight: FontWeight.w900,
      align: TextAlign.left,
    );

    // Date & Time
    final dateStr = DateFormat('dd/MM/yyyy').format(order.createdAt.toLocal());
    final timeStr = DateFormat('HH:mm:ss (hh:mm a)').format(order.createdAt.toLocal());

    y = _drawText(
      canvas: canvas,
      text: 'DATE: $dateStr    TIME: $timeStr',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 13.0 : 11.0,
      fontWeight: FontWeight.w600,
    );

    // Pickup PIN & Type
    final pin = order.effectiveHandoverPin.isNotEmpty ? order.effectiveHandoverPin : '----';
    final typeText = order.isPickupFulfillment
        ? '🥡 TAKEAWAY (ဆိုင်လာယူ / รับที่ร้าน)'
        : '🛵 DELIVERY (အိမ်အရောက်ပို့ / จัดส่ง)';

    y += 4.0;
    y = _drawText(
      canvas: canvas,
      text: 'PICKUP PIN: $pin',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 20.0 : 17.0,
      fontWeight: FontWeight.w900,
    );

    y = _drawText(
      canvas: canvas,
      text: 'TYPE: $typeText',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 14.0 : 12.0,
      fontWeight: FontWeight.bold,
    );

    y += 6.0;
    _drawDivider(canvas, padding, y, width - padding);
    y += 8.0;

    // 3. Payment Block
    final totalStr = '฿${order.totalAmount.toStringAsFixed(0)}';
    if (order.isCodPayment) {
      // Draw COD Alert Box
      final boxTop = y;
      final boxHeight = 52.0;
      final Paint borderPaint = Paint()
        ..color = const Color(0xFF000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawRect(Rect.fromLTWH(padding, boxTop, contentWidth, boxHeight), borderPaint);

      _drawText(
        canvas: canvas,
        text: '⚠️ PAYMENT: 💵 COD (အိမ်ရောက်ငွေချေ / เก็บเงินปลายทาง)',
        x: padding + 8.0,
        y: boxTop + 6.0,
        width: contentWidth - 16.0,
        fontSize: is80mm ? 13.0 : 11.0,
        fontWeight: FontWeight.bold,
      );

      _drawText(
        canvas: canvas,
        text: '💵 COLLECT CASH: $totalStr (ငွေကောက်ရန်)',
        x: padding + 8.0,
        y: boxTop + 28.0,
        width: contentWidth - 16.0,
        fontSize: is80mm ? 16.0 : 14.0,
        fontWeight: FontWeight.w900,
      );
      y += boxHeight + 10.0;
    } else {
      final method = order.paymentMethodName ?? 'PromptPay / Bank QR';
      y = _drawText(
        canvas: canvas,
        text: 'PAYMENT: 📱 BANK QR PAY ($method)',
        x: padding,
        y: y,
        width: contentWidth,
        fontSize: is80mm ? 13.0 : 11.0,
        fontWeight: FontWeight.w600,
      );

      y = _drawText(
        canvas: canvas,
        text: 'STATUS:  ✅ ALREADY PAID (ငွေလွှဲပြီး / ชำระแล้ว) - $totalStr',
        x: padding,
        y: y,
        width: contentWidth,
        fontSize: is80mm ? 14.0 : 12.0,
        fontWeight: FontWeight.bold,
      );
      y += 6.0;
    }

    _drawDivider(canvas, padding, y, width - padding);
    y += 8.0;

    // 4. Items Table Header
    y = _drawText(
      canvas: canvas,
      text: 'ITEM                                        QTY',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: 12.0,
      fontWeight: FontWeight.bold,
    );

    _drawDivider(canvas, padding, y + 2, width - padding);
    y += 8.0;

    // 5. Items List
    if (items.isEmpty) {
      y = _drawText(
        canvas: canvas,
        text: '[ NO ITEMS FOR THIS STATION ]',
        x: padding,
        y: y + 8.0,
        width: contentWidth,
        fontSize: 14.0,
        fontWeight: FontWeight.bold,
        align: TextAlign.center,
      );
      y += 20.0;
    } else {
      for (final item in items) {
        final names = _resolveItemNames(item, config.languageMode);
        final primary = names['primary'] ?? item.displayName;
        final secondary = names['secondary'];

        // Item Quantity & Primary Name
        y = _drawText(
          canvas: canvas,
          text: '[ ${item.quantity}x ] $primary',
          x: padding,
          y: y,
          width: contentWidth,
          fontSize: is80mm ? 16.0 : 14.0,
          fontWeight: FontWeight.bold,
        );

        // Secondary Name (Dual-Language)
        if (secondary != null && secondary.trim().isNotEmpty && secondary != primary) {
          y = _drawText(
            canvas: canvas,
            text: '       $secondary',
            x: padding,
            y: y,
            width: contentWidth,
            fontSize: is80mm ? 13.0 : 11.5,
            fontWeight: FontWeight.w500,
          );
        }

        // Variant if any
        if (item.variant != null) {
          final varNames = _resolveVariantNames(item.variant!, config.languageMode);
          y = _drawText(
            canvas: canvas,
            text: '       • Variant: $varNames',
            x: padding,
            y: y,
            width: contentWidth,
            fontSize: 11.5,
          );
        }

        // Options if any
        for (final opt in item.options) {
          final optName = _resolveOptionName(opt, config.languageMode);
          y = _drawText(
            canvas: canvas,
            text: '       + $optName',
            x: padding,
            y: y,
            width: contentWidth,
            fontSize: 11.0,
          );
        }

        // Special Instructions / Kitchen Note
        final note = item.specialInstructions ?? item.specialInstructionsTranslated;
        if (note != null && note.trim().isNotEmpty) {
          final noteTranslated = item.specialInstructionsTranslated;
          final showBoth = noteTranslated != null &&
              noteTranslated.trim().isNotEmpty &&
              noteTranslated != note;
          final noteText = showBoth ? '$note ($noteTranslated)' : note;

          y = _drawText(
            canvas: canvas,
            text: '       ⚠️ NOTE: $noteText',
            x: padding,
            y: y,
            width: contentWidth,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          );
        }

        y += 6.0;
      }
    }

    _drawDivider(canvas, padding, y, width - padding);
    y += 8.0;

    // 6. Summary Footer
    y = _drawText(
      canvas: canvas,
      text: 'TOTAL ITEMS: ${items.fold<int>(0, (sum, i) => sum + i.quantity)} Items',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: is80mm ? 15.0 : 13.0,
      fontWeight: FontWeight.bold,
      align: TextAlign.right,
    );

    y += 10.0;
    _drawText(
      canvas: canvas,
      text: '*** MYTOGETHER KITCHEN DISPATCH ***',
      x: padding,
      y: y,
      width: contentWidth,
      fontSize: 11.0,
      align: TextAlign.center,
    );
  }

  static double _drawText({
    required Canvas canvas,
    required String text,
    required double x,
    required double y,
    required double width,
    double fontSize = 13.0,
    FontWeight fontWeight = FontWeight.normal,
    TextAlign align = TextAlign.left,
  }) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFF000000),
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontFamilyFallback: const ['Roboto', 'Pyidaungsu', 'NotoSansThai', 'sans-serif'],
        ),
      ),
      textAlign: align,
      textDirection: ui.TextDirection.ltr,
    );
    painter.layout(maxWidth: width);
    painter.paint(canvas, Offset(x, y));
    return y + painter.height + 2.0;
  }

  static void _drawDivider(Canvas canvas, double startX, double y, double endX, {bool isDouble = false}) {
    final Paint paint = Paint()
      ..color = const Color(0xFF000000)
      ..strokeWidth = isDouble ? 2.0 : 1.0;
    canvas.drawLine(Offset(startX, y), Offset(endX, y), paint);
    if (isDouble) {
      canvas.drawLine(Offset(startX, y + 3.0), Offset(endX, y + 3.0), paint);
    }
  }

  static Map<String, String> _resolveItemNames(OrderItemModel item, PrinterLanguageMode mode) {
    final mm = item.menuItemNameMm;
    final th = item.menuItemNameTh;
    final en = item.menuItemName;

    switch (mode) {
      case PrinterLanguageMode.dualThaiMyanmar:
        return {
          'primary': th?.isNotEmpty == true ? th! : en,
          'secondary': mm?.isNotEmpty == true ? mm! : (th?.isNotEmpty == true ? en : ''),
        };
      case PrinterLanguageMode.dualEnglishMyanmar:
        return {
          'primary': en,
          'secondary': mm?.isNotEmpty == true ? mm! : '',
        };
      case PrinterLanguageMode.dualThaiEnglish:
        return {
          'primary': th?.isNotEmpty == true ? th! : en,
          'secondary': en != th ? en : '',
        };
      case PrinterLanguageMode.myanmarOnly:
        return {
          'primary': mm?.isNotEmpty == true ? mm! : en,
          'secondary': '',
        };
      case PrinterLanguageMode.thaiOnly:
        return {
          'primary': th?.isNotEmpty == true ? th! : en,
          'secondary': '',
        };
      case PrinterLanguageMode.englishOnly:
        return {
          'primary': en,
          'secondary': '',
        };
      case PrinterLanguageMode.threeLanguages:
        return {
          'primary': th?.isNotEmpty == true ? th! : en,
          'secondary': '${mm ?? ''} | $en'.trim(),
        };
    }
  }

  static String _resolveVariantNames(OrderItemVariantModel variant, PrinterLanguageMode mode) {
    final mm = variant.nameMm;
    final th = variant.nameTh;
    final en = variant.nameEn ?? variant.displayName;

    switch (mode) {
      case PrinterLanguageMode.dualThaiMyanmar:
        return th?.isNotEmpty == true && mm?.isNotEmpty == true ? '$th ($mm)' : (mm ?? th ?? en);
      case PrinterLanguageMode.dualEnglishMyanmar:
        return mm?.isNotEmpty == true && en.isNotEmpty ? '$en ($mm)' : (mm ?? en);
      case PrinterLanguageMode.dualThaiEnglish:
        return th?.isNotEmpty == true && en.isNotEmpty ? '$th ($en)' : (th ?? en);
      case PrinterLanguageMode.myanmarOnly:
        return mm ?? en;
      case PrinterLanguageMode.thaiOnly:
        return th ?? en;
      case PrinterLanguageMode.englishOnly:
        return en;
      case PrinterLanguageMode.threeLanguages:
        return '$en / ${th ?? ''} / ${mm ?? ''}'.trim();
    }
  }

  static String _resolveOptionName(OrderItemOptionModel opt, PrinterLanguageMode mode) {
    final mm = opt.nameMm;
    final th = opt.nameTh;
    final en = opt.name;

    switch (mode) {
      case PrinterLanguageMode.dualThaiMyanmar:
        return th?.isNotEmpty == true && mm?.isNotEmpty == true ? '$th ($mm)' : (mm ?? th ?? en);
      case PrinterLanguageMode.dualEnglishMyanmar:
        return mm?.isNotEmpty == true && en.isNotEmpty ? '$en ($mm)' : (mm ?? en);
      case PrinterLanguageMode.dualThaiEnglish:
        return th?.isNotEmpty == true && en.isNotEmpty ? '$th ($en)' : (th ?? en);
      case PrinterLanguageMode.myanmarOnly:
        return mm ?? en;
      case PrinterLanguageMode.thaiOnly:
        return th ?? en;
      case PrinterLanguageMode.englishOnly:
        return en;
      case PrinterLanguageMode.threeLanguages:
        return '$en / ${th ?? ''} / ${mm ?? ''}'.trim();
    }
  }

  /// Converts RGBA pixels to ESC/POS monochrome 1-bit raster bit image commands (`GS v 0`),
  /// sliced into 256px vertical bands so both Wi-Fi and Bluetooth printers with smaller
  /// receive buffers print long Myanmar/Thai receipts without garbling or dropping lines.
  static Uint8List _convertRgbaToEscPosRaster(Uint8List rgba, int width, int height) {
    final int widthBytes = (width + 7) ~/ 8;
    final int xL = widthBytes % 256;
    final int xH = widthBytes ~/ 256;
    const int maxBandHeight = 256;

    final BytesBuilder builder = BytesBuilder();

    // ESC @ (Initialize printer)
    builder.add([0x1B, 0x40]);

    for (int bandStartY = 0; bandStartY < height; bandStartY += maxBandHeight) {
      final int bandHeight = (bandStartY + maxBandHeight > height)
          ? (height - bandStartY)
          : maxBandHeight;
      final int yL = bandHeight % 256;
      final int yH = bandHeight ~/ 256;

      // GS v 0 0 xL xH yL yH (Print raster bit image, normal size)
      builder.add([0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]);

      final Uint8List rasterData = Uint8List(widthBytes * bandHeight);
      for (int localY = 0; localY < bandHeight; localY++) {
        final int y = bandStartY + localY;
        for (int x = 0; x < width; x++) {
          final int rgbaIndex = (y * width + x) * 4;
          final int r = rgba[rgbaIndex];
          final int g = rgba[rgbaIndex + 1];
          final int b = rgba[rgbaIndex + 2];
          final int a = rgba[rgbaIndex + 3];

          // If alpha is high and pixel is dark, turn bit ON (1 = Black, 0 = White)
          final bool isBlack = (a > 128) && ((r * 0.299 + g * 0.587 + b * 0.114) < 175);
          if (isBlack) {
            final int byteIndex = (localY * widthBytes) + (x ~/ 8);
            final int bitPos = 7 - (x % 8);
            rasterData[byteIndex] |= (1 << bitPos);
          }
        }
      }

      builder.add(rasterData);
    }

    // ESC d 4 (Feed 4 lines)
    builder.add([0x1B, 0x64, 0x04]);

    // GS V 66 0 (Paper Cut)
    builder.add([0x1D, 0x56, 0x42, 0x00]);

    return builder.toBytes();
  }
}
