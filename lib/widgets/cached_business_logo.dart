import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../core/sha256_util.dart';

/// Disk-cached business logo renderer that eliminates repeat Supabase Storage
/// egress across app restarts without adding external dependencies.
///
/// - Downloads each unique logo URL at most once every 14 days (deduplicated in-flight).
/// - Decodes bitmaps at bounded `cacheWidth`/`cacheHeight` (160x160) for low RAM.
/// - Falls back cleanly to [fallback] when offline, invalid, or in headless tests.
class CachedBusinessLogo extends StatefulWidget {
  final String url;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final BoxFit fit;
  final Widget fallback;

  const CachedBusinessLogo({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    required this.fallback,
    this.borderRadius,
    this.fit = BoxFit.cover,
  });

  static const Duration _diskTtl = Duration(days: 14);
  static const int _maxLogoBytes = 5 * 1024 * 1024; // 5 MB safety cap
  static const int _maxCachedFiles = 30;
  static const int _decodeCacheDimension = 160;

  static final Map<String, File> _memoryFileCache = <String, File>{};
  static final Map<String, Future<File?>> _inFlightDownloads = <String, Future<File?>>{};

  /// Deterministic safe filename for a logo URL (useful for testing & cache lookup).
  static String cacheFileNameForUrl(String url) {
    final hash = Sha256Util.hexDigest(url.trim());
    return 'logo_$hash.img';
  }

  /// Clears in-memory file pointer cache (e.g. on sign-out or tests).
  static void clearMemoryIndex() {
    _memoryFileCache.clear();
    _inFlightDownloads.clear();
  }

  static Future<File?> resolveCachedFile(String rawUrl) async {
    final url = rawUrl.trim();
    if (url.isEmpty || kIsWeb) return null;

    final memHit = _memoryFileCache[url];
    if (memHit != null && await memHit.exists()) {
      return memHit;
    }

    final existingInFlight = _inFlightDownloads[url];
    if (existingInFlight != null) return existingInFlight;

    final future = _resolveOrDownload(url);
    _inFlightDownloads[url] = future;
    try {
      final file = await future;
      if (file != null) {
        _memoryFileCache[url] = file;
      }
      return file;
    } finally {
      if (identical(_inFlightDownloads[url], future)) {
        _inFlightDownloads.remove(url);
      }
    }
  }

  static Future<File?> _resolveOrDownload(String url) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final cacheDir = Directory('${tempDir.path}/invoicenaija_logo_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }

      final targetFile = File('${cacheDir.path}/${cacheFileNameForUrl(url)}');
      if (await targetFile.exists()) {
        final stat = await targetFile.stat();
        final isFresh = DateTime.now().difference(stat.modified) < _diskTtl;
        if (stat.size > 0 && isFresh) {
          return targetFile;
        }
      }

      final uri = Uri.tryParse(url);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        return null;
      }

      final httpClient = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await httpClient.getUrl(uri);
        final res = await req.close().timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) {
          await res.drain<void>();
          return (await targetFile.exists() && await targetFile.length() > 0)
              ? targetFile
              : null;
        }

        final chunks = <int>[];
        await for (final chunk in res) {
          if (chunks.length + chunk.length > _maxLogoBytes) {
            return null;
          }
          chunks.addAll(chunk);
        }
        if (chunks.isEmpty) return null;

        final tmpFile = File('${targetFile.path}.tmp');
        await tmpFile.writeAsBytes(chunks, flush: true);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tmpFile.rename(targetFile.path);

        unawaited(_pruneOldCacheFiles(cacheDir));
        return targetFile;
      } finally {
        httpClient.close(force: false);
      }
    } catch (_) {
      return null;
    }
  }

  static Future<void> _pruneOldCacheFiles(Directory cacheDir) async {
    try {
      final entries = await cacheDir
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      if (entries.length <= _maxCachedFiles) return;

      final withTime = <MapEntry<File, DateTime>>[];
      for (final file in entries) {
        final stat = await file.stat();
        withTime.add(MapEntry(file, stat.modified));
      }
      withTime.sort((a, b) => a.value.compareTo(b.value));

      final toRemove = withTime.length - _maxCachedFiles;
      for (int i = 0; i < toRemove; i++) {
        try {
          await withTime[i].key.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  @override
  State<CachedBusinessLogo> createState() => _CachedBusinessLogoState();
}

class _CachedBusinessLogoState extends State<CachedBusinessLogo> {
  File? _cachedFile;
  bool _resolved = false;

  @override
  void initState() {
    super.initState();
    _initResolve();
  }

  @override
  void didUpdateWidget(covariant CachedBusinessLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _initResolve();
    }
  }

  void _initResolve() {
    final trimmed = widget.url.trim();
    final syncHit = CachedBusinessLogo._memoryFileCache[trimmed];
    if (syncHit != null) {
      _cachedFile = syncHit;
      _resolved = true;
      return;
    }
    _cachedFile = null;
    _resolved = false;
    CachedBusinessLogo.resolveCachedFile(trimmed).then((file) {
      if (!mounted) return;
      if (widget.url.trim() != trimmed) return;
      setState(() {
        _cachedFile = file;
        _resolved = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_cachedFile != null) {
      child = Image.file(
        _cachedFile!,
        width: widget.width,
        height: widget.height,
        cacheWidth: CachedBusinessLogo._decodeCacheDimension,
        cacheHeight: CachedBusinessLogo._decodeCacheDimension,
        gaplessPlayback: true,
        fit: widget.fit,
        errorBuilder: (context, error, stackTrace) => widget.fallback,
      );
    } else if (kIsWeb) {
      child = Image.network(
        widget.url,
        width: widget.width,
        height: widget.height,
        cacheWidth: CachedBusinessLogo._decodeCacheDimension,
        cacheHeight: CachedBusinessLogo._decodeCacheDimension,
        gaplessPlayback: true,
        fit: widget.fit,
        errorBuilder: (context, error, stackTrace) => widget.fallback,
      );
    } else {
      // While first-time download resolves or if offline, display clean fallback immediately
      child = SizedBox(
        width: widget.width,
        height: widget.height,
        child: _resolved ? widget.fallback : widget.fallback,
      );
    }

    if (widget.borderRadius != null) {
      return ClipRRect(
        borderRadius: widget.borderRadius!,
        child: child,
      );
    }
    return child;
  }
}
