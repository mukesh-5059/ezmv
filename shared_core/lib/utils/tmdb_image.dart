final RegExp _tmdbSizeRegex = RegExp(r'/t/p/(w\d+|original)/');

String resolveTmdbImageUrl(String? pathOrUrl, {String size = 'w185'}) {
  final raw = pathOrUrl?.trim() ?? '';
  if (raw.isEmpty) return '';
  if (raw.startsWith('http')) {
    if (raw.contains('image.tmdb.org/t/p/') && _tmdbSizeRegex.hasMatch(raw)) {
      return raw.replaceFirst(_tmdbSizeRegex, '/t/p/$size/');
    }
    return raw;
  }
  final cleanPath = raw.startsWith('/') ? raw : '/$raw';
  return 'https://image.tmdb.org/t/p/$size$cleanPath';
}
