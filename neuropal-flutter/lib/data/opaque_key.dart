/// A short key made from [text] that doesn't show what it was (an account's
/// id, a file's path). Not cryptographic: it only has to tell things apart.
String opaqueKey(String text) {
  int fnv(int seed) {
    var h = seed;
    for (final unit in text.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  return '${fnv(0x811C9DC5).toRadixString(36)}-${fnv(0x2B2D5A7F).toRadixString(36)}';
}
