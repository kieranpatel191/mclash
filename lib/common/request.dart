import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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
  static const int maxSubscriptionBytes = 16 * 1024 * 1024;
  static const int maxInstallerBytes = 256 * 1024 * 1024;
  static const int _maxRedirects = 5;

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

  @visibleForTesting
  static bool isPrivateOrLoopbackHost(String rawHost) {
    final h = rawHost.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (h.isEmpty ||
        h == 'localhost' ||
        h.endsWith('.localhost') ||
        h.endsWith('.local')) {
      return true;
    }
    final ip = InternetAddress.tryParse(h);
    if (ip == null) return false;
    if (ip.isLoopback || ip.isLinkLocal) return true;
    final b = ip.rawAddress;
    if (ip.type == InternetAddressType.IPv4 && b.length == 4) {
      return b[0] == 0 ||
          b[0] == 10 ||
          b[0] == 127 ||
          (b[0] == 100 && (b[1] & 0xC0) == 64) ||
          (b[0] == 169 && b[1] == 254) ||
          (b[0] == 172 && (b[1] & 0xF0) == 16) ||
          (b[0] == 192 && b[1] == 168);
    }
    if (ip.type == InternetAddressType.IPv6 && b.length == 16) {
      return (b[0] & 0xFE) == 0xFC;
    }
    return false;
  }

  Future<String?> _detectActiveOsSystemProxyDirective() async {
    try {
      if (Platform.isMacOS) {
        final res = await Process.run('/usr/sbin/scutil', const [
          '--proxy',
        ]).timeout(const Duration(milliseconds: 600));
        if (res.exitCode == 0) {
          final text = res.stdout.toString();
          String? pickField(String key) => RegExp(
            '^\\s*$key\\s*:\\s*(\\S+)\\s*\$',
            multiLine: true,
          ).firstMatch(text)?.group(1);
          if (pickField('HTTPSEnable') == '1') {
            final h = pickField('HTTPSProxy');
            final p = int.tryParse(pickField('HTTPSPort') ?? '');
            if (h != null && h.isNotEmpty && p != null && p > 0 && p <= 65535) {
              return 'PROXY $h:$p';
            }
          }
          if (pickField('HTTPEnable') == '1') {
            final h = pickField('HTTPProxy');
            final p = int.tryParse(pickField('HTTPPort') ?? '');
            if (h != null && h.isNotEmpty && p != null && p > 0 && p <= 65535) {
              return 'PROXY $h:$p';
            }
          }
        }
      } else if (Platform.isWindows) {
        final res = await Process.run('reg.exe', const [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        ]).timeout(const Duration(milliseconds: 800));
        if (res.exitCode == 0) {
          final text = res.stdout.toString();
          final enabled = RegExp(
            r'ProxyEnable\s+REG_DWORD\s+0x0*1\b',
            caseSensitive: false,
          ).hasMatch(text);
          final serverMatch = RegExp(
            r'ProxyServer\s+REG_SZ\s+([^\r\n]+)',
            caseSensitive: false,
          ).firstMatch(text);
          if (enabled && serverMatch != null) {
            var raw = serverMatch.group(1)!.trim();
            if (raw.contains('=')) {
              for (final seg in raw.split(';')) {
                if (seg.toLowerCase().startsWith('https=') ||
                    seg.toLowerCase().startsWith('http=')) {
                  raw = seg.split('=').last.trim();
                  break;
                }
              }
            }
            raw = raw.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
            if (RegExp(r'^[A-Za-z0-9.\[\]:-]+:\d{1,5}$').hasMatch(raw)) {
              return 'PROXY $raw';
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Response<Uint8List>> _fetchBoundedBytes(
    Dio clientDio,
    Uri initialUri, {
    required bool blockPrivateRedirects,
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final streamResp = await clientDio.getUri<ResponseBody>(
        currentUri,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
      final status = streamResp.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        await streamResp.data?.stream.drain<void>().catchError((_) {});
        final loc = streamResp.headers.value(HttpHeaders.locationHeader);
        if (loc == null || loc.trim().isEmpty || hop == _maxRedirects) {
          throw DioException.badResponse(
            statusCode: status,
            requestOptions: streamResp.requestOptions,
            response: streamResp,
          );
        }
        final nextUri = currentUri.resolve(loc.trim());
        if ((nextUri.scheme != 'http' && nextUri.scheme != 'https') ||
            (blockPrivateRedirects && isPrivateOrLoopbackHost(nextUri.host))) {
          throw const FormatException('订阅重定向目标指向不安全的内网或本地地址，已拦截');
        }
        currentUri = nextUri;
        continue;
      }

      final body = streamResp.data;
      if (body == null) {
        return Response<Uint8List>(
          data: Uint8List(0),
          headers: streamResp.headers,
          requestOptions: streamResp.requestOptions,
          statusCode: streamResp.statusCode,
          statusMessage: streamResp.statusMessage,
        );
      }
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in body.stream) {
        total += chunk.length;
        if (total > maxSubscriptionBytes) {
          throw const FormatException('订阅文件体积超过 16MB 安全上限');
        }
        builder.add(chunk);
      }
      return Response<Uint8List>(
        data: builder.takeBytes(),
        headers: streamResp.headers,
        requestOptions: streamResp.requestOptions,
        statusCode: streamResp.statusCode,
        statusMessage: streamResp.statusMessage,
      );
    }
    throw currentAppLocalizations.networkException;
  }

  Future<Response<Uint8List>> _fetchBytesWithProxyRule(
    Uri initialUri,
    String Function(Uri) proxyResolver, {
    required bool blockPrivateRedirects,
  }) async {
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
      return await _fetchBoundedBytes(
        dioInstance,
        initialUri,
        blockPrivateRedirects: blockPrivateRedirects,
      );
    } finally {
      dioInstance.close(force: true);
    }
  }

  Future<Response<Uint8List>> getFileResponseForUrl(String url) async {
    final cleanUrl = url.trim();
    final uri = Uri.tryParse(cleanUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const FormatException('订阅链接格式无效，请输入完整的 http:// 或 https:// 地址');
    }
    final blockPrivateRedirects = !isPrivateOrLoopbackHost(uri.host);
    try {
      return await _fetchBoundedBytes(
        _clashDio,
        uri,
        blockPrivateRedirects: blockPrivateRedirects,
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      commonPrint.log(
        'getFileResponseForUrl primary error (${uri.scheme}://${uri.host}): ${e.runtimeType}',
      );
      final isHttpStatusError =
          e is DioException && e.type == DioExceptionType.badResponse;
      if (!isHttpStatusError && blockPrivateRedirects) {
        var isStarted = false;
        var strictAiFailClosed = false;
        try {
          isStarted = globalState.container.read(isStartProvider);
          final bh = globalState.container.read(beginnerHomeProvider);
          final profileId = globalState.container.read(currentProfileIdProvider);
          final activeLanes = profileId != null
              ? (bh.profiles[profileId.toString()]?.lanes ?? const <ProxyLane>[])
              : const <ProxyLane>[];
          final aiEnabled = activeLanes.any(
            (l) => l.scene == LaneScene.ai && l.enable,
          );
          strictAiFailClosed = aiEnabled && bh.aiShield.strictFailClosed;
        } catch (_) {}

        final fallbackDirectives = <String>[];
        if (isStarted) {
          if (!strictAiFailClosed) {
            fallbackDirectives.add('DIRECT');
          }
        } else {
          final envProxy = HttpClient.findProxyFromEnvironment(uri);
          if (envProxy.isNotEmpty && envProxy != 'DIRECT') {
            fallbackDirectives.add(envProxy);
          }
          final osProxy = await _detectActiveOsSystemProxyDirective();
          if (osProxy != null && !fallbackDirectives.contains(osProxy)) {
            fallbackDirectives.add(osProxy);
          }
        }

        for (final directive in fallbackDirectives) {
          try {
            commonPrint.log(
              'getFileResponseForUrl retrying via fallback route ($directive)',
            );
            return await _fetchBytesWithProxyRule(
              uri,
              (_) => directive,
              blockPrivateRedirects: blockPrivateRedirects,
            );
          } on FormatException {
            rethrow;
          } catch (retryErr) {
            commonPrint.log(
              'getFileResponseForUrl fallback ($directive) error ${retryErr.runtimeType}',
            );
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

  String? _manifestEtag;
  MclashRelease? _cachedManifestRelease;

  void invalidateReleaseManifestCache() {
    _manifestEtag = null;
  }

  Future<MclashRelease> fetchLatestReleaseManifest({
    bool allowConditionalCache = true,
  }) async {
    Object? lastErr;
    final primaryCandidates = <Dio>[dio, _clashDio];
    for (final client in primaryCandidates) {
      try {
        final canUseEtag =
            allowConditionalCache &&
            _manifestEtag != null &&
            _cachedManifestRelease != null;
        final response = await client.get<dynamic>(
          MclashRelease.manifest.toString(),
          options: Options(
            responseType: ResponseType.json,
            sendTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
            headers: canUseEtag
                ? <String, dynamic>{'If-None-Match': _manifestEtag}
                : null,
            validateStatus: (status) =>
                status == 200 || (canUseEtag && status == 304),
          ),
        );
        if (response.statusCode == 304 && _cachedManifestRelease != null) {
          return _cachedManifestRelease!;
        }
        if (response.statusCode == 200 && response.data != null) {
          final payload = response.data is String
              ? json.decode(response.data as String) as Map<String, dynamic>
              : Map<String, dynamic>.from(response.data as Map);
          final parsed = MclashRelease.fromJson(payload);
          final etag = response.headers.value('etag')?.trim();
          _manifestEtag = (etag != null && etag.isNotEmpty) ? etag : null;
          _cachedManifestRelease = parsed;
          return parsed;
        }
      } catch (e) {
        lastErr = e;
      }
    }

    // Secondary high-availability fallback: official GitHub Release latest.json
    // (try proxy client first since github.com benefits from active tunnel, then direct).
    for (final client in <Dio>[_clashDio, dio]) {
      try {
        final response = await client.get<dynamic>(
          MclashRelease.githubLatestManifest.toString(),
          options: Options(
            responseType: ResponseType.json,
            sendTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
        if (response.statusCode == 200 && response.data != null) {
          final payload = response.data is String
              ? json.decode(response.data as String) as Map<String, dynamic>
              : Map<String, dynamic>.from(response.data as Map);
          final parsed = MclashRelease.fromJson(payload);
          _manifestEtag = null;
          _cachedManifestRelease = parsed;
          return parsed;
        }
      } catch (e) {
        lastErr ??= e;
      }
    }

    if (lastErr != null) throw lastErr;
    throw const FormatException('Update manifest is unavailable');
  }

  Future<MclashRelease?> checkForUpdate() async {
    final release = await fetchLatestReleaseManifest();
    final info = globalState.packageInfo;
    final version = '${info.version}+${info.buildNumber}';
    final hasUpdate = utils.compareVersions(release.version, version) > 0;
    if (!hasUpdate) return null;
    return release;
  }

  Future<File> downloadVerifiedReleaseArtifact({
    required MclashReleaseArtifact artifact,
    required File destinationFile,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final url = artifact.url;
    if (url.scheme != 'https' || url.host != MclashRelease.website.host) {
      throw const FormatException('拒绝从非官方发布源下载更新包');
    }
    final expectedSha = artifact.sha256?.trim().toLowerCase();
    if (expectedSha == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedSha)) {
      throw const FormatException('官方清单缺少有效的 SHA-256 签名摘要，已拦截下载');
    }
    if (artifact.fileName.contains('/') ||
        artifact.fileName.contains(r'\') ||
        artifact.fileName.contains('..')) {
      throw const FormatException('非法更新包文件名');
    }

    await destinationFile.parent.create(recursive: true);
    final partFile = File('${destinationFile.path}.part');
    if (await partFile.exists()) {
      try {
        await partFile.delete();
      } catch (_) {}
    }

    // Build ordered (Uri, Dio) candidate mirrors: official CDN/VPS first, then
    // pinned official GitHub Release asset mirror (both enforce the exact same 64-hex SHA-256).
    final candidates = <(Uri, Dio)>[
      (url, dio),
      (url, _clashDio),
    ];
    final segments = url.pathSegments;
    if (segments.length >= 4 &&
        segments[0] == 'downloads' &&
        segments[1] == 'stable' &&
        RegExp(r'^\d+\.\d+\.\d+[-+]\d+$').hasMatch(segments[2])) {
      final ghMirror = MclashRelease.githubReleaseAssetUri(
        segments[2],
        artifact.fileName,
      );
      candidates.add((ghMirror, _clashDio));
      candidates.add((ghMirror, dio));
    }

    Object? lastErr;
    for (final (candidateUri, client) in candidates) {
      if (cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: candidateUri.toString()),
          reason: 'cancelled',
        );
      }
      IOSink? sink;
      try {
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        final streamResp = await client.getUri<ResponseBody>(
          candidateUri,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(minutes: 10),
          ),
        );
        if (streamResp.statusCode != 200 || streamResp.data == null) {
          try {
            await streamResp.data?.stream.drain<void>();
          } catch (_) {}
          continue;
        }

        final headerLen = int.tryParse(
          streamResp.headers.value(Headers.contentLengthHeader) ?? '',
        );
        final expectedTotal = (headerLen != null && headerLen > 0)
            ? headerLen
            : (artifact.sizeBytes ?? 0);

        sink = partFile.openWrite();
        var received = 0;
        await for (final chunk in streamResp.data!.stream) {
          received += chunk.length;
          if (received > maxInstallerBytes) {
            throw const FormatException('更新安装包体积异常超出安全上限，已中止下载');
          }
          sink.add(chunk);
          onProgress?.call(received, expectedTotal);
        }
        await sink.flush();
        await sink.close();
        sink = null;

        final actualSha = (await sha256.bind(partFile.openRead()).first)
            .toString()
            .toLowerCase();
        if (actualSha != expectedSha) {
          try {
            await partFile.delete();
          } catch (_) {}
          lastErr = const FormatException('安装包 SHA-256 完整性校验失败，已自动清理损坏文件');
          continue;
        }

        if (await destinationFile.exists()) {
          await destinationFile.delete();
        }
        return partFile.rename(destinationFile.path);
      } catch (e) {
        try {
          await sink?.close();
        } catch (_) {}
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        if (e is DioException && e.type == DioExceptionType.cancel) rethrow;
        lastErr = e;
      }
    }
    if (lastErr != null) throw lastErr;
    throw const FormatException('无法获取更新安装包数据流');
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
        File('$programData\\com.follow.mclash\\helper.secret'),
        File('$exeDir\\helper.secret'),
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

  Future<bool> syncHelperFirewallGuard(
    List<String> executables, {
    bool force = false,
  }) async {
    if (!Platform.isWindows) return true;
    try {
      final headers = await _helperHeaders();
      final response = await dio
          .post(
            'http://$localhost:$helperPort/guard/sync',
            data: json.encode({'executables': executables, 'force': force}),
            options: Options(
              responseType: ResponseType.plain,
              headers: headers,
            ),
          )
          .timeout(const Duration(milliseconds: 10000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final data = response.data as String;
      return data.isEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> clearHelperFirewallGuard() async {
    if (!Platform.isWindows) return true;
    try {
      final headers = await _helperHeaders();
      final response = await dio
          .post(
            'http://$localhost:$helperPort/guard/clear',
            options: Options(
              responseType: ResponseType.plain,
              headers: headers,
            ),
          )
          .timeout(const Duration(milliseconds: 8000));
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
