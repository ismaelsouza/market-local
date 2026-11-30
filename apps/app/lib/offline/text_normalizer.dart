const Map<String, String> _diacriticMap = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ý': 'y',
  'ÿ': 'y',
};

/// Normaliza texto de busca removendo acentos, padronizando caixa baixa e espacos.
String normalizeSearchText(String input) {
  final lower = input.trim().toLowerCase();
  if (lower.isEmpty) return '';

  final buf = StringBuffer();
  var prevSpace = false;
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final mapped = _diacriticMap[ch] ?? ch;
    final isWhitespace = mapped.trim().isEmpty;
    if (isWhitespace) {
      if (!prevSpace && buf.isNotEmpty) {
        buf.write(' ');
      }
      prevSpace = true;
    } else {
      buf.write(mapped);
      prevSpace = false;
    }
  }
  return buf.toString().trim();
}
