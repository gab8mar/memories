String normalizeSearchText(String input) {
  final lower = input.toLowerCase().trim();
  const accents = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
  };
  final buffer = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    final ch = lower[i];
    buffer.write(accents[ch] ?? ch);
  }
  return buffer.toString();
}

const Map<String, List<String>> _semanticSynonyms = {
  'cedula': [
    'cedula',
    'identidad',
    'ciudadania',
    'republica',
    'ecuador',
    'pasaporte',
    'licencia',
    'documento',
    'document',
    'paper',
    'text',
    'handwriting',
    'id',
    'card',
    'passport',
    'driver',
    'scan',
  ],
  'dni': [
    'dni',
    'cedula',
    'identidad',
    'documento',
    'document',
    'paper',
    'id',
    'card',
  ],
  'identidad': [
    'identidad',
    'cedula',
    'ciudadania',
    'documento',
    'document',
    'paper',
    'passport',
  ],
  'documento': [
    'documento',
    'documentos',
    'cedula',
    'pasaporte',
    'licencia',
    'acta',
    'certificado',
    'contrato',
    'document',
    'paper',
    'text',
    'handwriting',
    'letter',
    'page',
    'scan',
  ],
  'documentos': [
    'documento',
    'documentos',
    'cedula',
    'pasaporte',
    'licencia',
    'acta',
    'certificado',
    'contrato',
    'document',
    'paper',
    'text',
    'handwriting',
    'letter',
    'page',
    'scan',
  ],
  'pasaporte': ['pasaporte', 'passport', 'document', 'paper', 'visa'],
  'licencia': ['licencia', 'conducir', 'driver', 'license', 'document', 'card'],
  'carnet': ['carnet', 'credencial', 'id', 'card', 'badge', 'document'],
  'factura': [
    'factura',
    'total',
    'iva',
    'ruc',
    'recibo',
    'comprobante',
    'subtotal',
    'receipt',
    'document',
    'paper',
    'invoice',
    'text',
  ],
  'facturas': [
    'factura',
    'total',
    'iva',
    'ruc',
    'recibo',
    'comprobante',
    'receipt',
    'document',
    'paper',
  ],
  'recibo': [
    'recibo',
    'factura',
    'comprobante',
    'pago',
    'transferencia',
    'receipt',
    'document',
    'paper',
  ],
  'pago': [
    'pago',
    'transferencia',
    'comprobante',
    'banco',
    'deposito',
    'receipt',
    'screenshot',
  ],
  'banco': ['banco', 'pichincha', 'guayaquil', 'pacifico', 'produbanco', 'cuenta', 'transferencia'],
  'captura': ['screenshot', 'screen', 'captura', 'screenshots', 'whatsapp'],
  'capturas': ['screenshot', 'screen', 'captura', 'screenshots'],
  'persona': ['person', 'face', 'smile', 'portrait', 'selfie', 'people', 'human'],
  'personas': ['person', 'face', 'smile', 'portrait', 'selfie', 'people', 'human'],
  'selfie': ['selfie', 'face', 'portrait', 'person', 'smile'],
  'cara': ['face', 'smile', 'portrait', 'person'],
  'perro': ['dog', 'puppy', 'pet', 'animal', 'canine'],
  'gato': ['cat', 'kitten', 'pet', 'animal', 'feline'],
  'mascota': ['pet', 'dog', 'cat', 'animal', 'puppy', 'kitten'],
  'mascotas': ['pet', 'dog', 'cat', 'animal', 'puppy', 'kitten'],
  'comida': ['food', 'meal', 'dish', 'cuisine', 'lunch', 'dinner', 'breakfast', 'fruit', 'cake', 'drink', 'coffee', 'restaurant'],
  'auto': ['car', 'vehicle', 'automobile', 'wheel', 'tire', 'traffic'],
  'carro': ['car', 'vehicle', 'automobile', 'wheel', 'tire'],
  'moto': ['motorcycle', 'scooter', 'bike', 'vehicle'],
  'playa': ['beach', 'sea', 'ocean', 'sand', 'coast', 'wave', 'water'],
  'mar': ['sea', 'ocean', 'water', 'beach', 'wave'],
  'naturaleza': ['nature', 'plant', 'tree', 'flower', 'forest', 'leaf', 'mountain', 'sky', 'landscape'],
  'flor': ['flower', 'petal', 'plant', 'blossom', 'rose'],
  'flores': ['flower', 'petal', 'plant', 'blossom'],
  'cielo': ['sky', 'cloud', 'sunset', 'sunrise', 'sun'],
  'noche': ['night', 'dark', 'moon', 'evening', 'star'],
  'atardecer': ['sunset', 'sunrise', 'sky', 'orange', 'horizon'],
  'casa': ['house', 'home', 'building', 'room', 'interior', 'furniture'],
  'texto': ['text', 'paper', 'document', 'handwriting', 'font', 'book', 'poster'],
  'libro': ['book', 'page', 'reading', 'paper', 'text'],
  'video': ['video', 'mp4', 'mov', 'mkv'],
  'videos': ['video', 'mp4', 'mov', 'mkv'],
};

bool matchesSearchQuery({
  required String query,
  required String ocrText,
  required String labels,
  required String fileName,
  required String albumName,
  required bool isVideo,
  String dateText = '',
}) {
  final normalizedQuery = normalizeSearchText(query);
  if (normalizedQuery.isEmpty) return true;

  final tokens = normalizedQuery
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return true;

  final haystack = normalizeSearchText(
    '$ocrText $labels $fileName $albumName $dateText ${isVideo ? 'video mp4' : 'foto imagen'}',
  );

  for (final token in tokens) {
    final expanded = _semanticSynonyms[token];
    if (expanded == null) {
      if (!haystack.contains(token)) {
        return false;
      }
    } else {
      final matchedAny = expanded.any(haystack.contains);
      if (!matchedAny) {
        return false;
      }
    }
  }
  return true;
}
