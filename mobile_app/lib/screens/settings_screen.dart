import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => SettingsScreenState();
}

class SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _serverController = TextEditingController();
  final TextEditingController _repoController = TextEditingController();

  String _preferredAudio = 'Tamil';
  String _preferredSubtitle = 'English';
  StreamQualityPreference _preferredQuality = StreamQualityPreference.auto;
  FileSizePreference _fileSizePref = FileSizePreference.balanced;
  bool _prioritizeAudio = true;

  String? _lastRepoSyncTime;
  List<Map<String, dynamic>> _installedSources = [];
  bool _isSyncingRepo = false;
  bool _isTestingServer = false;
  bool? _isServerConnected;
  bool _isLoading = true;

  AppStorageBreakdown? _storage;
  int _memoryImageBytes = 0;
  bool _isLoadingStorage = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _serverController.dispose();
    _repoController.dispose();
    super.dispose();
  }

  void loadCacheInfo() {
    _refreshStorageStats();
  }

  Future<void> _refreshStorageStats() async {
    if (_isLoadingStorage) return;
    if (mounted) setState(() => _isLoadingStorage = true);
    try {
      final breakdown = await StorageService.instance.getStorageBreakdown();
      final memImgBytes = PaintingBinding.instance.imageCache.currentSizeBytes;
      if (mounted) {
        setState(() {
          _storage = breakdown;
          _memoryImageBytes = memImgBytes;
          _isLoadingStorage = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingStorage = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _loadSettings() async {
    final audio = await AppSettingsService.instance.getPreferredAudioLanguage();
    final sub = await AppSettingsService.instance.getPreferredSubtitleLanguage();
    final quality = await AppSettingsService.instance.getPreferredQuality();
    final size = await AppSettingsService.instance.getFileSizePreference();
    final prioAudio = await AppSettingsService.instance.getPrioritizePreferredAudio();
    final repoUrl = await AppSettingsService.instance.getScraperRepoUrl();
    final lastSync = await AppSettingsService.instance.getLastRepoSyncTime();
    final sources = await AppSettingsService.instance.getInstalledSources(
      fallbackConfig: SourceOrchestrator.defaultSourcesConfig,
    );

    final savedServer = await StorageService.instance.getApiBaseUrl();
    _serverController.text = savedServer ?? ApiClient.instance.baseUrl;
    _repoController.text = repoUrl;

    if (mounted) {
      setState(() {
        _preferredAudio = audio;
        _preferredSubtitle = sub;
        _preferredQuality = quality;
        _fileSizePref = size;
        _prioritizeAudio = prioAudio;
        _lastRepoSyncTime = lastSync;
        _installedSources = sources;
        _isLoading = false;
      });
      _testServerConnection();
      _refreshStorageStats();
    }
  }

  Future<void> _testServerConnection() async {
    setState(() => _isTestingServer = true);
    bool ok = false;
    try {
      final res = await ApiClient.instance.getDashboards();
      ok = res.isNotEmpty;
    } catch (_) {
      ok = false;
    }
    if (mounted) {
      setState(() {
        _isServerConnected = ok;
        _isTestingServer = false;
      });
    }
  }

  Future<void> _saveServerUrl() async {
    final url = _serverController.text.trim();
    if (url.isEmpty) return;
    await StorageService.instance.setApiBaseUrl(url);
    ApiClient.instance = ApiClient(baseUrl: url);
    _showToast('Server URL saved');
    await _testServerConnection();
  }

  Future<void> _resetServerUrl() async {
    await StorageService.instance.resetApiBaseUrl();
    ApiClient.instance = ApiClient(baseUrl: ApiClient.defaultBaseUrl);
    _serverController.text = ApiClient.instance.baseUrl;
    _showToast('Reset server URL to default');
    await _testServerConnection();
  }

  Future<void> _syncRepo() async {
    setState(() => _isSyncingRepo = true);
    try {
      final result = await SourceOrchestrator.syncRemoteRepo();
      if (result.success) {
        final lastSync = await AppSettingsService.instance.getLastRepoSyncTime();
        final sources = await AppSettingsService.instance.getInstalledSources(
          fallbackConfig: SourceOrchestrator.defaultSourcesConfig,
        );
        if (mounted) {
          setState(() {
            _lastRepoSyncTime = lastSync;
            _installedSources = sources;
          });
          _showToast('Repository synced successfully');
        }
      } else {
        _showToast('Sync failed: ${result.message}', isError: true);
      }
    } catch (e) {
      _showToast('Sync error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSyncingRepo = false);
    }
  }

  Future<void> _toggleSource(String id, bool currentEnabled) async {
    final next = !currentEnabled;
    await AppSettingsService.instance.setSourceEnabled(id, next);
    final sources = await AppSettingsService.instance.getInstalledSources(
      fallbackConfig: SourceOrchestrator.defaultSourcesConfig,
    );
    if (mounted) {
      setState(() => _installedSources = sources);
      _showToast('$id ${next ? "enabled" : "disabled"}');
    }
  }

  Future<void> _clearHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MobileTheme.surfaceElevated,
        title: const Text('Clear Watch History?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'This will reset all in-progress continue watching and completed titles.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await StorageService.instance.clearContinueWatching();
      await StorageService.instance.clearCompletedWatching();
      await StorageService.instance.compactDatabase();
      await _refreshStorageStats();
      _showToast('Watch history cleared');
    }
  }

  Future<void> _clearAppCache() async {
    await AppSettingsService.instance.clearScraperCache();
    SourceOrchestrator.clearMemoryCache();
    ApiClient.instance.clearCache();
    await StorageService.instance.compactDatabase();
    await _refreshStorageStats();
    _showToast('Scraper and stream cache cleared');
  }

  Future<void> _clearTempAndImageCache() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await StorageService.instance.clearAppTempCache();
    ApiClient.instance.clearCache();
    await _refreshStorageStats();
    _showToast('Image and temp cache cleared');
  }

  Widget _storageRow(String label, String detail, int bytes, Color dotColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                if (detail.isNotEmpty)
                  Text(detail, style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11)),
              ],
            ),
          ),
          Text(
            _formatBytes(bytes),
            style: const TextStyle(
              color: MobileTheme.textBody,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDataAndStorageSection() {
    final s = _storage;
    final scraperAndStreamBytes = (s?.scraperScriptBytes ?? 0) + (s?.streamCacheBytes ?? 0);
    final tempAndRamBytes = (s?.tempCacheBytes ?? 0) + _memoryImageBytes;
    final historyBytes = s?.historyLibraryBytes ?? 0;
    final totalUsedBytes = (s?.totalDiskBytes ?? 0) + _memoryImageBytes;
    final otherBytes = totalUsedBytes - historyBytes - scraperAndStreamBytes - tempAndRamBytes;

    return _buildCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total Storage Used', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12)),
                  const SizedBox(height: 2),
                  Text(
                    s == null ? 'Measuring…' : _formatBytes(totalUsedBytes),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: _isLoadingStorage
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent))
                  : const Icon(Icons.refresh_rounded, color: Colors.white70, size: 20),
              tooltip: 'Recalculate Storage',
              onPressed: _isLoadingStorage ? null : _refreshStorageStats,
            ),
          ],
        ),
        if (s != null && totalUsedBytes > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 6,
              color: MobileTheme.surfaceElevated,
              child: Row(
                children: [
                  if (historyBytes > 0)
                    Expanded(
                      flex: ((historyBytes * 1000) / totalUsedBytes).round().clamp(15, 1000),
                      child: Container(color: const Color(0xFF3B82F6)),
                    ),
                  if (scraperAndStreamBytes > 0)
                    Expanded(
                      flex: ((scraperAndStreamBytes * 1000) / totalUsedBytes).round().clamp(15, 1000),
                      child: Container(color: MobileTheme.accent),
                    ),
                  if (tempAndRamBytes > 0)
                    Expanded(
                      flex: ((tempAndRamBytes * 1000) / totalUsedBytes).round().clamp(15, 1000),
                      child: Container(color: const Color(0xFFF59E0B)),
                    ),
                  if (otherBytes > 0)
                    Expanded(
                      flex: ((otherBytes * 1000) / totalUsedBytes).round().clamp(15, 1000),
                      child: Container(color: const Color(0xFF64748B)),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _storageRow(
          'Watch History & Library',
          s == null ? '' : '${s.historyCount} tracked titles · SQLite DB',
          historyBytes,
          const Color(0xFF3B82F6),
        ),
        _storageRow(
          'Scraper & Stream Cache',
          s == null ? '' : '${s.cachedScriptCount} scripts · ${s.cachedStreamTitles} cached titles',
          scraperAndStreamBytes,
          MobileTheme.accent,
        ),
        _storageRow(
          'Images & Temp Cache',
          'Disk temp (${_formatBytes(s?.tempCacheBytes ?? 0)}) · RAM (${_formatBytes(_memoryImageBytes)})',
          tempAndRamBytes,
          const Color(0xFFF59E0B),
        ),
        if (otherBytes > 0)
          _storageRow(
            'Preferences & App Files',
            'Settings, search history & files',
            otherBytes,
            const Color(0xFF64748B),
          ),
        const Divider(color: Colors.white12, height: 22),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white70,
              side: const BorderSide(color: Colors.white24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.history_rounded, size: 18),
            label: const Text('Clear Watch History & Progress'),
            onPressed: _clearHistory,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: MobileTheme.accent,
              side: BorderSide(color: MobileTheme.accent.withValues(alpha: 0.4)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Clear Scraper & Stream Cache'),
            onPressed: _clearAppCache,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white70,
              side: const BorderSide(color: Colors.white24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.cleaning_services_rounded, size: 17),
            label: const Text('Clear Image & Temp Cache'),
            onPressed: _clearTempAndImageCache,
          ),
        ),
      ],
    );
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.redAccent.shade700 : MobileTheme.surfaceElevated,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: MobileTheme.accent,
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildCard({required List<Widget> children}) {
    return Material(
      color: MobileTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: MobileTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: MobileTheme.accent)),
      );
    }

    final isTablet = MobileBreakpoints.isTablet(context);

    return Scaffold(
      backgroundColor: MobileTheme.background,
      appBar: AppBar(
        automaticallyImplyLeading: Navigator.canPop(context),
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: MobileTheme.borderSubtle),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: isTablet ? 28 : 16, vertical: 12),
            physics: const BouncingScrollPhysics(),
            children: [
          // AUDIO & SUBTITLES
          _buildSectionHeader('AUDIO & SUBTITLES'),
          _buildCard(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Preferred Audio', style: TextStyle(color: Colors.white, fontSize: 14)),
                  DropdownButton<String>(
                    value: AppSettingsService.availableAudioLanguages.contains(_preferredAudio)
                        ? _preferredAudio
                        : 'Tamil',
                    dropdownColor: MobileTheme.surfaceElevated,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    underline: const SizedBox.shrink(),
                    items: AppSettingsService.availableAudioLanguages
                        .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                        .toList(),
                    onChanged: (val) async {
                      if (val != null) {
                        await AppSettingsService.instance.setPreferredAudioLanguage(val);
                        setState(() => _preferredAudio = val);
                      }
                    },
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Preferred Subtitles', style: TextStyle(color: Colors.white, fontSize: 14)),
                  DropdownButton<String>(
                    value: AppSettingsService.availableSubtitleLanguages.contains(_preferredSubtitle)
                        ? _preferredSubtitle
                        : 'English',
                    dropdownColor: MobileTheme.surfaceElevated,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    underline: const SizedBox.shrink(),
                    items: AppSettingsService.availableSubtitleLanguages
                        .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                        .toList(),
                    onChanged: (val) async {
                      if (val != null) {
                        await AppSettingsService.instance.setPreferredSubtitleLanguage(val);
                        setState(() => _preferredSubtitle = val);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),

          // STREAM RANKING
          _buildSectionHeader('STREAM RANKING & PLAYBACK'),
          _buildCard(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Preferred Quality', style: TextStyle(color: Colors.white, fontSize: 14)),
                  DropdownButton<StreamQualityPreference>(
                    value: _preferredQuality,
                    dropdownColor: MobileTheme.surfaceElevated,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    underline: const SizedBox.shrink(),
                    items: StreamQualityPreference.values
                        .map((q) => DropdownMenuItem(value: q, child: Text(q.label)))
                        .toList(),
                    onChanged: (val) async {
                      if (val != null) {
                        await AppSettingsService.instance.setPreferredQuality(val);
                        setState(() => _preferredQuality = val);
                      }
                    },
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('File Size Target', style: TextStyle(color: Colors.white, fontSize: 14)),
                  DropdownButton<FileSizePreference>(
                    value: _fileSizePref,
                    dropdownColor: MobileTheme.surfaceElevated,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    underline: const SizedBox.shrink(),
                    items: FileSizePreference.values
                        .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                        .toList(),
                    onChanged: (val) async {
                      if (val != null) {
                        await AppSettingsService.instance.setFileSizePreference(val);
                        setState(() => _fileSizePref = val);
                      }
                    },
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Prioritize Preferred Audio', style: TextStyle(color: Colors.white, fontSize: 14)),
                subtitle: const Text('Score language matches above stream resolution', style: TextStyle(color: Colors.white54, fontSize: 12)),
                value: _prioritizeAudio,
                activeThumbColor: MobileTheme.accent,
                onChanged: (val) async {
                  await AppSettingsService.instance.setPrioritizePreferredAudio(val);
                  setState(() => _prioritizeAudio = val);
                },
              ),
            ],
          ),

          // DATA & STORAGE (above Sources)
          _buildSectionHeader('DATA & STORAGE'),
          _buildDataAndStorageSection(),

          // EXTENSION REPO & SOURCES
          _buildSectionHeader('SCRAPER SOURCES & REPO'),
          _buildCard(
            children: [
              TextField(
                controller: _repoController,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Scraper Repository URL',
                  labelStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                  filled: true,
                  fillColor: Colors.black26,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.save_rounded, color: MobileTheme.accent),
                    tooltip: 'Save Repo URL',
                    onPressed: () async {
                      await AppSettingsService.instance.setScraperRepoUrl(_repoController.text.trim());
                      _showToast('Saved scraper repository URL');
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isSyncingRepo
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.sync_rounded, size: 16),
                      label: Text(_isSyncingRepo ? 'Syncing...' : 'Sync Repository'),
                      onPressed: _isSyncingRepo ? null : _syncRepo,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white60,
                      side: const BorderSide(color: Colors.white12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () async {
                      await AppSettingsService.instance.resetScraperRepoUrl();
                      _repoController.text = AppSettingsService.defaultRepoUrl;
                      _showToast('Reset repo to default');
                    },
                    child: const Text('Reset'),
                  ),
                ],
              ),
              if (_lastRepoSyncTime != null) ...[
                const SizedBox(height: 8),
                Text('Last sync: $_lastRepoSyncTime', style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ],
              if (_installedSources.isNotEmpty) ...[
                const Divider(color: Colors.white12, height: 24),
                const Text('Installed Sources', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                ..._installedSources.map((s) {
                  final id = s['id']?.toString() ?? '';
                  final name = s['name']?.toString() ?? id;
                  final enabled = s['enabled'] != false;
                  return SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(name, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    subtitle: Text(s['source_type']?.toString() ?? '', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    value: enabled,
                    activeThumbColor: MobileTheme.accent,
                    onChanged: (_) => _toggleSource(id, enabled),
                  );
                }),
              ],
            ],
          ),

          // BACKEND SERVER CONFIGURATION
          _buildSectionHeader('BACKEND SERVER CONFIGURATION'),
          _buildCard(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _isServerConnected == true
                          ? Colors.green.withValues(alpha: 0.15)
                          : (_isServerConnected == false ? MobileTheme.accent.withValues(alpha: 0.15) : Colors.white10),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isServerConnected == true
                          ? Icons.cloud_done_rounded
                          : (_isServerConnected == false ? Icons.cloud_off_rounded : Icons.cloud_sync_rounded),
                      color: _isServerConnected == true
                          ? Colors.greenAccent
                          : (_isServerConnected == false ? MobileTheme.accent : Colors.white60),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _isServerConnected == true
                          ? 'Server Online'
                          : (_isServerConnected == false ? 'Server Offline' : 'Checking...'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                  ),
                  IconButton(
                    icon: _isTestingServer
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent))
                        : const Icon(Icons.refresh_rounded, color: Colors.white70, size: 20),
                    tooltip: 'Test Connection',
                    onPressed: _isTestingServer ? null : _testServerConnection,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _serverController,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'API Base URL',
                  labelStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                  filled: true,
                  fillColor: Colors.black26,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.save_rounded, color: MobileTheme.accent),
                    tooltip: 'Save URL',
                    onPressed: _saveServerUrl,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white60,
                    side: const BorderSide(color: Colors.white12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _resetServerUrl,
                  child: const Text('Reset Server to Default'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
