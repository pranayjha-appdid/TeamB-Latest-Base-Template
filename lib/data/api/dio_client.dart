import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:raigadkar/services/extensions.dart';
import 'package:raigadkar/views/screens/auth_screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../main.dart';
import '../../services/constants.dart';
import '../../services/route_helper.dart';
import '../../views/base/custom_widget.dart/custom_toast.dart';

class DioClient {
  final SharedPreferences sharedPreferences;

  late Dio dio;

  String? token;
  String? latitude;
  String? longitude;

  Map<String, String>? _mainHeaders;

  Future<void>? _initHeadersFuture;

  DioClient({required this.sharedPreferences}) {
    dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
      ),
    );

    _initHeadersFuture = _initHeaders();
  }

  Future<void> _initHeaders() async {
    token = sharedPreferences.getString(AppConstants.token).getIfValid;

    if (kDebugMode) {
      log(token ?? "", name: "TOKEN");
      log(AppConstants.baseUrl, name: "BASE URL");
    }

    _mainHeaders = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      'x-api-version': AppConstants.buildNumber,
    };

    dio.options.headers = _mainHeaders!;
  }

  Future<Map<String, String>> _ensureHeaders() async {
    if (_mainHeaders == null) {
      _initHeadersFuture ??= _initHeaders();
      await _initHeadersFuture;
    }

    return _mainHeaders!;
  }

  Future<Map<String, String>> _resolveHeaders(Map<String, dynamic>? headers) async {
    final base = await _ensureHeaders();

    if (headers == null || headers.isEmpty) {
      return base;
    }

    return {...base, ...headers.map((key, value) => MapEntry(key, value.toString()))};
  }

  void updateHeader(String? newToken) {
    token = newToken ?? token;

    _mainHeaders = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      'x-api-version': AppConstants.buildNumber,
      'latitude': latitude ?? "",
      'longitude': longitude ?? "",
    };

    dio.options.headers = _mainHeaders!;
  }

  Future<void> refreshHeaders() async {
    token = sharedPreferences.getString(AppConstants.token)?.getIfValid;

    _mainHeaders = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      'x-api-version': AppConstants.buildNumber,
    };

    dio.options.headers = _mainHeaders!;

    log("Headers Refreshed");
    log(_mainHeaders.toString());
  }

  Future<Response> _retryRequest(
    Future<Response> Function() request, {
    int retries = 3,
    Duration delay = const Duration(milliseconds: 500),
  }) async {
    int attempt = 0;

    while (true) {
      try {
        return await request();
      } on DioException catch (e) {
        if (attempt >= retries) {
          return e.response ??
              Response(
                requestOptions: RequestOptions(path: ''),
                statusCode: 1,
                statusMessage: e.message,
              );
        }

        if (e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.error is SocketException) {
          await Future.delayed(delay);
          attempt++;
          log("Retry : $attempt");
          continue;
        }

        return e.response ??
            Response(
              requestOptions: RequestOptions(path: ''),
              statusCode: 1,
              statusMessage: e.message,
            );
      } catch (e) {
        if (attempt >= retries) {
          return Response(
            requestOptions: RequestOptions(path: ''),
            statusCode: 1,
            statusMessage: e.toString(),
          );
        }

        await Future.delayed(delay);
        attempt++;
      }
    }
  }

  void logRequest({required String method, required String uri, dynamic body}) {
    log("BaseUrl : ${dio.options.baseUrl}");
    log("Method  : $method");
    log("Uri     : $uri");
    log("Token   : $token");

    if (body != null) {
      if (body is FormData) {
        final fields = body.fields.map((e) => "${e.key}: ${e.value}").join(", ");
        final files = body.files.map((e) => "${e.key}: ${e.value.filename}").join(", ");
        log("Fields : [$fields]\nFiles  : [$files]");
      } else {
        log("Body : ${jsonEncode(body)}");
      }
    }
  }

  void logResponse(Response response) {
    log(
      "[${response.statusCode}] ${response.requestOptions.path}\n${response.data}",
      name: "RESPONSE",
    );
  }

  Options _mergeOptions(Options? options, Map<String, dynamic>? headers) {
    return (options ?? Options()).copyWith(
      headers: {...dio.options.headers, ...(headers ?? {}), ...(options?.headers ?? {})},
    );
  }

  // ---------------------------------------------------------------------------
  // RESPONSE HANDLER
  // ---------------------------------------------------------------------------

  Response handleResponse(Response response) {
    if (response.statusCode == null) {
      return Response(
        requestOptions: response.requestOptions,
        statusCode: 0,
        statusMessage: "Connection to API server failed due to internet connection",
      );
    }

    if (response.statusCode == 401) {
      checkForUnauthorized();
    }

    log(jsonEncode(response.data));

    return response;
  }

  // ---------------------------------------------------------------------------
  // GET API
  // ---------------------------------------------------------------------------

  Future<Response> getData(
    String uri, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? headers,
  }) async {
    try {
      final resolvedHeaders = await _resolveHeaders(headers);

      logRequest(method: "GET", uri: uri);

      if (queryParameters != null) {
        log(queryParameters.toString(), name: "queryParameters");
      }

      final response = await _retryRequest(() {
        return dio.get(
          uri,
          queryParameters: queryParameters,
          options: _mergeOptions(options, resolvedHeaders),
          cancelToken: cancelToken,
          onReceiveProgress: onReceiveProgress,
        );
      });

      logResponse(response);

      if (response.statusCode != 200) {
        markError(url: uri, method: "GET", response: response);
      }

      return handleResponse(response);
    } on SocketException catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    } catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // POST API
  // ---------------------------------------------------------------------------

  Future<Response> postData(
    String uri, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? headers,
  }) async {
    try {
      final resolvedHeaders = await _resolveHeaders(headers);

      logRequest(method: "POST", uri: uri, body: data);

      final response = await _retryRequest(() {
        return dio.post(
          uri,
          data: data,
          queryParameters: queryParameters,
          options: _mergeOptions(options, resolvedHeaders),
          cancelToken: cancelToken,
          onSendProgress: onSendProgress,
          onReceiveProgress: onReceiveProgress,
        );
      });

      logResponse(response);

      if (response.statusCode != 200) {
        markError(url: uri, method: "POST", response: response);
      }

      return handleResponse(response);
    } on SocketException catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    } on DioException catch (e) {
      log("STATUS : ${e.response?.statusCode}");
      log("DATA   : ${e.response?.data}");
      log("ERROR  : ${e.message}");
      log("TYPE   : ${e.type}");
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: e.response?.statusCode,
        statusMessage: e.toString(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // PUT API
  // ---------------------------------------------------------------------------

  Future<Response> putData(
    String uri, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? headers,
  }) async {
    try {
      final resolvedHeaders = await _resolveHeaders(headers);

      logRequest(method: "PUT", uri: uri, body: data);

      final response = await _retryRequest(() {
        return dio.put(
          uri,
          data: data,
          queryParameters: queryParameters,
          options: _mergeOptions(options, resolvedHeaders),
          cancelToken: cancelToken,
          onSendProgress: onSendProgress,
          onReceiveProgress: onReceiveProgress,
        );
      });

      logResponse(response);

      if (response.statusCode != 200) {
        markError(url: uri, method: "PUT", response: response);
      }

      return handleResponse(response);
    } on SocketException catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    } catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // PATCH API
  // ---------------------------------------------------------------------------

  Future<Response> patchData(
    String uri, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? headers,
  }) async {
    try {
      final resolvedHeaders = await _resolveHeaders(headers);

      logRequest(method: "PATCH", uri: uri, body: data);

      final response = await _retryRequest(() {
        return dio.patch(
          uri,
          data: data,
          queryParameters: queryParameters,
          options: _mergeOptions(options, resolvedHeaders),
          cancelToken: cancelToken,
          onSendProgress: onSendProgress,
          onReceiveProgress: onReceiveProgress,
        );
      });

      logResponse(response);

      if (response.statusCode != 200) {
        markError(url: uri, method: "PATCH", response: response);
      }

      return handleResponse(response);
    } on SocketException catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    } catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // DELETE API
  // ---------------------------------------------------------------------------

  Future<Response> deleteData(
    String uri, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    Map<String, dynamic>? headers,
  }) async {
    try {
      final resolvedHeaders = await _resolveHeaders(headers);

      logRequest(method: "DELETE", uri: uri);

      final response = await _retryRequest(() {
        return dio.delete(
          uri,
          data: data,
          queryParameters: queryParameters,
          options: _mergeOptions(options, resolvedHeaders),
          cancelToken: cancelToken,
        );
      });

      logResponse(response);

      if (response.statusCode != 200) {
        markError(url: uri, method: "DELETE", response: response);
      }

      return handleResponse(response);
    } on SocketException catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    } catch (e) {
      return Response(
        requestOptions: RequestOptions(path: uri),
        statusCode: 1,
        statusMessage: e.toString(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // NORMAL HTTP POST WITH RETRY
  // ---------------------------------------------------------------------------

  Future<http.Response?> commonApiCall(String url, Map<String, dynamic> body) async {
    try {
      final headers = await _ensureHeaders();

      final uri = Uri.parse(url);

      int attempt = 0;

      while (true) {
        try {
          return await http.post(uri, headers: headers, body: body);
        } catch (e) {
          if (attempt >= 2) return null;

          if (e is SocketException || e is HttpException) {
            await Future.delayed(const Duration(milliseconds: 700));
            attempt++;
            continue;
          }

          return null;
        }
      }
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // NORMAL HTTP GET WITH RETRY
  // ---------------------------------------------------------------------------

  Future<http.Response?> commonApiCallGet(String url) async {
    try {
      final headers = await _ensureHeaders();

      final uri = Uri.parse(url);

      int attempt = 0;

      while (true) {
        try {
          return await http.get(uri, headers: headers);
        } catch (e) {
          if (attempt >= 2) return null;

          if (e is SocketException || e is HttpException) {
            await Future.delayed(const Duration(milliseconds: 700));
            attempt++;
            continue;
          }

          return null;
        }
      }
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // MARK ERROR
  // ---------------------------------------------------------------------------

  Future<http.Response?> markError({
    required String url,
    required String method,
    required Response response,
  }) async {
    try {
      if (response.statusCode == 401) {
        checkForUnauthorized();
      }

      if (kDebugMode) {
        return null;
      }
      // ExtraMethods().addAnalyticsEvents(
      //   tag: 'dio_client_error_${response.statusCode}',
      //   parameters: {
      //     "project_name": AppConstants.appName,
      //     "api_url": url,
      //     "method": method,
      //     "status_code": response.statusCode.toString(),
      //     "error_message": getErrorMessage(response),
      //   },
      // );
      final uri =
          Uri.parse(
            "https://automation.appdid.work/webhook/1feffbf3-8094-4b58-9b62-8e0a5f56b5a6",
          ).replace(
            queryParameters: {
              "project_name": AppConstants.appName,
              "api_url": url,
              "method": method,
              "status_code": response.statusCode.toString(),
              "error_message": getErrorMessage(response),
            },
          );

      log("Sending Error Log : $uri");

      final result = await http.post(uri);

      log("Webhook Response : ${result.statusCode} ${result.body}");

      return result;
    } catch (e) {
      log("markError Exception : $e");

      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // ERROR MESSAGE
  // ---------------------------------------------------------------------------

  String getErrorMessage(Response response) {
    try {
      if (response.data != null) {
        String message = response.data.toString();

        if (message.length > 1000) {
          message = message.substring(0, 1000);
        }

        return message;
      }

      return response.statusMessage ?? "Unknown Error";
    } catch (_) {
      return "Unknown Error";
    }
  }

  // ---------------------------------------------------------------------------
  // UNAUTHORIZED HANDLER
  // ---------------------------------------------------------------------------

  void checkForUnauthorized() async {
    try {
      // Clear local auth data
      await sharedPreferences.remove(AppConstants.token);

      // If you have AuthRepo, uncomment below
      // RepositoryProvider.of<AuthRepo>(
      //   navigatorKey.currentContext!,
      // ).clearSharedData();
      showCustomToastFlutterToast('Session expired. Please login again.');
      handleUnauthorize();
    } catch (e) {
      log("Unauthorized Exception : $e", name: "DioClient");
    }
  }

  // ---------------------------------------------------------------------------
  // NAVIGATE TO LOGIN
  // ---------------------------------------------------------------------------

  void handleUnauthorize() {
    if (navigatorKey.currentContext == null) return;

    Navigator.of(
      navigatorKey.currentContext!,
    ).pushAndRemoveUntil(getCustomRoute(child: const LoginScreen()), (route) => false);
  }

  // ---------------------------------------------------------------------------
  // DISPOSE
  // ---------------------------------------------------------------------------

  void close() {
    dio.close(force: true);
  }
}
