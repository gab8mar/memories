int compareVersions(String a, String b) {
  final partsA = _parseNumericParts(a);
  final partsB = _parseNumericParts(b);
  final maxLen = partsA.length > partsB.length ? partsA.length : partsB.length;
  for (var i = 0; i < maxLen; i++) {
    final va = i < partsA.length ? partsA[i] : 0;
    final vb = i < partsB.length ? partsB[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

String cleanVersionTag(String raw) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
    cleaned = cleaned.substring(1);
  }
  return cleaned;
}

List<int> _parseNumericParts(String version) {
  final clean = cleanVersionTag(version).split('-').first;
  return clean.split('.').map((part) => int.tryParse(part) ?? 0).toList();
}
