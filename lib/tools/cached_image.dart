import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/image_cache.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/url_utils.dart';

class CachedImage extends StatefulWidget {
  const CachedImage({
    super.key,
    required this.url,
    this.cacheKey,
    this.fit,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.filterQuality = FilterQuality.low,
    this.placeholder,
    this.error,
  });

  final String url;
  final String? cacheKey;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final double? width;
  final double? height;
  final FilterQuality filterQuality;
  final Widget? placeholder;
  final Widget? error;

  static final Set<String> _precached = <String>{};

  static void precache(BuildContext context, String url) {
    final normalized = normalizeImageUrl(url);
    if (normalized == null || normalized.isEmpty) return;
    if (!_precached.add(normalized)) return;
    if (kIsWeb) return;
    unawaited(_warm(normalized));
  }

  static Future<void> _warm(String url) async {
    try {
      final file = await AppImageCache.instance.getSingleFile(
        url,
        headers: imageRequestHeaders,
      );
      if (await looksLikeImageFile(file)) {
        _CachedImageState._fileMemoryCache[url] = file;
      }
    } catch (_) {}
  }

  static void clearMemoryCache() {
    _precached.clear();
    _CachedImageState._fileMemoryCache.clear();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    ProfileImageCache.instance.invalidate();
  }

  @override
  State<CachedImage> createState() => _CachedImageState();
}

class _CachedImageState extends State<CachedImage> {
  static final Map<String, File> _fileMemoryCache = <String, File>{};
  Map<String, String>? _headers;
  File? _localFile;
  bool _loading = true;
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadHeaders();
  }

  @override
  void didUpdateWidget(CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.cacheKey != widget.cacheKey) {
      _loadHeaders();
    }
  }

  String? get _storeKey {
    final key = widget.cacheKey;
    if (key != null && key.isNotEmpty) return normalizeImageUrl(key);
    return normalizeImageUrl(widget.url);
  }

  Future<void> _loadHeaders() async {
    final version = ++_loadVersion;
    final normalized = normalizeImageUrl(widget.url);
    if (normalized == null) {
      if (mounted) {
        setState(() {
          _headers = null;
          _localFile = null;
          _loading = false;
        });
      }
      return;
    }
    final key = _storeKey ?? normalized;
    setState(() {
      _headers = null;
      _localFile =
          _fileMemoryCache[key] ??
          ProfileImageCache.instance.getFromMemory(normalized);
      _loading = _localFile == null;
    });
    final uri = Uri.parse(normalized);
    try {
      final localFile = kIsWeb
          ? null
          : uri.host == 'connect.bracu.ac.bd'
          ? await ProfileImageCache.instance.getProfileImage(normalized)
          : (await AppImageCache.instance.getFileFromCache(key))?.file;
      if (localFile != null &&
          await localFile.exists() &&
          await looksLikeImageFile(localFile)) {
        _fileMemoryCache[key] = localFile;
        if (mounted && version == _loadVersion) {
          setState(() {
            _localFile = localFile;
            _loading = false;
          });
          return;
        }
      }
    } catch (_) {}
    final headers = await imageHeadersFor(uri);
    if (mounted && version == _loadVersion) {
      setState(() {
        _headers = headers;
        _localFile = null;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawUrl = widget.url.trim();
    if (rawUrl.isEmpty) {
      return widget.error ?? const SizedBox.shrink();
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final maxDim = (widget.width != null && widget.height != null)
        ? (widget.width! > widget.height! ? widget.width! : widget.height!)
        : (widget.width ?? widget.height);
    final cacheWidth = maxDim != null && maxDim > 0
        ? (maxDim * dpr).round()
        : (400 * dpr).round();

    if (_localFile != null) {
      return Image.file(
        _localFile!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: widget.filterQuality,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            _sized(widget.error ?? const SizedBox.shrink()),
      );
    }

    if (rawUrl.startsWith('data:image/')) {
      try {
        final commaIdx = rawUrl.indexOf(',');
        if (commaIdx != -1) {
          final data = rawUrl.substring(commaIdx + 1);
          final bytes = base64Decode(data);
          return Image.memory(
            bytes,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            alignment: widget.alignment,
            filterQuality: widget.filterQuality,
            cacheWidth: cacheWidth,
          );
        }
      } catch (_) {}
      return widget.error ?? const SizedBox.shrink();
    }

    final normalized = normalizeImageUrl(widget.url);
    if (normalized == null) {
      return widget.error ?? const SizedBox.shrink();
    }

    if (_loading) {
      return _sized(widget.placeholder ?? const SizedBox.shrink());
    }

    final storeKey = _storeKey ?? normalized;
    return CachedNetworkFileImage(
      imageUrl: normalized,
      cacheKey: storeKey,
      httpHeaders: _headers,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      filterQuality: widget.filterQuality,
      memCacheWidth: cacheWidth,
      placeholder: _sized(widget.placeholder ?? const SizedBox.shrink()),
      error: _sized(widget.error ?? const SizedBox.shrink()),
      onLoaded: (file) => _fileMemoryCache[storeKey] = file,
    );
  }

  Widget _sized(Widget child) {
    if (widget.width == null && widget.height == null) return child;
    return SizedBox(width: widget.width, height: widget.height, child: child);
  }
}

class CachedNetworkFileImage extends StatefulWidget {
  const CachedNetworkFileImage({
    super.key,
    required this.imageUrl,
    this.cacheKey,
    this.httpHeaders,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.low,
    this.memCacheWidth,
    this.placeholder,
    this.error,
    this.onLoaded,
  });

  final String imageUrl;
  final String? cacheKey;
  final Map<String, String>? httpHeaders;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final FilterQuality filterQuality;
  final int? memCacheWidth;
  final Widget? placeholder;
  final Widget? error;
  final ValueChanged<File>? onLoaded;

  @override
  State<CachedNetworkFileImage> createState() => _CachedNetworkFileImageState();
}

class _CachedNetworkFileImageState extends State<CachedNetworkFileImage> {
  File? _file;
  bool _failed = false;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CachedNetworkFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.cacheKey != widget.cacheKey ||
        !mapEquals(oldWidget.httpHeaders, widget.httpHeaders)) {
      _file = null;
      _failed = false;
      _load();
    }
  }

  Future<void> _load() async {
    if (kIsWeb) return;
    final version = ++_version;
    try {
      final file = await AppImageCache.instance.getSingleFile(
        widget.imageUrl,
        key: widget.cacheKey,
        headers: widget.httpHeaders ?? const <String, String>{},
      );
      if (!mounted || version != _version) return;
      widget.onLoaded?.call(file);
      setState(() => _file = file);
    } catch (_) {
      if (mounted && version == _version) setState(() => _failed = true);
    }
  }

  Widget _fadeIn(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (wasSynchronouslyLoaded) return child;
    return AnimatedOpacity(
      opacity: frame == null ? 0 : 1,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeIn,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = widget.placeholder ?? const SizedBox.shrink();
    final error = widget.error ?? const SizedBox.shrink();
    if (kIsWeb) {
      return Image.network(
        widget.imageUrl,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: widget.filterQuality,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        frameBuilder: (context, child, frame, sync) =>
            frame == null && !sync ? placeholder : child,
        errorBuilder: (context, _, _) => error,
      );
    }
    if (_failed) return error;
    final file = _file;
    if (file == null) return placeholder;
    return Image.file(
      file,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      filterQuality: widget.filterQuality,
      cacheWidth: widget.memCacheWidth,
      gaplessPlayback: true,
      frameBuilder: _fadeIn,
      errorBuilder: (context, _, _) => error,
    );
  }
}
