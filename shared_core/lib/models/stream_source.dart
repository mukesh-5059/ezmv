import 'subtitle_track.dart';

class StreamSource {
  final String url;
  final String quality;
  final String? filename;
  final int? sizeBytes;
  final String? formattedSize;
  final int? priority;
  final String provider;
  final String? host;
  final List<String> languages;
  final Map<String, String>? headers;
  final double? headroomRatio;
  final bool isFailed;
  final String? failureReason;
  final int? batchNumber;
  final List<SubtitleTrack> subtitles;

  const StreamSource({
    required this.url,
    required this.quality,
    this.filename,
    this.sizeBytes,
    this.formattedSize,
    this.priority,
    required this.provider,
    this.host,
    this.languages = const [],
    this.headers,
    this.headroomRatio,
    this.isFailed = false,
    this.failureReason,
    this.batchNumber,
    this.subtitles = const [],
  });

  StreamSource copyWith({
    String? url,
    String? quality,
    String? filename,
    int? sizeBytes,
    String? formattedSize,
    int? priority,
    String? provider,
    String? host,
    List<String>? languages,
    Map<String, String>? headers,
    double? headroomRatio,
    bool? isFailed,
    String? failureReason,
    int? batchNumber,
    List<SubtitleTrack>? subtitles,
  }) {
    return StreamSource(
      url: url ?? this.url,
      quality: quality ?? this.quality,
      filename: filename ?? this.filename,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      formattedSize: formattedSize ?? this.formattedSize,
      priority: priority ?? this.priority,
      provider: provider ?? this.provider,
      host: host ?? this.host,
      languages: languages ?? this.languages,
      headers: headers ?? this.headers,
      headroomRatio: headroomRatio ?? this.headroomRatio,
      isFailed: isFailed ?? this.isFailed,
      failureReason: failureReason ?? this.failureReason,
      batchNumber: batchNumber ?? this.batchNumber,
      subtitles: subtitles ?? this.subtitles,
    );
  }

  factory StreamSource.fromJson(Map<String, dynamic> json) {
    final rawLanguages = json['languages'] as List? ?? [];
    Map<String, String>? parsedHeaders;
    if (json['headers'] is Map) {
      parsedHeaders = (json['headers'] as Map).map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
    }
    final rawSubtitles = json['subtitles'] as List? ?? const [];
    final parsedSubtitles = rawSubtitles
        .whereType<Map>()
        .map((s) => SubtitleTrack.fromJson(Map<String, dynamic>.from(s)))
        .where((s) => s.url.isNotEmpty || s.id != null)
        .toList();

    return StreamSource(
      url: json['url'] as String? ?? '',
      quality: json['quality'] as String? ?? '',
      filename: json['filename'] as String?,
      sizeBytes: (json['size_bytes'] as num?)?.toInt(),
      formattedSize: json['formatted_size'] as String?,
      priority: (json['priority'] as num?)?.toInt(),
      provider: json['provider'] as String? ?? '',
      host: json['host'] as String?,
      languages: rawLanguages.map((l) => l.toString()).toList(),
      headers: parsedHeaders,
      headroomRatio: (json['headroom_ratio'] as num?)?.toDouble(),
      isFailed: json['is_failed'] as bool? ?? false,
      failureReason: json['failure_reason'] as String?,
      batchNumber: (json['batch_number'] as num?)?.toInt(),
      subtitles: parsedSubtitles,
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'quality': quality,
    'filename': filename,
    'size_bytes': sizeBytes,
    'formatted_size': formattedSize,
    'priority': priority,
    'provider': provider,
    'host': host,
    'languages': languages,
    'headers': headers,
    'headroom_ratio': headroomRatio,
    'is_failed': isFailed,
    'failure_reason': failureReason,
    'batch_number': batchNumber,
    if (subtitles.isNotEmpty) 'subtitles': subtitles.map((s) => s.toJson()).toList(),
  };
}
