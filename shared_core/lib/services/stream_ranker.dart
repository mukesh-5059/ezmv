import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/stream_progress_event.dart';
import '../models/stream_source.dart';

class StreamMetrics {
  final int ttfbMs;
  final double throughputMbPerSec;
  final double estimatedBitrateMbPerSec;
  final double headroomRatio;
  final bool isQualified;
  final int bytesTransferred;
  final String? explicitError;

  const StreamMetrics({
    required this.ttfbMs,
    required this.throughputMbPerSec,
    required this.estimatedBitrateMbPerSec,
    required this.headroomRatio,
    required this.isQualified,
    required this.bytesTransferred,
    this.explicitError,
  });
}

class RankedStreamResult {
  final StreamSource topStream;
  final List<StreamSource> fallbackStreams;
  final List<StreamSource> unprobedStreams;
  final List<StreamSource> failedStreams;
  final Map<String, StreamMetrics> metrics;
  final bool hasQualifiedStreams;

  const RankedStreamResult({
    required this.topStream,
    this.fallbackStreams = const [],
    this.unprobedStreams = const [],
    this.failedStreams = const [],
    this.metrics = const {},
    this.hasQualifiedStreams = true,
  });
}

class StreamRanker {
  static final http.Client _sharedClient = http.Client();
  static final RegExp _sizeRegex = RegExp(r'(\d+(?:\.\d+)?)\s*(GB|GiB|MB|MiB)', caseSensitive: false);

  static int? parseSizeBytes(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final match = _sizeRegex.firstMatch(text);
    if (match == null) return null;
    final val = double.tryParse(match.group(1) ?? '');
    if (val == null) return null;
    final unit = (match.group(2) ?? '').toUpperCase();
    if (unit.contains('G')) return (val * 1024 * 1024 * 1024).round();
    if (unit.contains('M')) return (val * 1024 * 1024).round();
    return null;
  }

  static double estimateBitrateMbPerSec(StreamSource stream, {int? runtimeMinutes}) {
    final runtimeSec = (runtimeMinutes != null && runtimeMinutes > 0) ? runtimeMinutes * 60 : 7200;
    int? sizeBytes = stream.sizeBytes;
    if (sizeBytes == null || sizeBytes <= 0) {
      final combined = '${stream.filename ?? ''} ${stream.formattedSize ?? ''}';
      sizeBytes = parseSizeBytes(combined);
    }
    if (sizeBytes != null && sizeBytes > 50 * 1024 * 1024) {
      return (sizeBytes / (1024 * 1024)) / runtimeSec;
    }
    final q = stream.quality.toLowerCase();
    if (q.contains('4k') || q.contains('2160')) return 2.50;
    if (q.contains('1080')) return 0.75;
    if (q.contains('720')) return 0.35;
    if (q.contains('480') || q.contains('sd')) return 0.15;
    return 0.50;
  }

  static bool _isManifestStream(StreamSource stream, String contentType) {
    final lowUrl = stream.url.toLowerCase();
    return lowUrl.contains('.m3u8') ||
        lowUrl.contains('.mpd') ||
        contentType.contains('mpegurl') ||
        contentType.contains('dash+xml');
  }

  static StreamMetrics _failedMetrics(String reason, {int ttfbMs = 9999}) => StreamMetrics(
        ttfbMs: ttfbMs,
        throughputMbPerSec: 0.0,
        estimatedBitrateMbPerSec: 0.0,
        headroomRatio: 0.0,
        isQualified: false,
        bytesTransferred: 0,
        explicitError: reason,
      );

  static String? _validatePayload(
    StreamSource stream,
    String contentType,
    List<int> bytes, {
    required bool isManifest,
    required bool reachedEof,
  }) {
    if (contentType.contains('text/html')) return 'HTML Challenge';
    if (contentType.contains('application/json')) return 'Error Payload';
    if (!isManifest && contentType.contains('text/plain')) return 'Invalid Media';
    if (bytes.isEmpty) return 'Empty Response';

    final prefix = String.fromCharCodes(bytes.take(512)).replaceFirst('\uFEFF', '').trimLeft();
    final lowPrefix = prefix.toLowerCase();
    if (lowPrefix.startsWith('<!doctype') || lowPrefix.startsWith('<html')) return 'HTML Challenge';
    if (lowPrefix.startsWith('{') || lowPrefix.startsWith('[')) return 'Error Payload';

    final looksHls = lowPrefix.startsWith('#extm3u');
    final looksDash = lowPrefix.contains('<mpd');
    final detectedManifest = isManifest || looksHls || looksDash;

    if (detectedManifest) {
      final lowUrl = stream.url.toLowerCase();
      final isHls = looksHls || lowUrl.contains('.m3u8') || contentType.contains('mpegurl') || (!lowUrl.contains('.mpd') && !looksDash);
      if (isHls) {
        if (!lowPrefix.contains('#extm3u')) return 'Invalid Playlist';
        if (reachedEof) {
          final body = String.fromCharCodes(bytes).toLowerCase();
          final hasEntries = body.contains('#extinf') ||
              body.contains('#ext-x-stream-inf') ||
              body.split('\n').any((line) {
                final t = line.trim();
                return t.isNotEmpty && !t.startsWith('#');
              });
          if (!hasEntries) return 'Empty Playlist';
        }
      } else if (!lowPrefix.contains('<mpd')) {
        return 'Invalid Manifest';
      }
    } else {
      if (reachedEof && bytes.length < 512) return 'Invalid Media';
      final isPlainText = bytes.take(256).every(
            (b) => (b >= 0x20 && b <= 0x7E) || b == 0x09 || b == 0x0A || b == 0x0D,
          );
      if (isPlainText) return 'Invalid Media';
    }
    return null;
  }

  static Future<({List<int> bytes, bool reachedEof, Object? streamError})> _readSampleBytes(
    http.StreamedResponse response,
    int targetBytes,
    Duration remainingTimeout,
  ) async {
    final bytes = <int>[];
    var reachedEof = false;
    Object? streamError;
    final completer = Completer<void>();
    late StreamSubscription<List<int>> sub;

    sub = response.stream.listen(
      (chunk) {
        bytes.addAll(chunk);
        if (bytes.length >= targetBytes && !completer.isCompleted) {
          completer.complete();
          unawaited(sub.cancel().catchError((_) {}));
        }
      },
      onError: (e) {
        streamError = e;
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        reachedEof = true;
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    if (remainingTimeout > const Duration(milliseconds: 50)) {
      await completer.future.timeout(remainingTimeout, onTimeout: () {
        unawaited(sub.cancel().catchError((_) {}));
      });
    } else {
      unawaited(sub.cancel().catchError((_) {}));
    }

    return (bytes: bytes, reachedEof: reachedEof, streamError: streamError);
  }

  static Future<StreamSource> checkStreamHealth(
    StreamSource stream, {
    http.Client? client,
    Duration timeout = const Duration(milliseconds: 2200),
  }) async {
    final httpClient = client ?? _sharedClient;
    try {
      final uri = Uri.tryParse(stream.url);
      if (uri == null || !uri.hasScheme) return stream.copyWith(isFailed: true, failureReason: 'Invalid URL');

      final headers = Map<String, String>.from(stream.headers ?? {});
      if (!headers.containsKey('User-Agent')) {
        headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
      }
      final lowUrl = stream.url.toLowerCase();
      final isManifestUrl = lowUrl.contains('.m3u8') || lowUrl.contains('.mpd');
      if (!isManifestUrl) headers['Range'] = 'bytes=0-2047';

      final stopwatch = Stopwatch()..start();
      final request = http.Request('GET', uri)..headers.addAll(headers);
      final streamedResponse = await httpClient.send(request).timeout(timeout);
      final status = streamedResponse.statusCode;
      final contentType = (streamedResponse.headers['content-type'] ?? '').toLowerCase();
      final isManifest = _isManifestStream(stream, contentType);

      if (status >= 400 && status != 416) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return stream.copyWith(isFailed: true, failureReason: 'HTTP $status');
      }
      if (contentType.contains('text/html')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return stream.copyWith(isFailed: true, failureReason: 'HTML Challenge');
      }
      if (contentType.contains('application/json')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return stream.copyWith(isFailed: true, failureReason: 'Error Payload');
      }
      if (!isManifest && contentType.contains('text/plain')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return stream.copyWith(isFailed: true, failureReason: 'Invalid Media');
      }

      final remaining = Duration(milliseconds: (timeout.inMilliseconds - stopwatch.elapsedMilliseconds).clamp(0, timeout.inMilliseconds));
      final sample = await _readSampleBytes(streamedResponse, isManifest ? 4096 : 1024, remaining);
      if (sample.streamError != null && sample.bytes.isEmpty) {
        return stream.copyWith(isFailed: true, failureReason: 'Connection Dropped');
      }

      final payloadError = _validatePayload(
        stream,
        contentType,
        sample.bytes,
        isManifest: isManifest,
        reachedEof: sample.reachedEof,
      );
      if (payloadError != null) {
        final reason = payloadError == 'Empty Response' && remaining.inMilliseconds <= 50 ? 'Timed Out' : payloadError;
        return stream.copyWith(isFailed: true, failureReason: reason);
      }
      return stream;
    } on TimeoutException {
      return stream.copyWith(isFailed: true, failureReason: 'Timed Out');
    } on http.ClientException {
      return stream.copyWith(isFailed: true, failureReason: 'Connection Dropped');
    } on SocketException {
      return stream.copyWith(isFailed: true, failureReason: 'Connection Refused');
    } on HandshakeException {
      return stream.copyWith(isFailed: true, failureReason: 'SSL Error');
    } catch (_) {
      return stream.copyWith(isFailed: true, failureReason: 'Unreachable');
    }
  }

  static Future<StreamMetrics?> probeStream(
    StreamSource stream, {
    int? runtimeMinutes,
    http.Client? client,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final httpClient = client ?? _sharedClient;
    try {
      final uri = Uri.tryParse(stream.url);
      if (uri == null || !uri.hasScheme) return _failedMetrics('Invalid URL');

      final headers = Map<String, String>.from(stream.headers ?? {});
      if (!headers.containsKey('User-Agent')) {
        headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
      }

      final lowUrl = stream.url.toLowerCase();
      final isManifestUrl = lowUrl.contains('.m3u8') || lowUrl.contains('.mpd');
      if (!isManifestUrl) headers['Range'] = 'bytes=0-65535';

      final request = http.Request('GET', uri)..headers.addAll(headers);
      final stopwatch = Stopwatch()..start();

      final streamedResponse = await httpClient.send(request).timeout(timeout);
      final ttfbMs = stopwatch.elapsedMilliseconds;
      final contentType = (streamedResponse.headers['content-type'] ?? '').toLowerCase();
      final isManifest = _isManifestStream(stream, contentType);

      if (streamedResponse.statusCode >= 400 && streamedResponse.statusCode != 416) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return _failedMetrics('HTTP ${streamedResponse.statusCode}');
      }
      if (contentType.contains('text/html')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return _failedMetrics('HTML Challenge');
      }
      if (contentType.contains('application/json')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return _failedMetrics('Error Payload');
      }
      if (!isManifest && contentType.contains('text/plain')) {
        unawaited(streamedResponse.stream.drain().catchError((_) {}));
        return _failedMetrics('Invalid Media');
      }

      final targetBytes = isManifest ? 16384 : 65536;
      final remainingMs = timeout.inMilliseconds - stopwatch.elapsedMilliseconds;
      final sample = await _readSampleBytes(
        streamedResponse,
        targetBytes,
        Duration(milliseconds: remainingMs > 0 ? remainingMs : 0),
      );
      if (sample.streamError != null && sample.bytes.isEmpty) {
        return _failedMetrics('Connection Dropped');
      }

      final payloadError = _validatePayload(
        stream,
        contentType,
        sample.bytes,
        isManifest: isManifest,
        reachedEof: sample.reachedEof,
      );
      if (payloadError != null) {
        final reason = payloadError == 'Empty Response' && remainingMs <= 50 ? 'Timed Out' : payloadError;
        return _failedMetrics(reason, ttfbMs: ttfbMs);
      }

      final bytes = sample.bytes;
      final downloadDuration = (stopwatch.elapsedMilliseconds - ttfbMs) / 1000.0;
      final throughputMbPerSec = (bytes.length / (1024 * 1024)) / (downloadDuration > 0 ? downloadDuration : 0.001);

      final bitrate = estimateBitrateMbPerSec(stream, runtimeMinutes: runtimeMinutes);
      final headroom = bitrate > 0 ? throughputMbPerSec / bitrate : 1.0;

      final isMkv = lowUrl.contains('.mkv');
      final totalSize = stream.sizeBytes ?? parseSizeBytes('${stream.filename ?? ''} ${stream.formattedSize ?? ''}');
      final minHeadroom = (isMkv && (totalSize ?? 0) > 4 * 1024 * 1024 * 1024) ? 2.0 : 1.4;

      final isQualified = ttfbMs <= 2000 && headroom >= minHeadroom && bytes.isNotEmpty;

      return StreamMetrics(
        ttfbMs: ttfbMs,
        throughputMbPerSec: throughputMbPerSec,
        estimatedBitrateMbPerSec: bitrate,
        headroomRatio: headroom,
        isQualified: isQualified,
        bytesTransferred: bytes.length,
      );
    } on TimeoutException {
      return _failedMetrics('Timed Out');
    } on http.ClientException {
      return _failedMetrics('Connection Dropped');
    } on SocketException {
      return _failedMetrics('Connection Refused');
    } on HandshakeException {
      return _failedMetrics('SSL Error');
    } catch (_) {
      return _failedMetrics('Unreachable');
    }
  }

  static int _qualityRank(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('4k') || q.contains('2160')) return 4;
    if (q.contains('1080')) return 3;
    if (q.contains('720')) return 2;
    if (q.contains('480')) return 1;
    return 0;
  }

  static int compareBySpeed(StreamSource a, StreamSource b) {
    final aSpeed = a.headroomRatio;
    final bSpeed = b.headroomRatio;

    if (aSpeed != null && bSpeed != null) {
      final aQual = aSpeed >= 1.4;
      final bQual = bSpeed >= 1.4;
      if (aQual && bQual) {
        final pCmp = (a.priority ?? 100).compareTo(b.priority ?? 100);
        if (pCmp != 0) return pCmp;
        return bSpeed.compareTo(aSpeed);
      }
      if (aQual != bQual) return aQual ? -1 : 1;
      if (aSpeed != bSpeed) return bSpeed.compareTo(aSpeed);
    } else if (aSpeed != null && bSpeed == null) {
      return aSpeed > 0.0 ? -1 : 1;
    } else if (aSpeed == null && bSpeed != null) {
      return bSpeed > 0.0 ? 1 : -1;
    }

    final pCmp = (a.priority ?? 100).compareTo(b.priority ?? 100);
    if (pCmp != 0) return pCmp;

    final qCmp = _qualityRank(b.quality).compareTo(_qualityRank(a.quality));
    if (qCmp != 0) return qCmp;

    return 0;
  }

  static Future<({List<StreamSource> healthy, List<StreamSource> failed})> _runHealthGate(
    List<StreamSource> sortedCandidates, {
    http.Client? client,
    void Function(String message, int checked, int healthy)? onProgress,
    void Function(ProbingStageEvent event)? onStageProgress,
  }) async {
    final totalCandidates = sortedCandidates.length;
    onProgress?.call('Checking $totalCandidates streams...', 0, 0);
    onStageProgress?.call(ProbingStageEvent(
      stage: 1,
      current: 0,
      total: totalCandidates,
      healthy: 0,
      message: 'Checking stream availability across providers...',
    ));

    final healthResults = <StreamSource>[];
    const healthConcurrency = 16;
    for (int i = 0; i < sortedCandidates.length; i += healthConcurrency) {
      final end = (i + healthConcurrency < sortedCandidates.length) ? i + healthConcurrency : sortedCandidates.length;
      final chunk = sortedCandidates.sublist(i, end);
      final results = await Future.wait(chunk.map((s) => checkStreamHealth(s, client: client)));
      healthResults.addAll(results);
      final healthyCount = healthResults.where((s) => !s.isFailed).length;
      final msg = 'Stage 1/2: Health check ($end/$totalCandidates streams, $healthyCount healthy)...';
      onProgress?.call(msg, end, healthyCount);
      onStageProgress?.call(ProbingStageEvent(
        stage: 1,
        current: end,
        total: totalCandidates,
        healthy: healthyCount,
        message: msg,
      ));
    }

    return (
      healthy: healthResults.where((s) => !s.isFailed).toList(),
      failed: healthResults.where((s) => s.isFailed).toList(),
    );
  }

  static Future<({List<StreamSource> healthy, List<StreamSource> failed})> checkCachedStreamsHealth(
    List<StreamSource> cachedStreams, {
    http.Client? client,
    void Function(String message, int checked, int healthy)? onProgress,
  }) async {
    if (cachedStreams.isEmpty) {
      return (healthy: <StreamSource>[], failed: <StreamSource>[]);
    }
    final sorted = cachedStreams
        .map((s) => s.copyWith(isFailed: false, failureReason: null))
        .toList()
      ..sort(compareBySpeed);
    final res = await _runHealthGate(sorted, client: client, onProgress: onProgress);
    final healthy = List<StreamSource>.from(res.healthy)..sort(compareBySpeed);
    return (healthy: healthy, failed: res.failed);
  }

  static Future<RankedStreamResult> rankStreams(
    List<StreamSource> candidates, {
    int? runtimeMinutes,
    int maxProbes = 6,
    int targetQualified = 3,
    int batchSize = 2,
    Duration perStreamTimeout = const Duration(milliseconds: 1500),
    http.Client? client,
    void Function(String message, int probedCount, int qualifiedCount)? onProgress,
    void Function(ProbingStageEvent event)? onStageProgress,
  }) async {
    if (candidates.isEmpty) {
      throw ArgumentError('candidates list cannot be empty');
    }

    // Sort candidates by speed if known, then quality tier
    final sortedCandidates = List<StreamSource>.from(candidates)..sort(compareBySpeed);
    final gate = await _runHealthGate(
      sortedCandidates,
      client: client,
      onProgress: (msg, end, _) => onProgress?.call(msg, end, 0),
      onStageProgress: onStageProgress,
    );
    final healthy = gate.healthy;
    final failed = List<StreamSource>.from(gate.failed);

    final qualified = <StreamSource>[];
    final metricsMap = <String, StreamMetrics>{};
    final probedList = <StreamSource>[];
    int probedCount = 0;

    // Stage 2: Sliding Pool (concurrency 3) on healthy candidates only
    final poolCandidates = List<StreamSource>.from(healthy);
    final totalToProbe = poolCandidates.length < maxProbes ? poolCandidates.length : maxProbes;
    const poolConcurrency = 3;
    final activeProbes = <Future<void>>{};

    onStageProgress?.call(ProbingStageEvent(
      stage: 2,
      current: 0,
      total: totalToProbe,
      healthy: healthy.length,
      qualified: 0,
      message: 'Measuring stream throughput and headroom...',
    ));

    for (final stream in poolCandidates) {
      if (qualified.length >= targetQualified) break;

      late Future<void> probeTask;
      probeTask = () async {
        if (qualified.length >= targetQualified) return;
        final summary = '${stream.provider.toUpperCase()} ${stream.quality}';
        onProgress?.call('Stage 2/2: Probing speed ($summary, ${probedCount + 1}/$totalToProbe)...', probedCount + 1, qualified.length);

        final metrics = await probeStream(
          stream,
          runtimeMinutes: runtimeMinutes,
          client: client,
          timeout: perStreamTimeout,
        );
        probedCount++;

        if (metrics == null || metrics.explicitError != null || metrics.headroomRatio <= 0.0) {
          failed.add(stream.copyWith(isFailed: true, failureReason: metrics?.explicitError ?? 'Stalled'));
          return;
        }

        final headroom = metrics.headroomRatio;
        final enriched = stream.copyWith(headroomRatio: headroom);
        probedList.add(enriched);
        metricsMap[stream.url] = metrics;

        if (metrics.isQualified && !qualified.any((q) => q.url == stream.url)) {
          qualified.add(enriched);
        }

        final msg = metrics.isQualified
            ? 'Stage 2/2: Qualified ${stream.provider.toUpperCase()} ${stream.quality} (${headroom.toStringAsFixed(1)}x)'
            : 'Stage 2/2: Probing speed ($probedCount/$totalToProbe) - $summary';
        onProgress?.call(msg, probedCount, qualified.length);
        onStageProgress?.call(ProbingStageEvent(
          stage: 2,
          current: probedCount,
          total: totalToProbe,
          healthy: healthy.length,
          qualified: qualified.length,
          message: msg,
        ));
      }();

      activeProbes.add(probeTask);
      probeTask.whenComplete(() => activeProbes.remove(probeTask));

      if (activeProbes.length >= poolConcurrency) {
        await Future.any(activeProbes);
      }
    }

    if (activeProbes.isNotEmpty && qualified.length < targetQualified) {
      await Future.wait(activeProbes);
    }

    // 1. Probed streams with measured speed > 0, sorted strictly descending by speed
    final speedRankedProbed = probedList
        .where((s) => !failed.any((f) => f.url == s.url) && (s.headroomRatio ?? 0.0) > 0.0)
        .toList()
      ..sort(compareBySpeed);

    // 2. Unprobed Stage 1 healthy streams, sorted by quality
    final probedUrls = probedList.map((s) => s.url).toSet();
    final failedUrls = failed.map((f) => f.url).toSet();
    final unprobed = healthy
        .where((s) => !probedUrls.contains(s.url) && !failedUrls.contains(s.url))
        .toList()
      ..sort(compareBySpeed);

    final allActive = [...speedRankedProbed, ...unprobed];
    if (allActive.isEmpty) {
      return RankedStreamResult(
        topStream: failed.first,
        fallbackStreams: const [],
        unprobedStreams: const [],
        failedStreams: failed,
        metrics: metricsMap,
        hasQualifiedStreams: false,
      );
    }

    final top = allActive.first;
    final remainingActive = allActive.where((s) => s.url != top.url).toList();
    final fallbacks = remainingActive.take(2).toList();
    final unprobedRemaining = remainingActive.skip(fallbacks.length).toList();

    return RankedStreamResult(
      topStream: top,
      fallbackStreams: fallbacks,
      unprobedStreams: unprobedRemaining,
      failedStreams: failed,
      metrics: metricsMap,
      hasQualifiedStreams: speedRankedProbed.isNotEmpty,
    );
  }

  static Future<StreamSource?> findNextFallback(
    List<StreamSource> unprobedStreams, {
    int? runtimeMinutes,
    Duration timeout = const Duration(milliseconds: 2500),
    http.Client? client,
  }) async {
    final pool = List<StreamSource>.from(unprobedStreams);
    StreamSource? bestCandidate;
    double highestHeadroom = 0.0;

    while (pool.isNotEmpty) {
      final candidate = pool.removeAt(0);
      final metrics = await probeStream(
        candidate,
        runtimeMinutes: runtimeMinutes,
        client: client,
        timeout: timeout,
      );
      if (metrics == null || metrics.explicitError != null || metrics.headroomRatio <= 0.0) continue;
      final enriched = candidate.copyWith(headroomRatio: metrics.headroomRatio);
      if (metrics.isQualified) {
        return enriched;
      }
      if (metrics.headroomRatio > highestHeadroom) {
        highestHeadroom = metrics.headroomRatio;
        bestCandidate = enriched;
      }
    }
    return bestCandidate;
  }

  static Future<bool> checkInternetReachability({
    http.Client? client,
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final httpClient = client ?? _sharedClient;
    try {
      final uri = Uri.parse('http://clients3.google.com/generate_204');
      final res = await httpClient.get(uri).timeout(timeout);
      return res.statusCode == 204 || res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
