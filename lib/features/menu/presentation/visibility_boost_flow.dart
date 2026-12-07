import 'package:intl/intl.dart';
import 'package:my_shop/core/network/api_helper.dart';

String apiErrorText(ApiException error) {
  final details = error.details?.trim();
  if (details != null && details.isNotEmpty) return details;
  return error.message;
}

String formatBoostUntil(DateTime endsAt) {
  return DateFormat('d MMM, HH:mm').format(endsAt.toLocal());
}
