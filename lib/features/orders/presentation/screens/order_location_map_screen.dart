import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/order_model.dart';
import '../../../../core/utils/app_colors.dart';
import '../../../../core/presentation/widgets/app_dialog.dart';

/// Full-screen interactive map screen showing the customer's exact delivery location,
/// complete address details, copyable address section, and one-tap navigation.
class OrderLocationMapScreen extends StatefulWidget {
  final OrderModel order;
  final double? shopLatitude;
  final double? shopLongitude;

  const OrderLocationMapScreen({
    super.key,
    required this.order,
    this.shopLatitude,
    this.shopLongitude,
  });

  @override
  State<OrderLocationMapScreen> createState() => _OrderLocationMapScreenState();
}

class _OrderLocationMapScreenState extends State<OrderLocationMapScreen> {
  GoogleMapController? _mapController;
  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};

  double get _deliveryLat => widget.order.deliveryAddress?.latitude ?? 0.0;
  double get _deliveryLon => widget.order.deliveryAddress?.longitude ?? 0.0;
  double get _shopLat => widget.shopLatitude ?? widget.order.lat ?? 0.0;
  double get _shopLon => widget.shopLongitude ?? widget.order.lon ?? 0.0;

  bool get _hasValidDeliveryCoords => _deliveryLat != 0.0 && _deliveryLon != 0.0;
  bool get _hasValidShopCoords => _shopLat != 0.0 && _shopLon != 0.0;

  @override
  void initState() {
    super.initState();
    _setupMapMarkers();
  }

  void _setupMapMarkers() {
    _markers.clear();
    _polylines.clear();

    if (_hasValidDeliveryCoords) {
      final deliveryPos = LatLng(_deliveryLat, _deliveryLon);
      final building = widget.order.deliveryAddress?.buildingName?.trim();
      final snippetText = (building != null && building.isNotEmpty)
          ? building
          : widget.order.deliveryAddress?.address ?? '';

      _markers.add(
        Marker(
          markerId: const MarkerId('delivery_customer'),
          position: deliveryPos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRose),
          infoWindow: InfoWindow(
            title: widget.order.customerName.isNotEmpty
                ? widget.order.customerName
                : 'Customer Delivery',
            snippet: snippetText,
          ),
        ),
      );

      // Add shop marker & connection line if shop coords are available
      if (_hasValidShopCoords) {
        final shopPos = LatLng(_shopLat, _shopLon);
        _markers.add(
          Marker(
            markerId: const MarkerId('shop_origin'),
            position: shopPos,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
            infoWindow: const InfoWindow(title: 'Your Shop'),
          ),
        );

        _polylines.add(
          Polyline(
            polylineId: const PolylineId('route_preview'),
            points: [shopPos, deliveryPos],
            color: const Color(0xFFFF5252),
            width: 3,
            patterns: [PatternItem.dash(15), PatternItem.gap(10)],
          ),
        );
      }
    }
  }

  Future<void> _recenterOnDelivery() async {
    if (!_hasValidDeliveryCoords || _mapController == null) return;
    await _mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(_deliveryLat, _deliveryLon),
          zoom: 16.5,
        ),
      ),
    );
  }

  Future<void> _fitBothShopAndDelivery() async {
    if (!_hasValidDeliveryCoords || !_hasValidShopCoords || _mapController == null) {
      await _recenterOnDelivery();
      return;
    }

    final southwest = LatLng(
      _deliveryLat < _shopLat ? _deliveryLat : _shopLat,
      _deliveryLon < _shopLon ? _deliveryLon : _shopLon,
    );
    final northeast = LatLng(
      _deliveryLat > _shopLat ? _deliveryLat : _shopLat,
      _deliveryLon > _shopLon ? _deliveryLon : _shopLon,
    );

    final bounds = LatLngBounds(southwest: southwest, northeast: northeast);
    await _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 80),
    );
  }

  Future<void> _openGoogleMapsNavigation() async {
    if (!_hasValidDeliveryCoords) {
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
      if (mounted) {
        AppDialog.showToast(context, 'Could not launch Google Maps', isError: true);
      }
    }
  }

  Future<void> _callCustomer() async {
    final phone = widget.order.customerPhone.trim();
    if (phone.isEmpty || phone == '-') {
      AppDialog.showToast(context, 'Customer phone number not available', isError: true);
      return;
    }

    final uri = Uri.parse('tel:$phone');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        AppDialog.showToast(context, 'Could not open phone dialer', isError: true);
      }
    }
  }

  String _buildFormattedAddressText() {
    final buffer = StringBuffer();
    final addr = widget.order.deliveryAddress;
    final building = addr?.buildingName?.trim();
    final floor = addr?.floor?.trim();
    final street = addr?.streetLine.trim() ?? '';
    final note = addr?.note?.trim();
    final phone = widget.order.customerPhone.trim();
    final name = widget.order.customerName.trim();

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
    if (_hasValidDeliveryCoords) {
      buffer.writeln('Maps: https://maps.google.com/?q=$_deliveryLat,$_deliveryLon');
    }

    return buffer.toString().trim();
  }

  void _copyAddressToClipboard() {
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
    final initialPos = _hasValidDeliveryCoords
        ? LatLng(_deliveryLat, _deliveryLon)
        : const LatLng(13.7563, 100.5018); // Bangkok default fallback

    final addr = widget.order.deliveryAddress;
    final building = addr?.buildingName?.trim();
    final floor = addr?.floor?.trim();
    final street = addr?.streetLine.trim() ?? '';
    final note = addr?.note?.trim();

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // 1. Full Screen Interactive Google Map
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: initialPos,
              zoom: 16.5,
            ),
            markers: _markers,
            polylines: _polylines,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            compassEnabled: true,
            mapToolbarEnabled: false,
            onMapCreated: (controller) {
              _mapController = controller;
            },
          ),

          // 2. Floating Top Header
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Back Button
                Material(
                  elevation: 4,
                  shadowColor: Colors.black26,
                  shape: const CircleBorder(),
                  color: Colors.white,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.arrow_back, color: Colors.black87, size: 22),
                    ),
                  ),
                ),

                // Order Number Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(PhosphorIconsFill.receipt, size: 16, color: Color(0xFFFF5252)),
                      const SizedBox(width: 6),
                      Text(
                        'Order #${widget.order.id}',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),

                // Recenter Button
                Material(
                  elevation: 4,
                  shadowColor: Colors.black26,
                  shape: const CircleBorder(),
                  color: Colors.white,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _hasValidShopCoords ? _fitBothShopAndDelivery : _recenterOnDelivery,
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(PhosphorIconsRegular.crosshair, color: Colors.black87, size: 22),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. Bottom Delivery Address & Action Panel
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).padding.bottom + 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(24),
                  topRight: Radius.circular(24),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Center drag indicator
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  // Customer Name & Direct Call Button
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1F2),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFFFE4E6)),
                        ),
                        child: const Icon(
                          PhosphorIconsFill.user,
                          color: Color(0xFFFF5252),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.order.customerName.isNotEmpty
                                  ? widget.order.customerName
                                  : 'Customer',
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              widget.order.customerPhone != '-' && widget.order.customerPhone.isNotEmpty
                                  ? widget.order.customerPhone
                                  : 'Delivery Location Pin',
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                color: Colors.grey.shade600,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.order.customerPhone != '-' && widget.order.customerPhone.isNotEmpty)
                        IconButton(
                          onPressed: _callCustomer,
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFFE8F5E9),
                            foregroundColor: const Color(0xFF2E7D32),
                          ),
                          icon: const Icon(PhosphorIconsFill.phoneCall, size: 20),
                        ),
                    ],
                  ),

                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),

                  // Condo / Building Name (Highlighted)
                  if (building != null && building.isNotEmpty) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          PhosphorIconsFill.buildings,
                          size: 18,
                          color: Color(0xFFFF5252),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            building,
                            style: GoogleFonts.poppins(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],

                  // Room / Floor
                  if (floor != null && floor.isNotEmpty) ...[
                    Row(
                      children: [
                        Icon(
                          PhosphorIconsRegular.door,
                          size: 16,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Room / Floor: $floor',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],

                  // Full Street Address
                  if (street.isNotEmpty) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          PhosphorIconsRegular.mapPin,
                          size: 16,
                          color: Colors.grey.shade500,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            street,
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              color: Colors.grey.shade700,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],

                  // Driver Note (if any)
                  if (note != null && note.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            PhosphorIconsFill.notePencil,
                            size: 16,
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

                  // Action Buttons (Copy Address & Open Google Maps Navigation)
                  Row(
                    children: [
                      // 1-Tap Copy Full Address Button
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _copyAddressToClipboard,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            side: const BorderSide(color: Color(0xFFFF5252), width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            backgroundColor: const Color(0xFFFFF5F5),
                          ),
                          icon: const Icon(
                            PhosphorIconsRegular.copy,
                            size: 18,
                            color: Color(0xFFFF5252),
                          ),
                          label: Text(
                            'Copy Address',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFF5252),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Turn-by-Turn Navigation Button
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _openGoogleMapsNavigation,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            backgroundColor: const Color(0xFFFF5252),
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(
                            PhosphorIconsFill.navigationArrow,
                            size: 18,
                            color: Colors.white,
                          ),
                          label: Text(
                            'Navigation',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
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
