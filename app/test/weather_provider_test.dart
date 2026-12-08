import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rule_engine/rule_engine.dart';

import 'package:donforget/features/weather/weather_provider.dart';

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this._responder);

  final Map<String, dynamic> Function(RequestOptions options) _responder;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = _responder(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

void main() {
  test('OpenMeteoWeatherProvider parses past_days + forecast_days & geocoding JSON', () async {
    final dio = Dio();
    dio.httpClientAdapter = _MockDioAdapter((opts) {
      if (opts.path.contains('/v1/search')) {
        return {
          'results': [
            {
              'name': 'Portland',
              'latitude': 45.52345,
              'longitude': -122.67621,
              'timezone': 'America/Los_Angeles',
              'admin1': 'Oregon',
              'country': 'United States',
            },
          ],
        };
      }
      return {
        'timezone': 'America/Los_Angeles',
        'utc_offset_seconds': -28800,
        'daily': {
          'time': ['2026-12-06', '2026-12-07'],
          'temperature_2m_min': [2.5, -0.5],
          'temperature_2m_max': [11.0, 8.0],
          'temperature_2m_mean': [6.5, 3.8],
          'precipitation_sum': [0.2, 4.6],
          'precipitation_probability_max': [15, 80],
          'wind_speed_10m_max': [12.0, 22.0],
          'wind_gusts_10m_max': [20.0, 38.0],
          'relative_humidity_2m_min': [55, 70],
          'relative_humidity_2m_max': [88, 95],
        },
        'hourly': {
          'time': ['2026-12-07T02:00'],
          'temperature_2m': [0.5],
          'precipitation': [0.0],
          'precipitation_probability': [10],
          'wind_speed_10m': [6.0],
          'wind_gusts_10m': [11.0],
          'relative_humidity_2m': [82],
        },
      };
    });

    final provider = OpenMeteoWeatherProvider(dio: dio);
    final places = await provider.searchPlaces('Portland');
    expect(places, hasLength(1));
    expect(places.first.hemisphere, Hemisphere.north);
    expect(places.first.displayLabel, 'Portland, Oregon, United States');

    final forecast = await provider.fetchForecast(
      roundedLatitude: 45.52,
      roundedLongitude: -122.68,
      ianaTimezone: 'America/Los_Angeles',
    );
    expect(forecast.dailyRecords, hasLength(2));
    expect(forecast.dailyRecords[1].tempMinC, -0.5);
    expect(forecast.dailyRecords[1].precipSumMm, 4.6);
    expect(forecast.hourlyRecords, hasLength(1));
    // 2026-12-07 02:00 PST (-8h) -> 2026-12-07 10:00 UTC.
    expect(forecast.hourlyRecords.first.timestampUtc, DateTime.utc(2026, 12, 7, 10, 0));
  });

  test('WeatherApiCommercialProvider parses commercial WeatherAPI JSON payload', () async {
    final dio = Dio();
    dio.httpClientAdapter = _MockDioAdapter((_) {
      return {
        'location': {'tz_id': 'America/Chicago'},
        'forecast': {
          'forecastday': [
            {
              'date': '2026-12-07',
              'day': {
                'mintemp_c': -1.2,
                'maxtemp_c': 7.4,
                'avgtemp_c': 3.1,
                'totalprecip_mm': 0.0,
                'daily_chance_of_rain': 5,
                'maxwind_kph': 19.5,
                'avghumidity': 68,
              },
              'hour': [
                {
                  'time_epoch': 1796630400,
                  'time': '2026-12-07 02:00',
                  'temp_c': -1.0,
                  'precip_mm': 0.0,
                  'chance_of_rain': 0,
                  'wind_kph': 8.0,
                  'gust_kph': 14.0,
                  'humidity': 75,
                },
              ],
            },
          ],
        },
      };
    });

    final provider = WeatherApiCommercialProvider(dio: dio, apiKey: 'test-key');
    final result = await provider.fetchForecast(
      roundedLatitude: 30.27,
      roundedLongitude: -97.74,
      ianaTimezone: 'America/Chicago',
    );
    expect(result.providerName, 'weatherapi');
    expect(result.ianaTimezone, 'America/Chicago');
    expect(result.dailyRecords.single.tempMinC, -1.2);
    expect(result.hourlyRecords.single.localHour, 2);
  });
}
