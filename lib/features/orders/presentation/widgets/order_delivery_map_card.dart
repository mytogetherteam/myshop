import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/order_model.dart';
import '../../../../core/utils/app_colors.dart';
import '../../../../core/presentation/widgets/app_dialog.dart';
import '../screens/order_location_map_screen.dart';

/// Professional Delivery Location Card for MyShop order detail page.
/// - Shows a mini Google Map pinned at customer's delivery coordinates.
/// - Tapping anywhere on the map opens the full-screen [OrderLocationMapScreen].
/// - Bottom card shows complete address (Condo/Building, Room/Floor, Street, Note)
///   with a 1-tap Copy Address button and Google Maps Directions button.
class OrderDeliveryMapCard extends StatelessWidget {
  final OrderModel order;
  final double? shopLatitude;
  final double? shopLongitude;

  const OrderDeliveryMapCard({
    super.key,
    required this.order,
    this.shopLatitude,
    this.shopLongitude,
  });

  double get _deliveryLat => order.deliveryAddress?.latitude ?? 0.0;
  double get _deliveryLon => order.deliveryAddress?.longitude ?? 0.0;
  bool get _hasValidCoords => _deliveryLat != 0.0 && _deliveryLon != 0.0;

  void _openFullMap(BuildContext context) {
    if (!_hasValidCoords) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OrderLocationMapScreen(
          order: order,
          shopLatitude: shopLatitude,
          shopLongitude: shopLongitude,
        ),
      ),
    );
  }

  Future<void> _openNavigation(BuildContext context) async {
    if (!_hasValidCoords) {
      AppDialog.showToast(context, 'Delivery coordinates unavailable', isError: true);
      return;
    }

    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$_deliveryLat,$_deliveryLon',
    );

    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(url, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      if (context.mounted) {
        AppDialog.showToast(context, 'Could not launch Google Maps', isError: true);
      }
    }
  }

  String _buildFormattedAddressText() {
    final buffer = StringBuffer();
    final addr = order.deliveryAddress;
    final building = addr?.buildingName?.trim();
    final floor = addr?.floor?.trim();
    final street = addr?.streetLine.trim() ?? '';
    final note = addr?.note?.trim();
    final phone = order.customerPhone.trim();
    final name = order.customerName.trim();

    if (name.isNotEmpty && name != 'Customer') {
      buffer.writeln('Customer: $name');
    }
    if (phone.isNotEmpty && phone != '-') {
      buffer.writeln('Phone: $phone');
    }
    if (building != null && building.isNotEmpty) {
      buffer.writeln('Condo/Building: $building');
    }
    if (floor != null && floor.isNotEmpty) {
      buffer.writeln('Room/Floor: $floor');
    }
    if (street.isNotEmpty) {
      buffer.writeln('Address: $street');
    }
    if (note != null && note.isNotEmpty) {
      buffer.writeln('Note: $note');
    }
    if (_hasValidCoords) {
      buffer.writeln('Maps: https://maps.google.com/?q=$_deliveryLat,$_deliveryLon');
    }

    return buffer.toString().trim();
  }

  void _copyAddress(BuildContext context) {
    final text = _buildFormattedAddressText();
    if (text.isEmpty) {
      AppDialog.showToast(context, 'No address to copy', isError: true);
      return;
    }

    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    AppDialog.showToast(context, 'Delivery address copied to clipboard!');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final addr = order.deliveryAddress;
    final building = addr?.buildingName?.trim();
    final floor = addr?.floor?.trim();
    final street = addr?.streetLine.trim() ?? '';
    final note = addr?.note?.trim();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Mini Map Section (only when coordinates exist)
          if (_hasValidCoords) ...[
            ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
              child: SizedBox(
                height: 165,
                width: double.infinity,
                child: Stack(
                  children: [
                    // Embedded Google Map Preview
                    GoogleMap(
                      initialCameraPosition: CameraPosition(
                        target: LatLng(_deliveryLat, _deliveryLon),
                        zoom: 16.0,
                      ),
                      markers: {
                        Marker(
                          markerId: const MarkerId('preview_marker'),
                          position: LatLng(_deliveryLat, _deliveryLon),
                          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRose),
                        ),
                      },
                      zoomControlsEnabled: false,
                      myLocationButtonEnabled: false,
                      compassEnabled: false,
                      mapToolbarEnabled: false,
                      scrollGesturesEnabled: false,
                      zoomGesturesEnabled: false,
                      tiltGesturesEnabled: false,
                      rotateGesturesEnabled: false,
                      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
                    ),

                    // Click detector to open Full Map Screen
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _openFullMap(context),
                          splashColor: const Color(0xFFFF5252).withOpacity(0.15),
                          highlightColor: Colors.transparent,
                        ),
                      ),
                    ),

                    // Top "Full Screen / Tap to Expand" Badge
                    Positioned(
                      top: 10,
                      right: 10,
                      child: GestureDetector(
                        onTap: () => _openFullMap(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.72),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                PhosphorIconsBold.arrowsOut,
                                size: 13,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Full Map',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Bottom Pin Location Hint Banner
                    Positioned(
                      bottom: 8,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.92),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(color: Colors.black12, blurRadius: 3),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              PhosphorIconsFill.mapPin,
                              size: 13,
                              color: Color(0xFFFF5252),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              (building != null && building.isNotEmpty)
                                  ? building
                                  : 'Customer Pin Location',
                              style: GoogleFonts.poppins(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // 2. Address Content & Copyable Section
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with Delivery Title and Quick Copy Pill
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1F2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            PhosphorIconsFill.navigationArrow,
                            size: 15,
                            color: Color(0xFFFF5252),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          order.deliveryAddressTitle,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).textTheme.bodyLarge?.color,
                          ),
                        ),
                      ],
                    ),

                    // Quick Copy Pill Button
                    InkWell(
                      onTap: () => _copyAddress(context),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1F2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFFFE4E6)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              PhosphorIconsRegular.copy,
                              size: 13,
                              color: Color(0xFFFF5252),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: GoogleFonts.poppins(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFF5252),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Condo / Building Name (High Priority)
                if (building != null && building.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.22)),
                    ),
                    child: Row(
                      children: [
                        ShaderMask(
                          shaderCallback: (bounds) => AppColors.primaryGradient.createShader(bounds),
                          child: const Icon(
                            PhosphorIconsFill.buildings,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            building,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Room / Floor
                if (floor != null && floor.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          PhosphorIconsRegular.door,
                          size: 15,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Room / Floor: $floor',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Full Street Address
                if (street.isNotEmpty) ...[
                  Text(
                    street,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // Driver Note
                if (note != null && note.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          PhosphorIconsFill.notePencil,
                          size: 15,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Note: $note',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Bottom Action Buttons (Full Map & Directions)
                if (_hasValidCoords) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      // View Full Screen Map Button
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _openFullMap(context),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(
                            PhosphorIconsRegular.mapPinLine,
                            size: 16,
                            color: Color(0xFF475569),
                          ),
                          label: Text(
                            'Open Full Map',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF334155),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Google Maps Turn-by-Turn Navigation Button
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openNavigation(context),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            backgroundColor: const Color(0xFFFF5252),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(
                            PhosphorIconsFill.navigationArrow,
                            size: 16,
                            color: Colors.white,
                          ),
                          label: Text(
                            'Directions',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
