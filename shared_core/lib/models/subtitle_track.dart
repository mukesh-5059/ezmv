class SubtitleTrack {
  final String name;
  final String language;
  final String url;
  final int popularity;

  /// Identifier of an embedded subtitle track exposed by the player.
  ///
  /// External tracks (served by the backend) leave this `null` and are
  /// identified by [url] instead.
  final String? id;

  const SubtitleTrack({
    required this.name,
    required this.language,
    required this.url,
    this.popularity = 0,
    this.id,
  });

  /// Whether this track must be downloaded/loaded from [url].
  bool get isExternal => url.isNotEmpty;

  /// Whether this track is embedded in the media container.
  bool get isEmbedded => !isExternal && id != null;

  bool get isEnglish => language.toLowerCase().contains('eng');
  String get label {
    final lang = language.trim();
    if (lang.isNotEmpty) {
      return '[${lang.toUpperCase()}] ${name.isNotEmpty ? name : 'Track'}';
    }
    return name.isNotEmpty ? name : 'Unknown';
  }

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) => SubtitleTrack(
    name: json['name'] as String? ?? '',
    language: json['language'] as String? ?? '',
    url: json['url'] as String? ?? '',
    popularity: (json['popularity'] as num?)?.toInt() ?? 0,
    id: json['id']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'language': language,
    'url': url,
    'popularity': popularity,
    if (id != null) 'id': id,
  };
}

typedef SubtitleTrackInfo = SubtitleTrack;
