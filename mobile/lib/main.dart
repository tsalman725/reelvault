import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/repositories/reel_repository.dart';
import 'data/services/background_download_service.dart';
import 'data/services/download_history_service.dart';
import 'data/services/open_request_service.dart';
import 'data/services/reel_extractor_service.dart';
import 'data/services/settings_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/library/view_models/library_view_model.dart';
import 'ui/features/library/views/library_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final settingsService = SettingsService();
  final initialThemeMode = await settingsService.loadThemeMode();
  runApp(
    ReelVaultApp(
      settingsService: settingsService,
      initialThemeMode: initialThemeMode,
    ),
  );
}

class ReelVaultApp extends StatefulWidget {
  const ReelVaultApp({
    super.key,
    required this.settingsService,
    required this.initialThemeMode,
  });

  final SettingsService settingsService;
  final ThemeMode initialThemeMode;

  @override
  State<ReelVaultApp> createState() => _ReelVaultAppState();
}

class _ReelVaultAppState extends State<ReelVaultApp> {
  late final ValueNotifier<ThemeMode> _themeMode =
      ValueNotifier(widget.initialThemeMode);
  final ReelExtractorService _extractorService = ReelExtractorService();
  final OpenRequestService _openRequestService = OpenRequestService();
  late final LibraryViewModel _viewModel = LibraryViewModel(
    repository: DefaultReelRepository(
      extractorService: _extractorService,
      settingsService: widget.settingsService,
      historyService: DownloadHistoryService(),
    ),
    backgroundService: BackgroundDownloadService(),
  );

  void _changeThemeMode(ThemeMode mode) {
    _themeMode.value = mode;
    widget.settingsService.saveThemeMode(mode);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _extractorService.dispose();
    _themeMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _themeMode,
      builder: (context, themeMode, _) => MaterialApp(
        title: 'ReelVault',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        home: LibraryView(
          viewModel: _viewModel,
          openRequestService: _openRequestService,
          themeMode: _themeMode,
          onThemeModeChanged: _changeThemeMode,
        ),
      ),
    );
  }
}
