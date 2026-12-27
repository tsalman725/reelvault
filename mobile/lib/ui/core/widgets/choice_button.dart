import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A rectangular choice, filled with ink when it is the selected one.
class ChoiceButton extends StatelessWidget {
  const ChoiceButton({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onPressed,
    this.detail,
    this.idleColor,
  });

  final String label;
  final String? detail;
  final bool isSelected;
  final VoidCallback onPressed;
  final Color? idleColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = isSelected ? colors.ground : colors.ink;
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? colors.ink : idleColor ?? colors.ground,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: detail == null ? 44 : 64),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: detail == null ? 14 : 4,
                vertical: 6,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: detail == null ? 14 : 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: foreground, fontSize: 12.5),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
