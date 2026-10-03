class DownloadableTileSource {
  final String id;
  final String name;
  final String urlTemplate;
  final String format; // 'png', 'jpg', 'webp'
  final String attribution;
  final int minZoom;
  final int maxZoom;
  final String? apiKey;
  final Map<String, String> headers;
  final bool isCustom;

  const DownloadableTileSource({
    required this.id,
    required this.name,
    required this.urlTemplate,
    this.format = 'jpg',
    this.attribution = 'Map data © Contributors',
    this.minZoom = 0,
    this.maxZoom = 19,
    this.apiKey,
    this.headers = const {
      'User-Agent':
          'DigiMapper/1.0 (Mobile GIS; +https://digimapper.app; contact: ageniwk01@gmail.com)',
    },
    this.isCustom = false,
  });

  /// Checks if this source template expects an API key.
  bool get requiresApiKey =>
      urlTemplate.contains('{key}') || urlTemplate.contains('{apiKey}');

  /// Returns true if the source is ready to be used (has required credentials if needed).
  bool get isConfigured {
    if (isCustom && urlTemplate.trim().isEmpty) return false;
    if (requiresApiKey && (apiKey == null || apiKey!.trim().isEmpty)) return false;
    return true;
  }

  /// Validates provider configuration, returning user-facing error message if invalid.
  String? validateConfiguration() {
    if (isCustom && urlTemplate.trim().isEmpty) {
      return 'URL Template untuk Custom Server GIS belum diisi.';
    }
    if (requiresApiKey && (apiKey == null || apiKey!.trim().isEmpty)) {
      return 'Provider memerlukan API key. Konfigurasi provider terlebih dahulu.';
    }
    return null;
  }

  /// Constructs the absolute HTTP request URL for a given tile coordinate (z, x, y).
  String getTileUrl(int z, int x, int y) {
    final validationError = validateConfiguration();
    if (validationError != null) {
      throw StateError('Cannot generate tile URL for "$name": $validationError');
    }

    String url = urlTemplate
        .replaceAll('{z}', z.toString())
        .replaceAll('{x}', x.toString())
        .replaceAll('{y}', y.toString());

    if (apiKey != null && apiKey!.isNotEmpty) {
      url = url.replaceAll('{key}', apiKey!).replaceAll('{apiKey}', apiKey!);
    }
    return url;
  }

  /// Resolves the URL template with the configured API key, or returns null if unconfigured.
  String? get resolvedUrlTemplate {
    if (isCustom && urlTemplate.trim().isEmpty) return null;
    if (requiresApiKey) {
      if (apiKey == null || apiKey!.trim().isEmpty) return null;
      return urlTemplate.replaceAll('{key}', apiKey!.trim()).replaceAll('{apiKey}', apiKey!.trim());
    }
    return urlTemplate;
  }

  DownloadableTileSource copyWith({
    String? id,
    String? name,
    String? urlTemplate,
    String? format,
    String? attribution,
    int? minZoom,
    int? maxZoom,
    String? apiKey,
    Map<String, String>? headers,
    bool? isCustom,
  }) {
    return DownloadableTileSource(
      id: id ?? this.id,
      name: name ?? this.name,
      urlTemplate: urlTemplate ?? this.urlTemplate,
      format: format ?? this.format,
      attribution: attribution ?? this.attribution,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      apiKey: apiKey ?? this.apiKey,
      headers: headers ?? this.headers,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  /// Preset approved raster sources
  static List<DownloadableTileSource> get defaultPresets => [
        const DownloadableTileSource(
          id: 'opentopomap',
          name: 'OpenTopoMap (Contours & Relief)',
          urlTemplate: 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png',
          format: 'png',
          attribution: 'Kartendaten: © OpenStreetMap-Mitwirkende, SRTM | Kartendarstellung: © OpenTopoMap (CC-BY-SA)',
          minZoom: 0,
          maxZoom: 17,
        ),
        const DownloadableTileSource(
          id: 'osm',
          name: 'OpenStreetMap Standard',
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          format: 'png',
          attribution: '© OpenStreetMap contributors',
          minZoom: 0,
          maxZoom: 19,
        ),
        const DownloadableTileSource(
          id: 'maptiler_satellite',
          name: 'MapTiler Satellite (Hybrid)',
          urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}',
          format: 'jpg',
          attribution: '© MapTiler © OpenStreetMap contributors',
          minZoom: 0,
          maxZoom: 19,
        ),
        const DownloadableTileSource(
          id: 'maptiler_osm',
          name: 'MapTiler OSM (Streets)',
          urlTemplate: 'https://api.maptiler.com/maps/openstreetmap/256/{z}/{x}/{y}.jpg?key={key}',
          format: 'jpg',
          attribution: '© MapTiler © OpenStreetMap contributors',
          minZoom: 0,
          maxZoom: 19,
        ),
        const DownloadableTileSource(
          id: 'maptiler_outdoor',
          name: 'MapTiler Topo / Outdoors',
          urlTemplate: 'https://api.maptiler.com/maps/outdoor-v2/{z}/{x}/{y}.png?key={key}',
          format: 'png',
          attribution: '© MapTiler © OpenStreetMap contributors',
          minZoom: 0,
          maxZoom: 19,
        ),
        const DownloadableTileSource(
          id: 'custom_xyz',
          name: 'Custom Server GIS (XYZ URL Template)',
          urlTemplate: '',
          format: 'png',
          attribution: 'Custom Server GIS',
          minZoom: 0,
          maxZoom: 22,
          isCustom: true,
        ),
      ];

  /// Finds an approved source by its ID, optionally injecting an API key.
  static DownloadableTileSource getSourceById(String id, {String? apiKey}) {
    final source = defaultPresets.firstWhere(
      (s) => s.id == id,
      orElse: () => defaultPresets.firstWhere((s) => s.id == 'osm', orElse: () => defaultPresets.first),
    );
    if (apiKey != null && apiKey.isNotEmpty) {
      return source.copyWith(apiKey: apiKey);
    }
    return source;
  }
}

class TileSourceConfig {
  /// Presets approved for offline bulk download (strictly excludes raw OSM to comply with OSM Tile Usage Policy)
  static List<DownloadableTileSource> get approvedSources =>
      DownloadableTileSource.defaultPresets.where((s) => s.id != 'osm').toList();

  /// Retrieves any supported source by ID with optional API key.
  static DownloadableTileSource getSource(String id, {String? apiKey}) =>
      DownloadableTileSource.getSourceById(id, apiKey: apiKey);
}

