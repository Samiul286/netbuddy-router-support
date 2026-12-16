import 'package:dio/dio.dart';

import '../core/config/app_config.dart';
import '../core/errors/app_error.dart';
import '../models/support_session.dart';

class ApiService {
  ApiService({
    String? baseUrl,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: AppConfig.normalizeApiBaseUrl(
                  baseUrl ?? AppConfig.defaultApiBaseUrl,
                ),
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                sendTimeout: const Duration(seconds: 12),
                headers: const {'Content-Type': 'application/json'},
              ),
            );

  final Dio _dio;

  String get baseUrl => _dio.options.baseUrl;

  void updateBaseUrl(String newBaseUrl) {
    _dio.options.baseUrl = AppConfig.normalizeApiBaseUrl(newBaseUrl);
  }

  Future<Map<String, dynamic>> checkHealth() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/health');
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<RedeemResponse> redeemCode({
    required String code,
    String? deviceId,
  }) async {
    try {
      final cleanDevice = deviceId?.trim();
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/app/redeem',
        data: <String, dynamic>{
          'code': code.trim(),
          if (cleanDevice != null && cleanDevice.isNotEmpty)
            'deviceId': cleanDevice,
        },
      );
      return RedeemResponse.fromJson(
        response.data ?? const <String, dynamic>{},
      );
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<ConsentResponse> submitConsent({
    required String appToken,
    required String gatewayIp,
    String? deviceId,
  }) async {
    try {
      final cleanDevice = deviceId?.trim();
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/app/consent',
        data: <String, dynamic>{
          'consent': true,
          'gatewayIp': gatewayIp.trim(),
          if (cleanDevice != null && cleanDevice.isNotEmpty)
            'deviceId': cleanDevice,
        },
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $appToken',
          },
        ),
      );
      return ConsentResponse.fromJson(
        response.data ?? const <String, dynamic>{},
      );
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<void> endSession({required String appToken}) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/api/app/end',
        data: const <String, dynamic>{},
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $appToken',
          },
        ),
      );
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> getSessionStatus({
    required String appToken,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/app/session',
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $appToken',
          },
        ),
      );
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  AppException _handleDioError(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return const AppException(
        'Request to NetBuddy server timed out.',
        kind: SupportErrorKind.connectionLost,
        recoveryAction: 'Verify your internet connection and tap Retry.',
      );
    }
    if (error.type == DioExceptionType.connectionError) {
      return const AppException(
        'Cannot reach the NetBuddy support server.',
        kind: SupportErrorKind.internetUnavailable,
        recoveryAction: 'Check your Wi-Fi internet access and try again.',
      );
    }

    final statusCode = error.response?.statusCode;
    String? serverMessage;
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      serverMessage = data['error'] as String?;
    }
    return mapBackendError(statusCode, serverMessage);
  }
}
