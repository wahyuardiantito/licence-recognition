class AppConfig {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  static const gateId = String.fromEnvironment(
    'GATE_ID',
    defaultValue: 'GATE-DEMO-01',
  );
}
