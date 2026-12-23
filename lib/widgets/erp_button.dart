import 'dart:async';

import 'package:material_ui/material_ui.dart';

enum ErpButtonVariant { primary, secondary, outline, danger, success, ghost }

/// Unified professional button component for the entire Bathware ERP system
/// with built-in click-spam protection against accidental rapid double-clicks.
class ErpButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final ErpButtonVariant variant;
  final bool compact;
  final bool isLoading;
  final bool expand;
  final Duration spamCooldown;

  const ErpButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.variant = ErpButtonVariant.primary,
    this.compact = false,
    this.isLoading = false,
    this.expand = false,
    this.spamCooldown = const Duration(milliseconds: 450),
  });

  static ButtonThemeData? get legacyButtonTheme => null;

  static FilledButtonThemeData get filledButtonTheme => FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFFC4161C),
      foregroundColor: Colors.white,
      disabledBackgroundColor: const Color(0xFFE4E4E7),
      disabledForegroundColor: const Color(0xFFA1A1AA),
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    ),
  );

  static OutlinedButtonThemeData get outlinedButtonTheme =>
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF18181B),
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFD4D4D8)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      );

  static TextButtonThemeData get textButtonTheme => TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFFC4161C),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    ),
  );

  static ElevatedButtonThemeData get elevatedButtonTheme =>
      ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFC4161C),
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      );

  static SegmentedButtonThemeData get segmentedButtonTheme =>
      SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const Color(0xFFC4161C);
            }
            if (states.contains(WidgetState.hovered)) {
              return const Color(0xFFF4F4F5);
            }
            return Colors.white;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            if (states.contains(WidgetState.hovered)) {
              return const Color(0xFF111114);
            }
            return const Color(0xFF52525B);
          }),
          side: WidgetStateProperty.all(
            const BorderSide(color: Color(0xFFE4E4E7), width: 1),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          padding: WidgetStateProperty.all(
            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          textStyle: WidgetStateProperty.all(
            const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
          elevation: WidgetStateProperty.all(0),
        ),
      );

  static ChipThemeData get chipTheme => ChipThemeData(
    showCheckmark: false,
    backgroundColor: Colors.white,
    selectedColor: const Color(0xFFC4161C),
    disabledColor: const Color(0xFFF4F4F5),
    side: WidgetStateBorderSide.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return const BorderSide(color: Color(0xFFC4161C), width: 1);
      }
      if (states.contains(WidgetState.hovered)) {
        return const BorderSide(color: Color(0xFFD4D4D8), width: 1);
      }
      return const BorderSide(color: Color(0xFFE4E4E7), width: 1);
    }),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    labelStyle: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Color(0xFF27272A),
      letterSpacing: 0.1,
    ),
    secondaryLabelStyle: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Colors.white,
      letterSpacing: 0.1,
    ),
    iconTheme: const IconThemeData(size: 16, color: Color(0xFF71717A)),
  );

  @override
  State<ErpButton> createState() => _ErpButtonState();
}

class _ErpButtonState extends State<ErpButton> {
  Timer? _cooldownTimer;
  bool _coolingDown = false;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _handlePressed() {
    final cb = widget.onPressed;
    if (cb == null || widget.isLoading || _coolingDown) return;
    if (widget.spamCooldown > Duration.zero) {
      setState(() => _coolingDown = true);
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer(widget.spamCooldown, () {
        if (mounted) {
          setState(() => _coolingDown = false);
        }
      });
    }
    cb();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed =
        (widget.isLoading || widget.onPressed == null || _coolingDown)
        ? null
        : _handlePressed;
    final padding = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 9)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 12);
    final fontSize = widget.compact ? 12.5 : 13.5;
    final iconSize = widget.compact ? 16.0 : 18.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    );

    final Widget? leading = widget.isLoading
        ? SizedBox(
            width: iconSize - 2,
            height: iconSize - 2,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _foregroundColor(),
            ),
          )
        : (widget.icon != null ? Icon(widget.icon, size: iconSize) : null);

    Widget button;
    switch (widget.variant) {
      case ErpButtonVariant.primary:
      case ErpButtonVariant.secondary:
      case ErpButtonVariant.danger:
      case ErpButtonVariant.success:
        final style = FilledButton.styleFrom(
          backgroundColor: _backgroundColor(),
          foregroundColor: _foregroundColor(),
          elevation: 0,
          padding: padding,
          shape: shape,
          textStyle: textStyle,
        );
        button = leading != null
            ? FilledButton.icon(
                style: style,
                onPressed: effectiveOnPressed,
                icon: leading,
                label: Text(widget.label),
              )
            : FilledButton(
                style: style,
                onPressed: effectiveOnPressed,
                child: Text(widget.label),
              );
        break;

      case ErpButtonVariant.outline:
        final style = OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF334155),
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFCBD5E1)),
          padding: padding,
          shape: shape,
          textStyle: textStyle,
        );
        button = leading != null
            ? OutlinedButton.icon(
                style: style,
                onPressed: effectiveOnPressed,
                icon: leading,
                label: Text(widget.label),
              )
            : OutlinedButton(
                style: style,
                onPressed: effectiveOnPressed,
                child: Text(widget.label),
              );
        break;

      case ErpButtonVariant.ghost:
        final style = TextButton.styleFrom(
          foregroundColor: const Color(0xFF475569),
          padding: padding,
          shape: shape,
          textStyle: textStyle,
        );
        button = leading != null
            ? TextButton.icon(
                style: style,
                onPressed: effectiveOnPressed,
                icon: leading,
                label: Text(widget.label),
              )
            : TextButton(
                style: style,
                onPressed: effectiveOnPressed,
                child: Text(widget.label),
              );
        break;
    }

    if (widget.expand) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }

  Color _backgroundColor() {
    switch (widget.variant) {
      case ErpButtonVariant.primary:
        return const Color(0xFFC4161C);
      case ErpButtonVariant.secondary:
        return const Color(0xFFFEF2F2);
      case ErpButtonVariant.danger:
        return const Color(0xFFB91C1C);
      case ErpButtonVariant.success:
        return const Color(0xFF059669);
      case ErpButtonVariant.outline:
      case ErpButtonVariant.ghost:
        return Colors.white;
    }
  }

  Color _foregroundColor() {
    switch (widget.variant) {
      case ErpButtonVariant.primary:
      case ErpButtonVariant.danger:
      case ErpButtonVariant.success:
        return Colors.white;
      case ErpButtonVariant.secondary:
        return const Color(0xFFB91C1C);
      case ErpButtonVariant.outline:
      case ErpButtonVariant.ghost:
        return const Color(0xFF18181B);
    }
  }
}

class ErpSegmentedOption<T> {
  final T value;
  final String label;
  final IconData? icon;

  const ErpSegmentedOption({
    required this.value,
    required this.label,
    this.icon,
  });
}

/// Modern SaaS-style segmented control with an elevated active pill.
class ErpSegmentedControl<T> extends StatelessWidget {
  final List<ErpSegmentedOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const ErpSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F4F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((option) {
          final isSelected = option.value == selected;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onChanged(option.value),
                hoverColor: isSelected
                    ? Colors.transparent
                    : const Color(0xFFE4E4E7).withValues(alpha: 0.5),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: isSelected
                        ? const [
                            BoxShadow(
                              color: Color(0x14000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                            BoxShadow(
                              color: Color(0x0A000000),
                              blurRadius: 2,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (option.icon != null) ...[
                        Icon(
                          option.icon,
                          size: 15,
                          color: isSelected
                              ? const Color(0xFFC4161C)
                              : const Color(0xFF71717A),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: isSelected
                              ? const Color(0xFFC4161C)
                              : const Color(0xFF52525B),
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Sleek, modern filter/status chip matching the ERP design system.
class ErpFilterChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final Color? accentColor;
  final String? badgeText;

  const ErpFilterChip({
    super.key,
    required this.label,
    this.icon,
    required this.selected,
    required this.onSelected,
    this.accentColor,
    this.badgeText,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = accentColor ?? const Color(0xFFC4161C);
    final unselectedIconColor = accentColor ?? const Color(0xFF71717A);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onSelected(!selected),
        hoverColor: selected
            ? activeColor.withValues(alpha: 0.9)
            : const Color(0xFFF4F4F5),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? activeColor : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? activeColor : const Color(0xFFE4E4E7),
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: activeColor.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [
                    BoxShadow(
                      color: Color(0x08000000),
                      blurRadius: 2,
                      offset: Offset(0, 1),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : unselectedIconColor,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : const Color(0xFF27272A),
                  letterSpacing: 0.1,
                ),
              ),
              if (badgeText != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.22)
                        : activeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeText!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : activeColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable confirmation dialog before deleting or clearing records.
Future<bool> showErpDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFDC2626),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111114),
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 13.5,
              color: Color(0xFF475569),
              height: 1.4,
            ),
          ),
        ),
        actions: [
          ErpButton(
            label: 'Cancel',
            variant: ErpButtonVariant.outline,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          ErpButton(
            label: confirmLabel,
            variant: ErpButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      );
    },
  );
  return result == true;
}
