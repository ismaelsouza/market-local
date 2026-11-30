final RegExp _uuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Extrai o `lojaId` de um payload QR (`wayfinder://loja/<uuid>?...` ou UUID direto).
String? parseEntryQrLojaId(String rawPayload) {
  final trimmed = rawPayload.trim();
  if (trimmed.isEmpty) return null;
  if (_uuidRegex.hasMatch(trimmed)) {
    return trimmed.toLowerCase();
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;

  if (uri.scheme == 'wayfinder' && uri.host == 'loja') {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty && _uuidRegex.hasMatch(segments.first)) {
      return segments.first.toLowerCase();
    }
  }

  return null;
}
