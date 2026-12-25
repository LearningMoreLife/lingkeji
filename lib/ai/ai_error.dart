import 'dart:async';
import 'dart:io';

/// AI 请求可能失败的类别；界面据此给一句人话，不把原始异常抛给用户。
enum AiErrorKind {
  notConfigured,
  invalidBaseUrl,
  auth,
  insufficientBalance,
  rateLimited,
  badEndpoint,
  badRequest,
  server,
  network,
  timeout,
  emptyResponse,
  badResponse,
  cancelled,
  unknown,
}

class AiException implements Exception {
  const AiException(this.kind, {this.statusCode, this.detail});

  final AiErrorKind kind;
  final int? statusCode;

  /// 服务商返回的错误说明，只用于调试输出，不展示给用户。
  final String? detail;

  /// 把 HTTP 状态码映射成用户能看懂的错误类别。
  factory AiException.fromStatus(int statusCode, {String? detail}) {
    final AiErrorKind kind;
    switch (statusCode) {
      case 401:
      case 403:
        kind = AiErrorKind.auth;
      case 402:
        kind = AiErrorKind.insufficientBalance;
      case 404:
      case 405:
        kind = AiErrorKind.badEndpoint;
      case 408:
      case 504:
        kind = AiErrorKind.timeout;
      case 429:
        kind = AiErrorKind.rateLimited;
      case 400:
      case 413:
      case 422:
        kind = AiErrorKind.badRequest;
      default:
        kind = statusCode >= 500 ? AiErrorKind.server : AiErrorKind.unknown;
    }
    return AiException(kind, statusCode: statusCode, detail: detail);
  }

  /// 把网络层/解析层异常归一成 [AiException]。
  static AiException fromError(Object error) {
    if (error is AiException) return error;
    if (error is TimeoutException) {
      return const AiException(AiErrorKind.timeout);
    }
    if (error is SocketException ||
        error is HandshakeException ||
        error is TlsException ||
        error is HttpException) {
      return const AiException(AiErrorKind.network);
    }
    if (error is FormatException) {
      return const AiException(AiErrorKind.badResponse);
    }
    return const AiException(AiErrorKind.unknown);
  }

  /// 错误卡片上的短标题。
  String get title {
    switch (kind) {
      case AiErrorKind.notConfigured:
        return '还没有配置模型';
      case AiErrorKind.invalidBaseUrl:
        return '接口地址无效';
      case AiErrorKind.auth:
        return 'API Key 无效';
      case AiErrorKind.insufficientBalance:
        return '账户余额不足';
      case AiErrorKind.rateLimited:
        return '请求被限流';
      case AiErrorKind.badEndpoint:
        return '接口地址或模型名不对';
      case AiErrorKind.badRequest:
        return '请求参数有误';
      case AiErrorKind.server:
        return '服务商暂时不可用';
      case AiErrorKind.network:
        return '网络连接失败';
      case AiErrorKind.timeout:
        return '连接超时';
      case AiErrorKind.emptyResponse:
      case AiErrorKind.badResponse:
        return '模型返回异常';
      case AiErrorKind.cancelled:
        return '已取消';
      case AiErrorKind.unknown:
        return '解读失败';
    }
  }

  /// 给用户看的完整说明：说清原因 + 下一步怎么办。
  String get userMessage {
    switch (kind) {
      case AiErrorKind.notConfigured:
        return '还没有配置 AI 模型，请先到「我的 → AI 解读」填入接口地址和 API Key。';
      case AiErrorKind.invalidBaseUrl:
        return '接口地址无效：请填写以 https:// 开头的地址（本机地址可用 http://）。';
      case AiErrorKind.auth:
        return 'API Key 无效或已过期，请到设置里检查后重试。';
      case AiErrorKind.insufficientBalance:
        return '模型服务商账户余额不足，请充值后重试。';
      case AiErrorKind.rateLimited:
        return '请求太频繁，已被服务商限流，请稍等片刻再试。';
      case AiErrorKind.badEndpoint:
        return '接口地址或模型名不对，请到设置里检查地址，或点「获取模型」重新选择。';
      case AiErrorKind.badRequest:
        return '服务商认为请求参数有误，请检查模型名是否选对。';
      case AiErrorKind.server:
        return '模型服务商繁忙或暂时不可用，请稍后重试。';
      case AiErrorKind.network:
        return '网络连接失败，请检查网络后重试。';
      case AiErrorKind.timeout:
        return '连接模型超时，请检查网络或稍后重试。';
      case AiErrorKind.emptyResponse:
        return '模型没有返回可读内容，请重试。';
      case AiErrorKind.badResponse:
        return '模型返回的数据无法解析，请稍后重试。';
      case AiErrorKind.cancelled:
        return '已取消解读。';
      case AiErrorKind.unknown:
        return '解读失败，请稍后重试。';
    }
  }

  @override
  String toString() {
    final String status = statusCode == null ? '' : ' status=$statusCode';
    final String extra = detail == null ? '' : ' detail=$detail';
    return 'AiException(${kind.name}$status$extra)';
  }
}