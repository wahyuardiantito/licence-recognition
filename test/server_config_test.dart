import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/app/server_config.dart';

void main() {
  test('healthUri appends to api base without duplicating path', () {
    expect(
      ServerConfig.healthUri('http://10.0.2.2:8080/api/v1').toString(),
      'http://10.0.2.2:8080/api/v1/health',
    );
  });

  test('healthUri handles trailing slash and bare host', () {
    expect(
      ServerConfig.healthUri('http://192.168.1.85:8080/api/v1/').toString(),
      'http://192.168.1.85:8080/api/v1/health',
    );
    expect(
      ServerConfig.healthUri('http://localhost:8080').toString(),
      'http://localhost:8080/health',
    );
  });
}