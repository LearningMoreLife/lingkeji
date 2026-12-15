import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/verification_status.dart';

Color verificationColor(VerificationStatus status) {
  switch (status) {
    case VerificationStatus.fulfilled:
      return const Color(0xFF2E7D4F);
    case VerificationStatus.pending:
      return const Color(0xFF6B7C7F);
    case VerificationStatus.notFulfilled:
      return const Color(0xFFB3413F);
  }
}

class VerificationDot extends StatelessWidget {
  const VerificationDot({super.key, required this.status});

  final VerificationStatus status;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: verificationColor(status),
          shape: BoxShape.circle,
        ),
        child: const SizedBox.square(dimension: 7),
      );
}

/// 应验状态分段选择：应验 / 待验证 / 不应验。
///
/// 窄屏和大字号下靠 [FittedBox] 缩到放得下，不把一行撑破。
class VerificationSelector extends StatelessWidget {
  const VerificationSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final VerificationStatus value;
  final ValueChanged<VerificationStatus> onChanged;

  /// 写库期间置为 false，避免连点产生并发写入。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final BorderRadius radius = BorderRadius.circular(kLingkeControlRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LingkeSurface.track(colors),
        borderRadius: radius,
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: <Widget>[
            for (final VerificationStatus status in VerificationStatus.values)
              Expanded(child: _buildSegment(context, status, radius)),
          ],
        ),
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    VerificationStatus status,
    BorderRadius radius,
  ) {
    final bool selected = status == value;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color accent = colors.brightness == Brightness.dark
        ? Color.lerp(verificationColor(status), Colors.white, 0.45)!
        : verificationColor(status);
    return Semantics(
      button: true,
      selected: selected,
      label: status.label,
      excludeSemantics: true,
      child: Material(
        color: selected ? LingkeSurface.trackSelected(colors) : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: ValueKey<String>('verification-${status.name}'),
          borderRadius: radius,
          onTap: enabled && !selected ? () => onChanged(status) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      VerificationDot(status: status),
                      const SizedBox(width: 6),
                      Text(
                        status.label,
                        maxLines: 1,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                          color: selected ? accent : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
