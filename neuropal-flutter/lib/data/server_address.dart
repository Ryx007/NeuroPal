// The server's address as a person types it → the base every request starts
// with, or why it can't be used.
//
// Plain http is only for machines at home: this device, a private network,
// a .local name, Tailscale (which encrypts by itself). A public name always
// means https, typed or not: a sign-in must never cross the internet in the
// clear.

/// The server a build talks to until the person types another one.
const String kDefaultServer = String.fromEnvironment(
  'NEUROPAL_SERVER',
  defaultValue: 'https://api.ryx007.work',
);

/// Either [base] ("https://api.ryx007.work", no slash at the end) or
/// [problem], a sentence for the field.
typedef ServerAddress = ({String? base, String? problem});

ServerAddress parseServerAddress(String raw) {
  ServerAddress no(String problem) => (base: null, problem: problem);
  var s = raw.trim();
  if (s.isEmpty) return no('Type the address of a server.');
  final scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://').firstMatch(s)?[1];
  if (scheme != null && !{'http', 'https'}.contains(scheme.toLowerCase())) {
    return no('An address starts with https:// or http://.');
  }
  if (scheme == null) {
    final host = Uri.tryParse('http://$s')?.host ?? '';
    s = '${isHomeAddress(host) ? 'http' : 'https'}://$s';
  }
  final uri = Uri.tryParse(s);
  final host = uri?.host.toLowerCase() ?? '';
  if (uri == null ||
      host.isEmpty ||
      host.contains('%') ||
      uri.userInfo.isNotEmpty) {
    return no('That doesn’t look like an address.');
  }
  if (uri.scheme == 'http' && !isHomeAddress(host)) {
    return no('$host needs https:// in front.');
  }
  // "…/api" is where the server's own routes start.
  final path = uri.path
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'^/api$'), '');
  final port = uri.hasPort ? ':${uri.port}' : '';
  final name = host.contains(':') ? '[$host]' : host;
  return (base: '${uri.scheme}://$name$port$path', problem: null);
}

/// This device, a private network, a .local name, Tailscale.
bool isHomeAddress(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' ||
      h == '::1' ||
      h.endsWith('.local') ||
      h.endsWith('.ts.net')) {
    return true;
  }
  final parts = [for (final p in h.split('.')) int.tryParse(p) ?? -1];
  if (parts.length != 4 || parts.any((p) => p < 0 || p > 255)) return false;
  final [a, b, _, _] = parts;
  return a == 127 ||
      a == 10 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 100 && b >= 64 && b <= 127);
}

/// "api.ryx007.work", "192.168.1.20:4000": how the app names a server.
String serverName(String base) => base.replaceFirst(RegExp(r'^https?://'), '');

bool isEncrypted(String base) => base.startsWith('https://');
