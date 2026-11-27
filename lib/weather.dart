import 'dart:convert';
import 'dart:io';

/// The Observatory supplies Hong Kong readings; Open-Meteo serves approximate local coordinates.
Future<({num temperature, num humidity})> fetchWeather({
  List<double>? coordinates,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final url = coordinates != null
        ? Uri.https('api.open-meteo.com', '/v1/forecast', {
            'latitude': coordinates[0].toStringAsFixed(2),
            'longitude': coordinates[1].toStringAsFixed(2),
            'current': 'temperature_2m,relative_humidity_2m',
          })
        : Uri.https('data.weather.gov.hk', '/weatherAPI/opendata/weather.php', {
            'dataType': 'rhrread',
            'lang': 'en',
          });
    final request = await client.getUrl(url);
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw const HttpException('Weather unavailable');
    }
    final data = jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 10)),
    );
    if (coordinates != null) {
      final current = data['current'];
      return (
        temperature: current['temperature_2m'] as num,
        humidity: current['relative_humidity_2m'] as num,
      );
    }
    final station = (data['temperature']['data'] as List).firstWhere(
      (s) => s['place'] == 'Hong Kong Observatory',
    );
    final value = station['value'] as num;
    final humidity =
        (data['humidity']['data'] as List).firstWhere(
              (s) => s['place'] == 'Hong Kong Observatory',
            )['value']
            as num;
    return (temperature: value, humidity: humidity);
  } finally {
    client.close(force: true);
  }
}
