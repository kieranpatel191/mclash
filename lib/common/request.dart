import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

class Request {
  late final Dio dio;
  late final Dio _clashDio;
  String? userAgent;

  Request() {
    dio = Dio(BaseOptions(headers: {'User-Agent': browserUa}));
    _clashDio = Dio();
    _clashDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (Uri uri) {
          client.userAgent = globalState.ua;
          return FlClashHttpOverrides.handleFindProxy(uri);
        };
        return client;
      },
    );
  }

  Future<Response<Uint8List>> _fetchBytesWithProxyRule(
    String url,
    String Function(Uri) proxyResolver,
  ) async {
    final dioInstance = Dio();
    try {
      dioInstance.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.connectionTimeout = const Duration(seconds: 12);
          client.findProxy = (Uri uri) {
            client.userAgent = globalState.ua;
            return proxyResolver(uri);
          };
          return client;
        },
      );
      return await dioInstance.get<Uint8List>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
    } finally {
      dioInstance.close(force: true);
    }
  }

  Future<Response<Uint8List>> getFileResponseForUrl(String url) async {
    final cleanUrl = url.trim();
    try {
      return await _clashDio.get<Uint8List>(
        cleanUrl,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
    } catch (e) {
      commonPrint.log('getFileResponseForUrl primary error ${e.toString()}');
      final isHttpStatusError =
          e is DioException && e.type == DioExceptionType.badResponse;
      if (!isHttpStatusError) {
        final uri = Uri.tryParse(cleanUrl);
        if (uri != null &&
            uri.host != localhost &&
            uri.host != '127.0.0.1' &&
            uri.host != '::1') {
          var isStarted = false;
          try {
            isStarted = globalState.container.read(isStartProvider);
          } catch (_) {}

          // 多环境自适应兜底：
          // 1) 若当前 Mclash 已启动但旧节点失效导致走代理超时，自动回退本机 DIRECT 再试一次；
          // 2) 若当前 Mclash 未启动且直连拉取海外订阅被阻断，自动尝试系统环境变量代理（如正在运行的外部梯子）。
          final fallbackRules = <String Function(Uri)>[
            if (isStarted)
              (_) => 'DIRECT'
            else ...[
              (u) {
                final envProxy = HttpClient.findProxyFromEnvironment(u);
                return envProxy.isNotEmpty ? envProxy : 'DIRECT';
              },
            ],
          ];
          for (final rule in fallbackRules) {
            final probeRule = rule(uri);
            if (!isStarted && probeRule == 'DIRECT') continue;
            try {
              commonPrint.log(
                'getFileResponseForUrl retrying via fallback route ($probeRule)',
              );
              return await _fetchBytesWithProxyRule(cleanUrl, rule);
            } catch (retryErr) {
              commonPrint.log(
                'getFileResponseForUrl fallback ($probeRule) error $retryErr',
              );
            }
          }
        }
      }
      if (e is DioException) {
        if (e.type == DioExceptionType.unknown) {
          throw currentAppLocalizations.unknownNetworkError;
        } else if (e.type == DioExceptionType.badResponse) {
          throw currentAppLocalizations.networkException;
        }
        rethrow;
      }
      throw currentAppLocalizations.unknownNetworkError;
    }
  }

  Future<Response<String>> getTextResponseForUrl(String url) async {
    final response = await _clashDio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain),
    );
    return response;
  }

  Future<MemoryImage?> getImage(String url) async {
    if (url.isEmpty) return null;
    final response = await dio.get<Uint8List>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null) return null;
    return MemoryImage(data);
  }

  Future<MclashRelease?> checkForUpdate() async {
    final response = await dio.get(
      MclashRelease.manifest.toString(),
      options: Options(responseType: ResponseType.json),
    );
    if (response.statusCode != 200) {
      throw const FormatException('Update manifest is unavailable');
    }
    final release = MclashRelease.fromJson(
      response.data as Map<String, dynamic>,
    );
    final info = globalState.packageInfo;
    final version = '${info.version}+${info.buildNumber}';
    final hasUpdate = utils.compareVersions(release.version, version) > 0;
    if (!hasUpdate) return null;
    return release;
  }

  final Map<String, IpInfo Function(Map<String, dynamic>)> _ipInfoSources = {
    'https://ipwho.is': IpInfo.fromIpWhoIsJson,
    'https://api.myip.com': IpInfo.fromMyIpJson,
    'https://ipapi.co/json': IpInfo.fromIpApiCoJson,
    'https://ident.me/json': IpInfo.fromIdentMeJson,
    'http://ip-api.com/json': IpInfo.fromIpAPIJson,
    'https://api.ip.sb/geoip': IpInfo.fromIpSbJson,
    'https://ipinfo.io/json': IpInfo.fromIpInfoIoJson,
  };

  Future<Result<IpInfo?>> checkIp({CancelToken? cancelToken}) async {
    var failureCount = 0;
    final token = cancelToken ?? CancelToken();
    final futures = _ipInfoSources.entries.map((source) async {
      final Completer<Result<IpInfo?>> completer = Completer();
      void handleFailRes() {
        if (!completer.isCompleted && failureCount == _ipInfoSources.length) {
          completer.complete(Result.success(null));
        }
      }

      final future = dio
          .get<Map<String, dynamic>>(
            source.key,
            cancelToken: token,
            options: Options(responseType: ResponseType.json),
          )
          .timeout(const Duration(seconds: 10));
      future
          .then((res) {
            if (res.statusCode == HttpStatus.ok && res.data != null) {
              completer.complete(Result.success(source.value(res.data!)));
              return;
            }
            commonPrint.log('checkIp data empty', logLevel: LogLevel.info);
            failureCount++;
            handleFailRes();
          })
          .catchError((e) {
            failureCount++;
            if (e is DioException && e.type == DioExceptionType.cancel) {
              completer.complete(Result.error('cancelled'));
              return;
            }
            commonPrint.log('checkIp error $e', logLevel: LogLevel.warning);
            handleFailRes();
          });
      return completer.future;
    });
    final res = await Future.any(futures);
    token.cancel();
    return res;
  }

  Future<Map<String, String>> _helperHeaders() async {
    if (!Platform.isWindows) return const {};
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final programData =
          Platform.environment['PROGRAMDATA'] ?? r'C:\ProgramData';
      final candidates = <File>[
        File('$exeDir\\helper.secret'),
        File('$programData\\com.follow.mclash\\helper.secret'),
      ];
      for (final secretFile in candidates) {
        if (await secretFile.exists()) {
          final secret = (await secretFile.readAsString()).trim();
          if (secret.isNotEmpty) {
            return {'X-Mclash-Helper-Auth': secret};
          }
        }
      }
    } catch (_) {}
    return const {};
  }

  Future<bool> pingHelper() async {
    if (kDebugMode) return true;
    try {
      final headers = await _helperHeaders();
      final response = await dio
          .get(
            'http://$localhost:$helperPort/ping',
            options: Options(
              responseType: ResponseType.plain,
              headers: headers,
            ),
          )
          .timeout(const Duration(milliseconds: 4000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      return (response.data as String) == globalState.coreSHA256;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startCoreByHelper(String arg) async {
    try {
      final headers = await _helperHeaders();
      final response = await dio
          .post(
            'http://$localhost:$helperPort/start',
            data: json.encode({'path': appPath.corePath, 'arg': arg}),
            options: Options(
              responseType: ResponseType.plain,
              headers: headers,
            ),
          )
          .timeout(const Duration(milliseconds: 12000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final data = response.data as String;
      return data.isEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> stopCoreByHelper() async {
    try {
      final headers = await _helperHeaders();
      final response = await dio
          .post(
            'http://$localhost:$helperPort/stop',
            options: Options(
              responseType: ResponseType.plain,
              headers: headers,
            ),
          )
          .timeout(const Duration(milliseconds: 5000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final data = response.data as String;
      return data.isEmpty;
    } catch (_) {
      return false;
    }
  }
}

final request = Request();
