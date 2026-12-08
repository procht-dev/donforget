import 'package:dio/dio.dart';
import 'package:rule_engine/rule_engine.dart';

final class GeocodedPlace {
  const GeocodedPlace({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.ianaTimezone,
    this.region,
    this.country,
  });

  final String name;
  final double latitude;
  final double longitude;
  final String ianaTimezone;
  final String? region;
  final String? country;

  String get displayLabel {
    final parts = [
      name,
      if (region != null && region!.isNotEmpty) region!,
      if (country != null && country!.isNotEmpty) country!,
    ];
    return parts.join(', ');
  }

  Hemisphere get hemisphere =>
      latitude < 0 ? Hemisphere.south : Hemisphere.north;
}

final class WeatherFetchResult {
  const WeatherFetchResult({
    required this.providerName,
    required this.fetchedAtUtc,
    required this.ianaTimezone,
    required this.dailyRecords,
    required this.hourlyRecords,
  });

  final String providerName;
  final DateTime fetchedAtUtc;
  final String ianaTimezone;
  final List<DailyWeatherRecord> dailyRecords;
  final List<HourlyWeatherRecord> hourlyRecords;
}

/// Abstract port isolating the app from upstream weather vendors so prototype,
/// commercial API, and Phase 4 edge-proxy deployments swap in one file.
abstract interface class WeatherProvider {
  String get providerId;
  String get attributionText;

  Future<WeatherFetchResult> fetchForecast({
    required double roundedLatitude,
    required double roundedLongitude,
    required String ianaTimezone,
  });

  Future<List<GeocodedPlace>> searchPlaces(String query);
}

/// Configurable Open-Meteo adapter supporting:
/// - `https://api.open-meteo.com` (dev / non-commercial prototyping)
/// - `https://customer-api.open-meteo.com` (Open-Meteo Commercial Plan w/ API key)
/// - Phase 4 Edge Grid Caching Proxy URL (keyless on mobile client)
final class OpenMeteoWeatherProvider implements WeatherProvider {
  OpenMeteoWeatherProvider({
    Dio? dio,
    this.forecastBaseUrl = const String.fromEnvironment(
      'WEATHER_PROXY_BASE_URL',
      defaultValue: 'https://api.open-meteo.com',
    ),
    this.geocodingBaseUrl = 'https://geocoding-api.open-meteo.com',
    this.apiKey = const String.fromEnvironment('OPEN_METEO_API_KEY'),
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
                headers: const {'Accept-Encoding': 'gzip'},
              ),
            );

  final Dio _dio;
  final String forecastBaseUrl;
  final String geocodingBaseUrl;
  final String apiKey;

  @override
  String get providerId =>
      apiKey.isNotEmpty ? 'open_meteo_commercial' : 'open_meteo';

  @override
  String get attributionText => 'Weather data by Open-Meteo';

  @override
  Future<WeatherFetchResult> fetchForecast({
    required double roundedLatitude,
    required double roundedLongitude,
    required String ianaTimezone,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$forecastBaseUrl/v1/forecast',
      queryParameters: {
        'latitude': roundedLatitude.toStringAsFixed(2),
        'longitude': roundedLongitude.toStringAsFixed(2),
        'timezone': ianaTimezone.isEmpty ? 'auto' : ianaTimezone,
        'past_days': 14,
        'forecast_days': 7,
        'daily': [
          'temperature_2m_min',
          'temperature_2m_max',
          'temperature_2m_mean',
          'precipitation_sum',
          'precipitation_probability_max',
          'wind_speed_10m_max',
          'wind_gusts_10m_max',
          'relative_humidity_2m_min',
          'relative_humidity_2m_max',
        ].join(','),
        'hourly': [
          'temperature_2m',
          'precipitation',
          'precipitation_probability',
          'wind_speed_10m',
          'wind_gusts_10m',
          'relative_humidity_2m',
        ].join(','),
        if (apiKey.isNotEmpty) 'apikey': apiKey,
      },
    );

    final data = response.data;
    if (data == null) {
      throw const FormatException('Empty weather response');
    }

    final resolvedTz = (data['timezone'] as String?) ?? ianaTimezone;
    final nowUtc = DateTime.now().toUtc();
    final todayIso = CalendarDate(nowUtc.year, nowUtc.month, nowUtc.day);

    final dailyMap = data['daily'] as Map<String, dynamic>? ?? const {};
    final dailyDates =
        (dailyMap['time'] as List<dynamic>? ?? const []).cast<String>();
    final tempMin =
        (dailyMap['temperature_2m_min'] as List<dynamic>? ?? const []);
    final tempMax =
        (dailyMap['temperature_2m_max'] as List<dynamic>? ?? const []);
    final tempMean =
        (dailyMap['temperature_2m_mean'] as List<dynamic>? ?? const []);
    final precipSum =
        (dailyMap['precipitation_sum'] as List<dynamic>? ?? const []);
    final precipProb = (dailyMap['precipitation_probability_max']
            as List<dynamic>? ??
        const []);
    final windMax =
        (dailyMap['wind_speed_10m_max'] as List<dynamic>? ?? const []);
    final gustMax =
        (dailyMap['wind_gusts_10m_max'] as List<dynamic>? ?? const []);
    final humMin =
        (dailyMap['relative_humidity_2m_min'] as List<dynamic>? ?? const []);
    final humMax =
        (dailyMap['relative_humidity_2m_max'] as List<dynamic>? ?? const []);

    final dailyRecords = <DailyWeatherRecord>[];
    for (var i = 0; i < dailyDates.length; i++) {
      final date = CalendarDate.parse(dailyDates[i]);
      final minVal = _numAt(tempMin, i, 0.0);
      final maxVal = _numAt(tempMax, i, minVal);
      final avgVal = _numAt(tempMean, i, (minVal + maxVal) / 2);
      dailyRecords.add(
        DailyWeatherRecord(
          localDate: date,
          isForecast: date >= todayIso,
          tempMinC: minVal,
          tempMaxC: maxVal,
          tempAvgC: avgVal,
          precipSumMm: _numAt(precipSum, i, 0.0),
          precipProbMaxPct: _intAt(precipProb, i, 0),
          windSpeedMaxKmh: _numAt(windMax, i, 0.0),
          windGustMaxKmh: _numAt(gustMax, i, 0.0),
          humidityMinPct: _intAt(humMin, i, 50),
          humidityMaxPct: _intAt(humMax, i, 80),
        ),
      );
    }

    final hourlyMap = data['hourly'] as Map<String, dynamic>? ?? const {};
    final hourlyTimes =
        (hourlyMap['time'] as List<dynamic>? ?? const []).cast<String>();
    final hTemp = (hourlyMap['temperature_2m'] as List<dynamic>? ?? const []);
    final hPrecip = (hourlyMap['precipitation'] as List<dynamic>? ?? const []);
    final hProb =
        (hourlyMap['precipitation_probability'] as List<dynamic>? ?? const []);
    final hWind = (hourlyMap['wind_speed_10m'] as List<dynamic>? ?? const []);
    final hGust = (hourlyMap['wind_gusts_10m'] as List<dynamic>? ?? const []);
    final hHum =
        (hourlyMap['relative_humidity_2m'] as List<dynamic>? ?? const []);
    final utcOffsetSeconds =
        (data['utc_offset_seconds'] as num?)?.toInt() ?? 0;

    final hourlyRecords = <HourlyWeatherRecord>[];
    for (var i = 0; i < hourlyTimes.length; i++) {
      // Open-Meteo returns local timestamps `YYYY-MM-DDTHH:MM` matching
      // `utc_offset_seconds` when timezone is specified.
      final parsedWall = DateTime.parse('${hourlyTimes[i]}Z');
      final utcInstant =
          parsedWall.subtract(Duration(seconds: utcOffsetSeconds));
      hourlyRecords.add(
        HourlyWeatherRecord(
          timestampUtc: utcInstant,
          localDate: CalendarDate(
            parsedWall.year,
            parsedWall.month,
            parsedWall.day,
          ),
          localHour: parsedWall.hour,
          isForecast: utcInstant.isAfter(nowUtc),
          tempC: _numAt(hTemp, i, 0.0),
          precipMm: _numAt(hPrecip, i, 0.0),
          precipProbPct: _intAt(hProb, i, 0),
          windSpeedKmh: _numAt(hWind, i, 0.0),
          windGustKmh: _numAt(hGust, i, 0.0),
          humidityPct: _intAt(hHum, i, 60),
        ),
      );
    }

    return WeatherFetchResult(
      providerName: providerId,
      fetchedAtUtc: nowUtc,
      ianaTimezone: resolvedTz,
      dailyRecords: dailyRecords,
      hourlyRecords: hourlyRecords,
    );
  }

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];
    final response = await _dio.get<Map<String, dynamic>>(
      '$geocodingBaseUrl/v1/search',
      queryParameters: {
        'name': trimmed,
        'count': 8,
        'language': 'en',
        'format': 'json',
      },
    );
    final results =
        (response.data?['results'] as List<dynamic>? ?? const []);
    return [
      for (final raw in results)
        if (raw is Map<String, dynamic>)
          GeocodedPlace(
            name: raw['name'] as String? ?? trimmed,
            latitude: (raw['latitude'] as num).toDouble(),
            longitude: (raw['longitude'] as num).toDouble(),
            ianaTimezone: raw['timezone'] as String? ?? 'UTC',
            region: raw['admin1'] as String?,
            country: raw['country'] as String?,
          ),
    ];
  }

  double _numAt(List<dynamic> list, int index, double fallback) {
    if (index >= list.length || list[index] == null) return fallback;
    return (list[index] as num).toDouble();
  }

  int _intAt(List<dynamic> list, int index, int fallback) {
    if (index >= list.length || list[index] == null) return fallback;
    return (list[index] as num).round();
  }
}

/// WeatherAPI.com commercial-permitted adapter (`100k calls/mo` free tier,
/// `$7/mo` Starter). Useful for commercial prototype launches when an API key
/// or backend proxy supplies `WEATHERAPI_KEY`.
final class WeatherApiCommercialProvider implements WeatherProvider {
  WeatherApiCommercialProvider({
    Dio? dio,
    this.baseUrl = const String.fromEnvironment(
      'WEATHER_PROXY_BASE_URL',
      defaultValue: 'https://api.weatherapi.com',
    ),
    this.apiKey = const String.fromEnvironment('WEATHERAPI_KEY'),
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
              ),
            );

  final Dio _dio;
  final String baseUrl;
  final String apiKey;

  @override
  String get providerId => 'weatherapi';

  @override
  String get attributionText => 'Powered by WeatherAPI.com';

  @override
  Future<WeatherFetchResult> fetchForecast({
    required double roundedLatitude,
    required double roundedLongitude,
    required String ianaTimezone,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/v1/forecast.json',
      queryParameters: {
        if (apiKey.isNotEmpty) 'key': apiKey,
        'q': '${roundedLatitude.toStringAsFixed(2)},${roundedLongitude.toStringAsFixed(2)}',
        'days': 7,
        'aqi': 'no',
        'alerts': 'no',
      },
    );

    final data = response.data;
    if (data == null) throw const FormatException('Empty WeatherAPI response');
    final location = data['location'] as Map<String, dynamic>? ?? const {};
    final resolvedTz = (location['tz_id'] as String?) ?? ianaTimezone;
    final forecast = data['forecast'] as Map<String, dynamic>? ?? const {};
    final days = (forecast['forecastday'] as List<dynamic>? ?? const []);
    final nowUtc = DateTime.now().toUtc();
    final todayIso = CalendarDate(nowUtc.year, nowUtc.month, nowUtc.day);

    final dailyRecords = <DailyWeatherRecord>[];
    final hourlyRecords = <HourlyWeatherRecord>[];

    for (final rawDay in days) {
      if (rawDay is! Map<String, dynamic>) continue;
      final dateStr = rawDay['date'] as String?;
      if (dateStr == null) continue;
      final calDate = CalendarDate.parse(dateStr);
      final dayObj = rawDay['day'] as Map<String, dynamic>? ?? const {};
      final avghumidity = (dayObj['avghumidity'] as num?)?.round() ?? 60;

      dailyRecords.add(
        DailyWeatherRecord(
          localDate: calDate,
          isForecast: calDate >= todayIso,
          tempMinC: (dayObj['mintemp_c'] as num?)?.toDouble() ?? 0.0,
          tempMaxC: (dayObj['maxtemp_c'] as num?)?.toDouble() ?? 0.0,
          tempAvgC: (dayObj['avgtemp_c'] as num?)?.toDouble() ?? 0.0,
          precipSumMm: (dayObj['totalprecip_mm'] as num?)?.toDouble() ?? 0.0,
          precipProbMaxPct:
              (dayObj['daily_chance_of_rain'] as num?)?.round() ?? 0,
          windSpeedMaxKmh: (dayObj['maxwind_kph'] as num?)?.toDouble() ?? 0.0,
          windGustMaxKmh: (dayObj['maxwind_kph'] as num?)?.toDouble() ?? 0.0,
          humidityMinPct: avghumidity,
          humidityMaxPct: avghumidity,
        ),
      );

      final hours = (rawDay['hour'] as List<dynamic>? ?? const []);
      for (final rawHour in hours) {
        if (rawHour is! Map<String, dynamic>) continue;
        final epochSec = (rawHour['time_epoch'] as num?)?.toInt();
        final timeStr = rawHour['time'] as String?;
        if (epochSec == null || timeStr == null) continue;
        final utcInstant =
            DateTime.fromMillisecondsSinceEpoch(epochSec * 1000, isUtc: true);
        final hourNum = int.tryParse(timeStr.split(' ').last.split(':').first) ??
            utcInstant.hour;
        hourlyRecords.add(
          HourlyWeatherRecord(
            timestampUtc: utcInstant,
            localDate: calDate,
            localHour: hourNum,
            isForecast: utcInstant.isAfter(nowUtc),
            tempC: (rawHour['temp_c'] as num?)?.toDouble() ?? 0.0,
            precipMm: (rawHour['precip_mm'] as num?)?.toDouble() ?? 0.0,
            precipProbPct:
                (rawHour['chance_of_rain'] as num?)?.round() ?? 0,
            windSpeedKmh: (rawHour['wind_kph'] as num?)?.toDouble() ?? 0.0,
            windGustKmh: (rawHour['gust_kph'] as num?)?.toDouble() ?? 0.0,
            humidityPct: (rawHour['humidity'] as num?)?.round() ?? 60,
          ),
        );
      }
    }

    return WeatherFetchResult(
      providerName: providerId,
      fetchedAtUtc: nowUtc,
      ianaTimezone: resolvedTz,
      dailyRecords: dailyRecords,
      hourlyRecords: hourlyRecords,
    );
  }

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];
    final response = await _dio.get<List<dynamic>>(
      '$baseUrl/v1/search.json',
      queryParameters: {
        if (apiKey.isNotEmpty) 'key': apiKey,
        'q': trimmed,
      },
    );
    final list = response.data ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, dynamic>)
          GeocodedPlace(
            name: raw['name'] as String? ?? trimmed,
            latitude: (raw['lat'] as num).toDouble(),
            longitude: (raw['lon'] as num).toDouble(),
            ianaTimezone: 'UTC',
            region: raw['region'] as String?,
            country: raw['country'] as String?,
          ),
    ];
  }
}
