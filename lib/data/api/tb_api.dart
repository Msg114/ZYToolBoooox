import 'dart:convert';
import 'dart:io' show File, Platform;
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';

/// TB API 调用失败（带服务端错误码）
class TbApiException implements Exception {
  const TbApiException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// 单个下载资源
class TbUpdateAsset {
  const TbUpdateAsset({
    required this.url,
    this.size = 0,
    this.sha256 = '',
    this.fromVersion = '',
    this.removed = const <String>[],
    this.mirrors = const <String>[],
  });

  final String url;
  final int size;
  final String sha256;
  final String fromVersion;
  final List<String> removed;

  /// 备用下载地址：主地址失败时依次尝试（例如 OSS 失败后回退 GitHub）
  final List<String> mirrors;

  factory TbUpdateAsset.fromJson(Map<String, dynamic> json) {
    final removed = json['removed'];
    final mirrors = json['mirrors'];
    return TbUpdateAsset(
      url: (json['url'] ?? '').toString(),
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] ?? '').toString(),
      fromVersion: (json['fromVersion'] ?? '').toString(),
      removed: removed is List
          ? removed.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
      mirrors: mirrors is List
          ? mirrors
                .map((e) => e.toString())
                .where((e) => e.trim().isNotEmpty)
                .toList(growable: false)
          : const <String>[],
    );
  }
}

/// 最新版本信息
class TbUpdateLatest {
  const TbUpdateLatest({
    this.version = '',
    this.build = 0,
    this.publishedAt = 0,
    this.changelog = '',
    this.hasUpdate = false,
    this.force = false,
  });

  final String version;
  final int build;
  final int publishedAt;
  final String changelog;
  final bool hasUpdate;
  final bool force;

  factory TbUpdateLatest.fromJson(Map<String, dynamic> json) {
    return TbUpdateLatest(
      version: (json['version'] ?? '').toString(),
      build: (json['build'] as num?)?.toInt() ?? 0,
      publishedAt: (json['publishedAt'] as num?)?.toInt() ?? 0,
      changelog: (json['changelog'] ?? '').toString(),
      hasUpdate: json['hasUpdate'] == true,
      force: json['force'] == true,
    );
  }
}

/// 检查更新结果
class TbUpdateResult {
  const TbUpdateResult({
    required this.channel,
    required this.platform,
    required this.latest,
    this.assets = const <String, TbUpdateAsset>{},
  });

  final String channel;
  final String platform;
  final TbUpdateLatest latest;
  final Map<String, TbUpdateAsset> assets;

  /// 适合本平台的最小更新包：优先增量包，其次全量包
  TbUpdateAsset? get preferredAsset {
    for (final key in const ['update', 'portable', 'apk', 'zip', 'installer']) {
      final asset = assets[key];
      if (asset != null && asset.url.isNotEmpty) return asset;
    }
    return null;
  }

  factory TbUpdateResult.fromJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    final assets = <String, TbUpdateAsset>{};
    if (rawAssets is Map) {
      rawAssets.forEach((key, value) {
        if (value is Map) {
          assets[key.toString()] = TbUpdateAsset.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }
    return TbUpdateResult(
      channel: (json['channel'] ?? '').toString(),
      platform: (json['platform'] ?? '').toString(),
      latest: TbUpdateLatest.fromJson(
        Map<String, dynamic>.from((json['latest'] as Map?) ?? const {}),
      ),
      assets: assets,
    );
  }

  /// 把资源里的相对地址补成 [base] 开头的绝对地址
  TbUpdateResult withBaseUrl(String base) {
    String resolve(String value) {
      if (value.isEmpty || value.startsWith('http')) return value;
      return '$base$value';
    }

    final fixed = <String, TbUpdateAsset>{};
    assets.forEach((key, asset) {
      if ((asset.url.isEmpty || asset.url.startsWith('http')) &&
          asset.mirrors.every((m) => m.startsWith('http'))) {
        fixed[key] = asset;
        return;
      }
      fixed[key] = TbUpdateAsset(
        url: resolve(asset.url),
        size: asset.size,
        sha256: asset.sha256,
        fromVersion: asset.fromVersion,
        removed: asset.removed,
        mirrors: asset.mirrors.map(resolve).toList(growable: false),
      );
    });
    return TbUpdateResult(
      channel: channel,
      platform: platform,
      latest: latest,
      assets: fixed,
    );
  }
}

/// TBT API v2 客户端：所有请求带 ts / nonce / sign（HMAC-SHA256）。
///
/// 契约见 docs/v2-refactor-plan.md §2.1。
class TbApi {
  TbApi._();

  static const String base = String.fromEnvironment(
    'TB_API_BASE',
    defaultValue: 'https://tbapi.loshop.com.cn',
  );

  /// 签名密钥来源，按优先级：
  /// 1. 构建参数 `--dart-define=TB_SIGN_SECRET=…`（CI / 正式包）
  /// 2. debug 下的进程环境变量（终端里 export 后启动 VS Code）
  /// 3. debug 下的本地文件 `~/.tb_sign_secret`（不受 VS Code 环境变量快照影响）
  static final String _secret = _resolveSecret();

  static const String _placeholderSecret = 'tb-dev-secret-placeholder';
  static final RegExp _secretShape = RegExp(r'^[0-9a-fA-F]{64}$');
  static bool _warnedPlaceholder = false;

  /// 服务端密钥是 32 字节随机数的 hex（64 位），用它顺手挡掉没展开的 ${env:…} 之类
  static bool _looksValid(String value) => _secretShape.hasMatch(value.trim());

  static String _resolveSecret() {
    const compiled = String.fromEnvironment(
      'TB_SIGN_SECRET',
      defaultValue: '',
    );
    if (_looksValid(compiled)) return compiled.trim();
    if (kDebugMode) {
      final fromEnv = Platform.environment['TB_SIGN_SECRET'] ?? '';
      if (_looksValid(fromEnv)) return fromEnv.trim();
      final fromFile = _readDebugSecretFile();
      if (_looksValid(fromFile)) return fromFile.trim();
    }
    return _placeholderSecret;
  }

  /// 本地调试用：`~/.tb_sign_secret` 里放 secret_client，避免 VS Code 环境变量没刷新
  static String _readDebugSecretFile() {
    try {
      final home =
          Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (home == null || home.isEmpty) return '';
      final file = File('$home${Platform.pathSeparator}.tb_sign_secret');
      if (!file.existsSync()) return '';
      return file.readAsStringSync();
    } catch (_) {
      return '';
    }
  }

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      sendTimeout: const Duration(seconds: 60),
      validateStatus: (_) => true,
    ),
  );

  /// 当前平台标识（与服务端 platform 参数一致）
  static String get platform {
    if (Platform.isWindows) return 'win';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'win';
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String _sha256Hex(List<int> bytes) =>
      _hex(sha256.convert(bytes).bytes);

  static String _hmacHex(String data) => _hex(
    Hmac(sha256, utf8.encode(_secret)).convert(utf8.encode(data)).bytes,
  );

  static String _nonce() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static String _canonicalQuery(Map<String, String> params) {
    final keys = params.keys.toList()..sort();
    return keys
        .map(
          (k) =>
              '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(params[k]!)}',
        )
        .join('&');
  }

  /// 发一个签名请求；失败抛 [TbApiException]
  static Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, String> params = const <String, String>{},
    Object? body,
  }) async {
    final bodyText = body == null ? '' : jsonEncode(body);
    final bodyBytes = utf8.encode(bodyText);
    if (kDebugMode && _secret == _placeholderSecret && !_warnedPlaceholder) {
      _warnedPlaceholder = true;
      debugPrint(
        '[TbApi] 正在使用占位签名密钥，服务端会返回 401 invalid_sign。'
        '本地调试：把 secret_client 写进 ~/.tb_sign_secret，'
        '或 export TB_SIGN_SECRET 后重启 VS Code，或用 tool/run_debug.ps1。',
      );
    }
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final nonce = _nonce();
    final canonicalQuery = _canonicalQuery(params);
    final canonical = <String>[
      method.toUpperCase(),
      path,
      canonicalQuery,
      ts,
      nonce,
      _sha256Hex(bodyBytes),
    ].join('\n');
    final sign = _hmacHex(canonical);
    final query = canonicalQuery.isEmpty
        ? 'ts=$ts&nonce=$nonce&sign=$sign'
        : '$canonicalQuery&ts=$ts&nonce=$nonce&sign=$sign';
    final url = '$base$path?$query';

    Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        url,
        data: bodyText.isEmpty ? null : bodyText,
        options: Options(
          method: method,
          contentType: bodyText.isEmpty ? null : 'application/json',
        ),
      );
    } on DioException catch (error) {
      throw TbApiException('network', '网络错误：${error.message ?? error.type}');
    }

    final data = response.data;
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    if (map['ok'] == true) {
      final payload = map['data'];
      return payload is Map
          ? Map<String, dynamic>.from(payload)
          : <String, dynamic>{};
    }
    final error = map['error'];
    if (error is Map) {
      final code = (error['code'] ?? 'unknown').toString();
      final message = (error['message'] ?? '请求失败').toString();
      if (code == 'invalid_sign' ||
          code == 'missing_sign' ||
          code == 'expired_ts' ||
          code == 'replay') {
        throw TbApiException(code, _signHint(code, message));
      }
      throw TbApiException(code, message);
    }
    throw TbApiException('http_${response.statusCode}', '请求失败（${response.statusCode}）');
  }

  static String _signHint(String code, String message) {
    switch (code) {
      case 'expired_ts':
        return '$message（检查电脑/手机的系统时间是否准确）';
      case 'replay':
        return '请求重复提交，请重试';
      default:
        return '签名校验失败：$message。'
            '本地调试：把 secret_client 写入 ~/.tb_sign_secret，'
            '或用 TB_SIGN_SECRET 环境变量 / tool/run_debug.ps1 启动。';
    }
  }

  /// 记录一次使用（不再做封禁判定）
  static Future<Map<String, dynamic>> logUsage({
    required String code,
    required String username,
    String userId = '',
    String deviceId = '',
  }) {
    return request(
      'POST',
      '/v2/User/LogUsage',
      params: {
        'code': code,
        'username': username,
        if (userId.isNotEmpty) 'userid': userId,
        if (deviceId.isNotEmpty) 'deviceId': deviceId,
      },
    );
  }

  /// 用中育令牌换 TB 令牌（10 分钟）。
  /// [server] 传客户端已解析好的学校 API 地址（后端到 hagateway 可能不通时用它兜底）。
  static Future<Map<String, dynamic>> getTbToken({
    required String code,
    required String zytoken,
    String server = '',
  }) {
    return request(
      'POST',
      '/v2/User/GetTbToken',
      params: {
        'code': code,
        'zytoken': zytoken,
        if (server.isNotEmpty) 'server': server,
      },
    );
  }

  /// 我的账号信息（含使用总时长）
  static Future<Map<String, dynamic>> getTbInfo(String tbtoken) {
    return request(
      'POST',
      '/v2/User/GetTbInfo',
      params: {'tbtoken': tbtoken},
    );
  }

  /// 检查更新（魔改版：读取本仓库 `update/<channel>/<platform>.json`）。
  /// 更新配置文件名：运行平台标识 `win` 对应仓库里的 `windows.json`。
  static String updateConfigPlatform(String platform) {
    switch (platform.trim().toLowerCase()) {
      case 'win':
      case 'windows':
        return 'windows';
      case 'mac':
      case 'macos':
        return 'macos';
      default:
        return platform.trim().toLowerCase();
    }
  }

  static Future<TbUpdateResult> checkUpdate({
    String? platform,
    String? channel,
    required String current,
    int build = 0,
  }) async {
    final targetPlatform = platform ?? TbApi.platform;
    final targetChannel = channel ?? AppConfig.channel;
    final configPlatform = updateConfigPlatform(targetPlatform);
    final urls = <String>[
      '${AppConfig.updateBaseUrl}/$targetChannel/$configPlatform.json',
      if (AppConfig.updateMirrorBaseUrl.isNotEmpty)
        '${AppConfig.updateMirrorBaseUrl}/$targetChannel/$configPlatform.json',
    ];
    Response<dynamic>? response;
    Object? lastError;
    for (final url in urls) {
      try {
        final res = await _updateDio.get<dynamic>(
          url,
          queryParameters: {'t': DateTime.now().millisecondsSinceEpoch},
          options: Options(
            responseType: ResponseType.json,
            validateStatus: (_) => true,
            headers: {'Cache-Control': 'no-cache'},
          ),
        );
        response = res;
        if (res.statusCode == 200) break;
      } on DioException catch (error) {
        lastError = error;
      }
    }
    if (response == null) {
      final reason = lastError is DioException ? lastError.message?.trim() : null;
      throw TbApiException(
        'network_error',
        reason == null || reason.isEmpty ? '网络连接失败' : '网络连接失败：$reason',
      );
    }
    final rawData = response.data;
    Map<String, dynamic>? data;
    if (rawData is Map) {
      data = Map<String, dynamic>.from(rawData);
    } else if (rawData is String) {
      try {
        final decoded = jsonDecode(rawData);
        if (decoded is Map) {
          data = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        data = null;
      }
    }
    if (response.statusCode != 200 || data == null) {
      throw TbApiException(
        'update_check_failed',
        '检查更新失败（HTTP ${response.statusCode ?? '未知'}）',
      );
    }
    final parsed = TbUpdateResult.fromJson(data);
    final latestVersion = parsed.latest.version.trim();
    final hasUpdate =
        latestVersion.isNotEmpty &&
        _compareVersions(latestVersion, current) > 0;
    return TbUpdateResult(
      channel: targetChannel,
      platform: targetPlatform,
      latest: TbUpdateLatest(
        version: latestVersion.isEmpty ? current : latestVersion,
        build: parsed.latest.build > 0 ? parsed.latest.build : build,
        publishedAt: parsed.latest.publishedAt,
        changelog: parsed.latest.changelog,
        hasUpdate: hasUpdate,
        force: hasUpdate && parsed.latest.force,
      ),
      assets: parsed.assets,
    );
  }

  static final Dio _updateDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 20),
    ),
  );

  static int _compareVersions(String left, String right) {
    List<int> parse(String value) {
      final core = value.trim().split('+').first.split('-').first;
      final parts = core
          .split('.')
          .map((part) => int.tryParse(part.trim()) ?? 0)
          .toList();
      while (parts.length < 3) {
        parts.add(0);
      }
      return parts;
    }

    final a = parse(left);
    final b = parse(right);
    for (var i = 0; i < 3; i++) {
      final diff = a[i].compareTo(b[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  /// 问题反馈（附件先传中育 OSS，这里只传 URL）
  static Future<Map<String, dynamic>> reportProblem({
    required String tbtoken,
    required String content,
    List<String> attachments = const <String>[],
    String contact = '',
    String version = '',
    String platform = '',
  }) {
    return request(
      'POST',
      '/v2/Application/Feedback/ProblemReport',
      params: {'tbtoken': tbtoken},
      body: {
        'content': content,
        'attachments': attachments,
        'contact': contact,
        'version': version,
        'platform': platform,
      },
    );
  }
}
