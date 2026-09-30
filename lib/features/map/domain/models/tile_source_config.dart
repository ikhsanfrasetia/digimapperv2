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
    this.headers = const {'User-Agent': 'DigiMapper/1.0 (Offline GIS)'},
    this.isCustom = false,
  });

  /// Constructs the absolute HTTP request URL for a given tile coordinate (z, x, y).
  String getTileUrl(int z, int x, int y) {
    String url = urlTemplate
        .replaceAll('{z}', z.toString())
        .replaceAll('{x}', x.toString())
        .replaceAll('{y}', y.toString());

    if (apiKey != null && apiKey!.isNotEmpty) {
      url = url.replaceAll('{key}', apiKey!).replaceAll('{apiKey}', apiKey!);
    }
    return url;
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
          id: 'maptiler_satellite',
          name: 'MapTiler Satellite (Hybrid)',
          urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}',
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
          id: 'opentopomap',
          name: 'OpenTopoMap (Contours & Relief)',
          urlTemplate: 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png',
          format: 'png',
          attribution: 'Map data: © OpenStreetMap contributors, SRTM | Map style: © OpenTopoMap (CC-BY-SA)',
          minZoom: 0,
          maxZoom: 17,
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
}

class TileSourceConfig {
  static List<DownloadableTileSource> get approvedSources => DownloadableTileSource.defaultPresets;
}

