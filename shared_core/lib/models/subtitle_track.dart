class SubtitleTrack {
  final String name;
  final String language;
  final String url;
  final int popularity;
  final String? id;
  final String? source;
  final String? format;
  final bool isDefault;

  const SubtitleTrack({
    required this.name,
    required this.language,
    required this.url,
    this.popularity = 0,
    this.id,
    this.source,
    this.format,
    this.isDefault = false,
  });

  bool get isExternal => url.isNotEmpty;
  bool get isEmbedded => !isExternal && id != null;
  bool get isFromStream => source != null && source!.isNotEmpty && source != 'OpenSubtitles';
  bool get isEnglish => matchesLanguage('english');
  bool matchesLanguage(String preferred) =>
      _matchesLanguage(language, preferred) || _matchesLanguage(name, preferred);

  String get label {
    final lang = language.trim();
    if (lang.isNotEmpty) return '[${lang.toUpperCase()}] ${name.isNotEmpty ? name : 'Track'}';
    return name.isNotEmpty ? name : 'Unknown';
  }

  static String? inferFormat(String url, [String? explicitFormat]) {
    final fmt = explicitFormat?.trim().toLowerCase();
    if (fmt == 'vtt' || fmt == 'srt' || fmt == 'ass') return fmt;
    final clean = url.split('?').first.toLowerCase();
    if (clean.endsWith('.srt')) return 'srt';
    if (clean.endsWith('.ass') || clean.endsWith('.ssa')) return 'ass';
    if (clean.endsWith('.vtt')) return 'vtt';
    return null;
  }

  static SubtitleTrack? tryFromScraper(dynamic raw, {String? source}) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final url = map['url']?.toString().trim() ?? '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) return null;

    final rawLabel = (map['label'] ?? map['name'] ?? map['title'])?.toString().trim() ?? '';
    final rawLang = (map['lang'] ?? map['language'])?.toString().trim() ?? '';
    final lang = rawLang.isNotEmpty ? rawLang : (rawLabel.isNotEmpty ? rawLabel : 'und');
    final name = rawLabel.isNotEmpty ? rawLabel : lang;
    final isDefault = map['default'] == true || map['is_default'] == true;
    final explicitPop = (map['popularity'] as num?)?.toInt();

    return SubtitleTrack(
      name: name,
      language: lang,
      url: url,
      popularity: explicitPop ?? (isDefault ? 2000 : 1500),
      source: map['source']?.toString().trim().isNotEmpty == true ? map['source'].toString().trim() : source,
      format: inferFormat(url, map['format']?.toString()),
      isDefault: isDefault,
    );
  }

  static List<SubtitleTrack> parseScraperList(dynamic rawList, {String? source}) {
    if (rawList is! List) return const [];
    final out = <SubtitleTrack>[];
    final seenUrls = <String>{};
    for (final item in rawList) {
      final track = tryFromScraper(item, source: source);
      if (track == null || !seenUrls.add(track.url)) continue;
      out.add(track);
    }
    return out;
  }

  static const Map<String, String> _langAliases = {
    'en': 'english',
    'eng': 'english',
    'es': 'spanish',
    'spa': 'spanish',
    'ja': 'japanese',
    'jpn': 'japanese',
    'ko': 'korean',
    'kor': 'korean',
    'zh': 'chinese',
    'chi': 'chinese',
    'zho': 'chinese',
    'de': 'german',
    'ger': 'german',
    'deu': 'german',
    'fr': 'french',
    'fre': 'french',
    'fra': 'french',
    'hi': 'hindi',
    'hin': 'hindi',
    'ta': 'tamil',
    'tam': 'tamil',
    'te': 'telugu',
    'tel': 'telugu',
    'ml': 'malayalam',
    'mal': 'malayalam',
    'kn': 'kannada',
    'kan': 'kannada',
    'pt': 'portuguese',
    'por': 'portuguese',
    'ru': 'russian',
    'rus': 'russian',
    'it': 'italian',
    'ita': 'italian',
    'ar': 'arabic',
    'ara': 'arabic',
    'id': 'indonesian',
    'ind': 'indonesian',
  };

  static String _normLangToken(String raw) {
    final c = raw.trim().toLowerCase();
    if (c.isEmpty) return '';
    final primary = c.split(RegExp(r'[-_\s(/]+')).first;
    return _langAliases[c] ?? _langAliases[primary] ?? c;
  }

  static bool _matchesLanguage(String candidate, String preferred) {
    final cRaw = candidate.trim().toLowerCase();
    final pNorm = _normLangToken(preferred);
    final cNorm = _normLangToken(candidate);
    if (cRaw.isEmpty || pNorm.isEmpty) return false;
    return cNorm == pNorm || cRaw.contains(pNorm) || cNorm.contains(pNorm);
  }

  static int _sourceTier(SubtitleTrack t) {
    if (t.isFromStream) return t.isDefault ? 0 : 1;
    if (t.isEmbedded) return 2;
    return 3;
  }

  static List<SubtitleTrack> mergeAndPrioritize({
    List<SubtitleTrack> streamSubtitles = const [],
    List<SubtitleTrack> embeddedSubtitles = const [],
    List<SubtitleTrack> backendSubtitles = const [],
    String? preferredLanguage,
  }) {
    final merged = <SubtitleTrack>[];
    final seenUrls = <String>{};
    final seenIds = <String>{};

    void addAll(List<SubtitleTrack> list) {
      for (final t in list) {
        if (t.url.isNotEmpty) {
          if (!seenUrls.add(t.url)) continue;
        } else if (t.id != null) {
          if (!seenIds.add(t.id!)) continue;
        }
        merged.add(t);
      }
    }

    addAll(streamSubtitles);
    addAll(embeddedSubtitles);
    addAll(backendSubtitles);

    final pref = preferredLanguage?.trim() ?? '';
    merged.sort((a, b) {
      if (pref.isNotEmpty) {
        final aMatch = _matchesLanguage(a.language, pref) || _matchesLanguage(a.name, pref);
        final bMatch = _matchesLanguage(b.language, pref) || _matchesLanguage(b.name, pref);
        if (aMatch != bMatch) return aMatch ? -1 : 1;
      }
      final tierCmp = _sourceTier(a).compareTo(_sourceTier(b));
      if (tierCmp != 0) return tierCmp;
      return b.popularity.compareTo(a.popularity);
    });

    return merged;
  }

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) {
    final url = json['url'] as String? ?? '';
    final isDefault = json['is_default'] == true || json['default'] == true;
    return SubtitleTrack(
      name: (json['name'] ?? json['label'] ?? json['title']) as String? ?? '',
      language: (json['language'] ?? json['lang']) as String? ?? '',
      url: url,
      popularity: (json['popularity'] as num?)?.toInt() ?? 0,
      id: json['id']?.toString(),
      source: json['source'] as String?,
      format: inferFormat(url, json['format'] as String?),
      isDefault: isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'language': language,
    'url': url,
    'popularity': popularity,
    if (id != null) 'id': id,
    if (source != null) 'source': source,
    if (format != null) 'format': format,
    if (isDefault) 'is_default': true,
  };
}

typedef SubtitleTrackInfo = SubtitleTrack;
