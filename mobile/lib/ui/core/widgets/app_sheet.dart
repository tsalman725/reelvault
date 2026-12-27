import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Shows [builder] in a sheet that slides up from the bottom.
Future<void> showAppSheet(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
      // Keeps Android's navigation buttons visible on a light sheet.
      value: AppTheme.overlayStyle(Theme.of(context).brightness),
      child: builder(context),
    ),
  );
}
