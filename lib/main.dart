import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Weather Canvas',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0C1220),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C8CFF),
          brightness: Brightness.dark,
        ),
        textTheme: Theme.of(context).textTheme.apply(
          fontFamily: 'Inter',
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
      ),
      home: const WeatherDashboard(),
    );
  }
}

class CoordinatePair {
  const CoordinatePair({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class WeatherSnapshot {
  WeatherSnapshot({
    required this.index,
    required this.latitude,
    required this.longitude,
    required this.temperature,
    required this.windSpeed,
    required this.weatherCode,
    required this.fetchedAt,
    required this.requestUrl,
  });

  final String index;
  final double latitude;
  final double longitude;
  final double temperature;
  final double windSpeed;
  final int weatherCode;
  final DateTime fetchedAt;
  final String requestUrl;

  Map<String, dynamic> toJson() => {
    'index': index,
    'latitude': latitude,
    'longitude': longitude,
    'temperature': temperature,
    'windSpeed': windSpeed,
    'weatherCode': weatherCode,
    'fetchedAt': fetchedAt.toIso8601String(),
    'requestUrl': requestUrl,
  };

  static WeatherSnapshot? fromJson(String source) {
    try {
      final Map<String, dynamic> json =
          jsonDecode(source) as Map<String, dynamic>;
      return WeatherSnapshot(
        index: json['index'] as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        temperature: (json['temperature'] as num).toDouble(),
        windSpeed: (json['windSpeed'] as num).toDouble(),
        weatherCode: (json['weatherCode'] as num).toInt(),
        fetchedAt: DateTime.parse(json['fetchedAt'] as String),
        requestUrl: json['requestUrl'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

class WeatherDashboard extends StatefulWidget {
  const WeatherDashboard({super.key});

  @override
  State<WeatherDashboard> createState() => _WeatherDashboardState();
}

class _WeatherDashboardState extends State<WeatherDashboard> {
  static const String _cacheKey = 'weather_cache_snapshot';
  final TextEditingController _indexController = TextEditingController(
    text: '194174B',
  );
  CoordinatePair? _currentCoords;
  WeatherSnapshot? _snapshot;
  bool _loading = false;
  bool _usingCache = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _currentCoords = _deriveCoordinates(_indexController.text);
    _indexController.addListener(_handleIndexChanged);
    _loadCachedSnapshot();
  }

  @override
  void dispose() {
    _indexController
      ..removeListener(_handleIndexChanged)
      ..dispose();
    super.dispose();
  }

  void _handleIndexChanged() {
    setState(() {
      _currentCoords = _deriveCoordinates(_indexController.text);
    });
  }

  Future<void> _loadCachedSnapshot() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? cached = prefs.getString(_cacheKey);
    if (cached == null) return;
    final WeatherSnapshot? snapshot = WeatherSnapshot.fromJson(cached);
    if (snapshot == null || !mounted) return;
    setState(() {
      _snapshot = snapshot;
      _usingCache = true;
    });
  }

  Future<void> _persistSnapshot(WeatherSnapshot snapshot) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(snapshot.toJson()));
  }

  CoordinatePair? _deriveCoordinates(String rawIndex) {
    final String digits = rawIndex.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 4) return null;
    final int firstTwo = int.parse(digits.substring(0, 2));
    final int nextTwo = int.parse(digits.substring(2, 4));
    final double latitude = 5 + firstTwo / 10.0;
    final double longitude = 79 + nextTwo / 10.0;
    return CoordinatePair(latitude: latitude, longitude: longitude);
  }

  Future<void> _fetchWeather() async {
    final CoordinatePair? coords = _currentCoords;
    if (coords == null) {
      setState(() {
        _errorMessage =
            'Enter at least four digits in the index to compute coordinates.';
      });
      return;
    }
    final String index = _indexController.text.trim();
    final Uri url = Uri.parse(
      'https://api.open-meteo.com/v1/forecast'
      '?latitude=${coords.latitude.toStringAsFixed(2)}'
      '&longitude=${coords.longitude.toStringAsFixed(2)}'
      '&current_weather=true',
    );

    setState(() {
      _loading = true;
      _errorMessage = null;
      _usingCache = false;
    });

    try {
      final http.Response response = await http
          .get(url)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('Server responded with ${response.statusCode}');
      }
      final Map<String, dynamic> payload =
          jsonDecode(response.body) as Map<String, dynamic>;
      final Map<String, dynamic>? current =
          payload['current_weather'] as Map<String, dynamic>?;
      if (current == null) {
        throw Exception('Missing current weather data');
      }

      final WeatherSnapshot snapshot = WeatherSnapshot(
        index: index,
        latitude: coords.latitude,
        longitude: coords.longitude,
        temperature: (current['temperature'] as num).toDouble(),
        windSpeed: (current['windspeed'] as num).toDouble(),
        weatherCode: (current['weathercode'] as num).toInt(),
        fetchedAt: DateTime.now(),
        requestUrl: url.toString(),
      );

      await _persistSnapshot(snapshot);

      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _usingCache = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _snapshot == null
            ? 'Unable to reach the weather service. Please try again.'
            : 'Unable to fetch latest weather. Showing the last saved result.';
        _usingCache = _snapshot != null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WeatherSnapshot? snapshot = _snapshot;
    final CoordinatePair? coords = _currentCoords;
    final String? weatherLabel = snapshot != null
        ? _describeWeather(snapshot.weatherCode)
        : null;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Stack(
        children: [
          const _BackgroundHalo(),
          SafeArea(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  floating: true,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  titleSpacing: 16,
                  title: Row(
                    children: [
                      Container(
                        height: 42,
                        width: 42,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.08),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: const Icon(Icons.cloud_outlined),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Weather Canvas',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Built for your student index',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  actions: [
                    if (_usingCache)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: _AccentPill(
                          icon: Icons.history,
                          label: 'Showing cached data',
                          tint: theme.colorScheme.secondary,
                        ),
                      ),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _HeroPanel(
                          snapshot: snapshot,
                          weatherLabel: weatherLabel,
                          loading: _loading,
                        ),
                        const SizedBox(height: 16),
                        _GlassCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Index to coordinates',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Type your student index to generate a custom forecast grid. We never store the index—only the derived coordinates stay on device.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: _indexController,
                                textInputAction: TextInputAction.done,
                                decoration: InputDecoration(
                                  labelText: 'Student index',
                                  prefixIcon: const Icon(Icons.badge_outlined),
                                  filled: true,
                                  fillColor: Colors.white.withOpacity(0.05),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                      color: Colors.white.withOpacity(0.12),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                      color: theme.colorScheme.primary,
                                      width: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  _MiniInfo(
                                    label: 'Latitude',
                                    value: coords != null
                                        ? coords.latitude.toStringAsFixed(2)
                                        : '--',
                                  ),
                                  const SizedBox(width: 12),
                                  _MiniInfo(
                                    label: 'Longitude',
                                    value: coords != null
                                        ? coords.longitude.toStringAsFixed(2)
                                        : '--',
                                  ),
                                  const Spacer(),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor:
                                          theme.colorScheme.primary,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: _loading ? null : _fetchWeather,
                                    icon: _loading
                                        ? SizedBox(
                                            height: 16,
                                            width: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color:
                                                  theme.colorScheme.onPrimary,
                                            ),
                                          )
                                        : const Icon(Icons.cloud_sync),
                                    label: Text(
                                      _loading ? 'Fetching' : 'Get forecast',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_errorMessage != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  _errorMessage!,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _MetricsRail(
                          snapshot: snapshot,
                          weatherLabel: weatherLabel,
                        ),
                        const SizedBox(height: 16),
                        _GlassCard(
                          child: _RequestDetails(
                            snapshot: snapshot,
                            formatTimestamp: _formatTimestamp,
                          ),
                        ),
                        const SizedBox(height: 28),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime time) {
    final DateTime local = time.toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}:${twoDigits(local.second)}';
  }

  String _describeWeather(int code) {
    switch (code) {
      case 0:
        return 'Clear sky';
      case 1:
      case 2:
        return 'Mostly clear';
      case 3:
        return 'Overcast';
      case 45:
      case 48:
        return 'Foggy';
      case 51:
      case 53:
      case 55:
        return 'Drizzle';
      case 61:
      case 63:
      case 65:
        return 'Rainy';
      case 71:
      case 73:
      case 75:
        return 'Snowy';
      case 80:
      case 81:
      case 82:
        return 'Rain showers';
      case 95:
      case 96:
      case 99:
        return 'Thunderstorm';
      default:
        return 'Code $code';
    }
  }
}

class _BackgroundHalo extends StatelessWidget {
  const _BackgroundHalo();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -120,
            left: -40,
            child: _glow(const Color(0xFF6C63FF), 260),
          ),
          Positioned(
            bottom: -80,
            right: -40,
            child: _glow(const Color(0xFF46C2FF), 220),
          ),
        ],
      ),
    );
  }

  Widget _glow(Color color, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withOpacity(0.35), color.withOpacity(0.04)],
        ),
      ),
    );
  }
}

class _HeroPanel extends StatelessWidget {
  const _HeroPanel({
    required this.snapshot,
    required this.weatherLabel,
    required this.loading,
  });

  final WeatherSnapshot? snapshot;
  final String? weatherLabel;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String headline = snapshot != null
        ? '${snapshot!.temperature.toStringAsFixed(1)}°'
        : '--°';

    return _GlassCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.08),
            ),
            child: const Icon(Icons.bolt, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Personalized snapshot',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  headline,
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  weatherLabel ?? 'Run a fetch to get your sky status',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _AccentPill(
                icon: Icons.pin_drop_outlined,
                label: snapshot != null
                    ? '${snapshot!.latitude.toStringAsFixed(2)}, ${snapshot!.longitude.toStringAsFixed(2)}'
                    : 'Coordinates pending',
                tint: theme.colorScheme.secondary,
              ),
              const SizedBox(height: 8),
              _AccentPill(
                icon: loading ? Icons.hourglass_empty : Icons.check_circle,
                label: loading ? 'Syncing...' : 'Ready',
                tint: loading
                    ? theme.colorScheme.surfaceBright
                    : theme.colorScheme.primary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.04),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _MiniInfo extends StatelessWidget {
  const _MiniInfo({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricsRail extends StatelessWidget {
  const _MetricsRail({required this.snapshot, required this.weatherLabel});

  final WeatherSnapshot? snapshot;
  final String? weatherLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (snapshot == null) {
      return _GlassCard(
        child: Row(
          children: [
            const Icon(Icons.dashboard_customize_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'When you fetch data, we will lay out the essentials here: temperature, wind, sky condition, and your derived coordinates.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _MetricTile(
          icon: Icons.thermostat,
          label: 'Temperature',
          value: '${snapshot!.temperature.toStringAsFixed(1)} °C',
          gradient: const [Color(0xFF6C63FF), Color(0xFF7DD0FF)],
        ),
        _MetricTile(
          icon: Icons.air,
          label: 'Wind speed',
          value: '${snapshot!.windSpeed.toStringAsFixed(1)} km/h',
          gradient: const [Color(0xFF36D1DC), Color(0xFF5B86E5)],
        ),
        _MetricTile(
          icon: Icons.cloud_outlined,
          label: 'Sky status',
          value: weatherLabel ?? '—',
          gradient: const [Color(0xFFFFAA85), Color(0xFFB3315F)],
        ),
        _MetricTile(
          icon: Icons.place_outlined,
          label: 'Coordinates',
          value:
              '${snapshot!.latitude.toStringAsFixed(2)}, ${snapshot!.longitude.toStringAsFixed(2)}',
          gradient: const [Color(0xFF43C6AC), Color(0xFF191654)],
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.gradient,
  });

  final IconData icon;
  final String label;
  final String value;
  final List<Color> gradient;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 170,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: gradient.last.withOpacity(0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 28),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestDetails extends StatelessWidget {
  const _RequestDetails({
    required this.snapshot,
    required this.formatTimestamp,
  });

  final WeatherSnapshot? snapshot;
  final String Function(DateTime) formatTimestamp;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (snapshot == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Requests timeline',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Once you fetch a forecast we will show the exact API call, derived coordinates, and the moment it was captured - so you always know what you are seeing.',
            style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.timeline, size: 22),
            const SizedBox(width: 8),
            Text(
              'Latest pull',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _MetaRow(label: 'Student index', value: snapshot!.index),
        _MetaRow(
          label: 'Captured at',
          value: formatTimestamp(snapshot!.fetchedAt),
        ),
        _MetaRow(
          label: 'Coordinates',
          value:
              '${snapshot!.latitude.toStringAsFixed(2)}, ${snapshot!.longitude.toStringAsFixed(2)}',
        ),
        const SizedBox(height: 8),
        Text(
          snapshot!.requestUrl,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white70,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: Colors.white70,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccentPill extends StatelessWidget {
  const _AccentPill({
    required this.icon,
    required this.label,
    required this.tint,
  });

  final IconData icon;
  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tint.withOpacity(0.18),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: tint.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
