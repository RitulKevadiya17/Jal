import 'package:url_launcher/url_launcher.dart';

import '../data/api.dart';
import 'i18n.dart';

String _digits(String phone) {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  return d.length == 10 ? '91$d' : d;
}

Future<void> callPhone(String? phone) async {
  if (phone == null || phone.isEmpty) return toast('No phone number yet.');
  final ok = await launchUrl(Uri(scheme: 'tel', path: '+${_digits(phone)}'));
  if (!ok) toast('Could not open the phone app.');
}

Future<void> whatsApp(String? phone, [String text = '']) async {
  text = tr(text);
  if (phone == null || phone.isEmpty) return toast('No phone number yet.');
  final uri = Uri.parse('https://wa.me/${_digits(phone)}${text.isEmpty ? '' : '?text=${Uri.encodeComponent(text)}'}');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok) toast('WhatsApp is not installed.');
}

Future<void> openMaps(double lat, double lng) async {
  final ok = await launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'), mode: LaunchMode.externalApplication);
  if (!ok) toast('Could not open maps.');
}

Future<void> openWeb(String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok) toast('Could not open the page.');
}

/// Public pages (privacy, terms, account deletion) are served by the JalLink server itself,
/// so by default they live at the same address as the API.
const _siteOverride = String.fromEnvironment('SITE_URL');
const siteUrl = _siteOverride == '' ? apiUrl : _siteOverride;

/// Share text through WhatsApp (the person picks the chat). Falls back to the share link in a browser.
Future<void> shareText(String text) async {
  final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok) toast('Could not open WhatsApp.');
}
