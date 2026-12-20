import 'package:dio/dio.dart';

import '../models/index.dart';

class ApiException implements Exception {
  final String message;
  final String code;
  final int? statusCode;
  final Map<String, dynamic>? details;

  const ApiException({
    required this.message,
    required this.code,
    this.statusCode,
    this.details,
  });

  factory ApiException.fromResponse(Map<String, dynamic> json, int? statusCode) {
    return ApiException(
      message: json['error'] as String? ?? 'Request failed',
      code: json['code'] as String? ?? 'UNKNOWN',
      statusCode: statusCode,
      details: json['details'] as Map<String, dynamic>?,
    );
  }

  factory ApiException.network(String message) {
    return ApiException(message: message, code: 'NETWORK_ERROR');
  }

  @override
  String toString() => '$code: $message';
}

// Auth and token refresh are delegated to callbacks supplied by the app so this
// class stays free of Riverpod and storage concerns.
class ApiClient {
  ApiClient({
    required this._getBaseUrl,
    required this._getAccessToken,
    required this._onUnauthorized,
  }) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.baseUrl = _getBaseUrl();
          final token = _getAccessToken();
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: _onError,
      ),
    );
  }

  final String Function() _getBaseUrl;
  final String? Function() _getAccessToken;
  final Future<bool> Function() _onUnauthorized;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  Future<void> _onError(DioException err, ErrorInterceptorHandler handler) async {
    final status = err.response?.statusCode;
    final shouldRetry =
        status == 401 &&
        err.requestOptions.extra['_retried'] != true &&
        err.requestOptions.extra['_noAuthRetry'] != true;
    if (shouldRetry) {
      err.requestOptions.extra['_retried'] = true;
      final refreshed = await _onUnauthorized();
      if (refreshed) {
        try {
          final response = await _retry(err.requestOptions);
          return handler.resolve(response);
        } catch (e) {
          // Fall through to failure handling below.
        }
      }
    }

    if (err.response != null) {
      ApiError? apiError;
      try {
        apiError = ApiError.fromJson(err.response!.data as Map<String, dynamic>);
      } catch (_) {
        apiError = null;
      }
      return handler.reject(
        DioException(
          requestOptions: err.requestOptions,
          response: err.response,
          error: apiError != null
              ? ApiException(
                  message: apiError.error,
                  code: apiError.code,
                  statusCode: status,
                  details: apiError.details,
                )
              : ApiException(
                  message: err.message ?? 'Request failed',
                  code: 'HTTP_$status',
                  statusCode: status,
                ),
        ),
      );
    }

    return handler.reject(
      DioException(
        requestOptions: err.requestOptions,
        error: ApiException.network(err.message ?? 'Network error'),
      ),
    );
  }

  Future<Response<dynamic>> _retry(RequestOptions requestOptions) async {
    final token = _getAccessToken();
    return _dio.request<dynamic>(
      requestOptions.path,
      data: requestOptions.data,
      queryParameters: requestOptions.queryParameters,
      options: Options(
        method: requestOptions.method,
        headers: {
          ...requestOptions.headers,
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ),
    );
  }

  // Runs a request and normalises errors. The interceptor rejects with a
  // DioException that carries an ApiException in its error field, so we unwrap
  // it here to keep ApiException as the public failure contract.
  Future<T> _run<T>(
    Future<Response<dynamic>> Function() request,
    T Function(dynamic data) decode,
  ) async {
    try {
      final response = await request();
      return decode(response.data);
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error as ApiException;
      throw ApiException.network(e.message ?? 'Network error');
    }
  }

  Future<T> requestGet<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic) fromJsonT,
  }) async {
    return _run(() => _dio.get(path, queryParameters: query), fromJsonT);
  }

  Future<T> requestPost<T>(
    String path, {
    dynamic body,
    Map<String, dynamic>? extra,
    required T Function(dynamic) fromJsonT,
  }) async {
    return _run(
      () => _dio.post(
        path,
        data: body,
        options: extra == null ? null : Options(extra: extra),
      ),
      fromJsonT,
    );
  }

  Future<T> requestPatch<T>(
    String path, {
    dynamic body,
    required T Function(dynamic) fromJsonT,
  }) async {
    return _run(() => _dio.patch(path, data: body), fromJsonT);
  }

  Future<T> requestPut<T>(
    String path, {
    dynamic body,
    required T Function(dynamic) fromJsonT,
  }) async {
    return _run(() => _dio.put(path, data: body), fromJsonT);
  }

  Future<T> requestDelete<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic) fromJsonT,
  }) async {
    return _run(
      () => _dio.delete(path, queryParameters: query),
      fromJsonT,
    );
  }

  // Auth

  Future<AuthResponse> login(LoginRequest request) async {
    final data = await requestPost<dynamic>(
      '/auth/login',
      body: request.toJson(),
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<AuthResponse>.fromJson(
      data as Map<String, dynamic>,
      (json) => AuthResponse.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<RegisterResponse> register(RegisterRequest request) async {
    final data = await requestPost<dynamic>(
      '/auth/register',
      body: request.toJson(),
      fromJsonT: (json) => json,
    );
    final json = data as Map<String, dynamic>;
    final payload = json['data'] as Map<String, dynamic>? ?? json;
    return RegisterResponse.fromJson(payload);
  }

  Future<void> logout(String refreshToken) async {
    await _run(
      () => _dio.post('/auth/logout', data: {'refreshToken': refreshToken}),
      (_) => null,
    );
  }

  // Used by the auth notifier to refresh the session; performs no auth header.
  Future<AuthResponse> refreshToken(String refreshToken) async {
    final data = await _run(
      () => _dio.post(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
        options: Options(extra: {'_noAuthRetry': true}),
      ),
      (json) => json,
    );
    final wrapped = ApiResponse<AuthResponse>.fromJson(
      data as Map<String, dynamic>,
      (json) => AuthResponse.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<FullUser> getCurrentUser() async {
    final data = await requestGet<dynamic>(
      '/users/me',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<FullUser>.fromJson(
      data as Map<String, dynamic>,
      (json) => FullUser.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  // Status

  // Probes a backend for reachability. Mirrors the web client, hitting the
  // root /health endpoint (not /api/v1) so it works before auth.
  Future<bool> checkHealth(String baseUrl) async {
    final trimmed = baseUrl.replaceAll(RegExp(r'/+\$'), '');
    try {
      final response = await _dio.get(
        '$trimmed/health',
        options: Options(
          validateStatus: (status) => status != null && status < 500,
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
          extra: {'_noAuthRetry': true},
        ),
      );
      return response.statusCode != null && response.statusCode! < 500;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateStatus(String status) async {
    await requestPut<dynamic>(
      '/users/me/status',
      body: {'status': status},
      fromJsonT: (json) => json,
    );
  }
}
