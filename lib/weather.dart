import 'dart:convert';
import 'dart:io';

import 'words.dart';

enum Sky {
  clear('Clear', '晴朗', '晴朗'),
  sunny('Sunny', '天晴', '晴天'),
  mostlyClear('Mostly clear', '大致天晴', '大致晴朗'),
  partlyCloudy('Partly cloudy', '晴間多雲', '晴间多云'),
  cloudy('Cloudy', '多雲', '多云'),
  overcast('Overcast', '陰天', '阴天'),
  showers('Showers', '陣雨', '阵雨'),
  sunnyShowers('Sun and showers', '有陽光及陣雨', '有阳光及阵雨'),
  lightRain('Light rain', '小雨', '小雨'),
  rain('Rain', '下雨', '下雨'),
  heavyRain('Heavy rain', '大雨', '大雨'),
  storm('Thunderstorms', '雷雨', '雷雨'),
  ice('Freezing rain', '凍雨', '冻雨'),
  snow('Snow', '下雪', '下雪'),
  fog('Fog', '有霧', '有雾'),
  haze('Haze', '煙霞', '霾'),
  windy('Windy', '有風', '有风'),
  dry('Dry', '乾燥', '干燥'),
  humid('Humid', '潮濕', '潮湿'),
  hot('Hot', '炎熱', '炎热'),
  warm('Warm', '溫暖', '温暖'),
  cool('Cool', '清涼', '凉爽'),
  cold('Cold', '寒冷', '寒冷'),
  unknown('Conditions unavailable', '暫無天氣狀況', '暂无天气状况');

  const Sky(this.en, this.hk, this.cn);
  final String en, hk, cn;
  String label(Words w) => w.pick(en, hk, cn);
  bool get wet => switch (this) {
    showers ||
    sunnyShowers ||
    lightRain ||
    rain ||
    heavyRain ||
    storm ||
    ice => true,
    _ => false,
  };
  static Sky fromLocal(Object? code) => switch (code) {
    0 => clear,
    1 => mostlyClear,
    2 => partlyCloudy,
    3 => overcast,
    45 || 48 => fog,
    51 || 53 || 55 || 61 => lightRain,
    56 || 57 || 66 || 67 => ice,
    63 => rain,
    65 || 82 => heavyRain,
    71 || 73 || 75 || 77 || 85 || 86 => snow,
    80 || 81 => showers,
    95 || 96 || 97 || 99 => storm,
    _ => unknown,
  };
  static Sky fromHongKong(Object? code) => switch (code) {
    50 => sunny,
    51 => mostlyClear,
    52 => partlyCloudy,
    53 || 54 => sunnyShowers,
    60 || 76 => cloudy,
    61 => overcast,
    62 => lightRain,
    63 => rain,
    64 => heavyRain,
    65 => storm,
    70 || 71 || 72 || 73 || 74 || 75 => clear,
    77 => mostlyClear,
    80 => windy,
    81 => dry,
    82 => humid,
    83 || 84 => fog,
    85 => haze,
    90 => hot,
    91 => warm,
    92 => cool,
    93 => cold,
    _ => unknown,
  };
}

class WeatherReading {
  const WeatherReading({
    required this.temperature,
    required this.humidity,
    this.sky = Sky.unknown,
  });
  final num temperature, humidity;
  final Sky sky;
  String panel(Words w) => '${sky.label(w)} · $temperature °C · $humidity%';
  String speech(Words w) => w.pick(
    '${sky.label(w)}. $temperature degrees Celsius, with $humidity percent humidity.',
    '${sky.label(w)}，氣溫攝氏$temperature度，濕度百分之$humidity。',
    '${sky.label(w)}，气温摄氏$temperature度，湿度百分之$humidity。',
  );
}

WeatherReading parseWeather(Map data, {required bool local}) {
  Object? temp, humidity;
  Sky sky;
  if (local) {
    final current = data['current'] as Map;
    temp = current['temperature_2m'];
    humidity = current['relative_humidity_2m'];
    sky = Sky.fromLocal(current['weather_code']);
  } else {
    Object? station(String key) => (data[key]['data'] as List)
        .whereType<Map>()
        .firstWhere((row) => row['place'] == 'Hong Kong Observatory')['value'];
    temp = station('temperature');
    humidity = station('humidity');
    final icons = data['icon'];
    sky = Sky.fromHongKong(icons is List ? icons.firstOrNull : null);
  }
  if (temp is! num ||
      !temp.isFinite ||
      humidity is! num ||
      !humidity.isFinite ||
      humidity < 0 ||
      humidity > 100) {
    throw const FormatException('Invalid weather reading');
  }
  return WeatherReading(temperature: temp, humidity: humidity, sky: sky);
}

Future<WeatherReading> fetchWeather({List<double>? coordinates}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final url = coordinates != null
        ? Uri.https('api.open-meteo.com', '/v1/forecast', {
            'latitude': coordinates[0].toStringAsFixed(2),
            'longitude': coordinates[1].toStringAsFixed(2),
            'current': 'temperature_2m,relative_humidity_2m,weather_code',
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
    return parseWeather(data, local: coordinates != null);
  } finally {
    client.close(force: true);
  }
}
