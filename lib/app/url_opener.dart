// Opening links in the system browser, restricted to web addresses.
import 'package:url_launcher/url_launcher.dart';

/// Opens [uri] outside the app. Returns false if nothing could open it.
typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> launchInBrowser(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Turns what the user saved into a safe web address, or null if it isn't one.
/// Only http and https are allowed, so a saved `file:` or `javascript:` link
/// can never be launched. An address with no scheme gets `https://`.
Uri? safeWebUri(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) {
    // "name:something" is a scheme (mailto:, javascript:, ...) -> reject.
    // "host:8080" is a host and port -> fine.
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:(?!\d)').hasMatch(text)) return null;
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return uri;
}
