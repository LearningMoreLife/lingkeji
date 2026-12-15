/// 应验状态。
///
/// 数据库和备份文件使用固定编码 [code]，不依赖 Dart 枚举的声明顺序：
/// 0 = 应验，1 = 待验证，2 = 不应验。
enum VerificationStatus {
  fulfilled(0, '应验'),
  pending(1, '待验证'),
  notFulfilled(2, '不应验');

  const VerificationStatus(this.code, this.label);

  /// 写入 SQLite 和备份 JSON 的固定编码。
  final int code;

  /// 界面显示名称。
  final String label;

  /// 按固定编码严格还原，未知编码返回 null（备份校验用）。
  static VerificationStatus? tryFromCode(Object? value) {
    if (value is! int) return null;
    for (final VerificationStatus status in VerificationStatus.values) {
      if (status.code == value) return status;
    }
    return null;
  }

  /// 从数据库读取；异常历史值退回默认「待验证」。
  static VerificationStatus fromCode(Object? value) {
    return tryFromCode(value) ?? VerificationStatus.pending;
  }
}
