import 'package:flutter/material.dart';

import 'data/repositories/reel_repository.dart';
import 'data/services/background_download_service.dart';
import 'data/services/download_history_service.dart';
import 'data/services/reel_extractor_service.dart';
import 'data/services/settings_service.dart';
import 'data/services/share_intent_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/home/view_models/home_view_model.dart';
import 'ui/features/home/views/home_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  late ThemeMode _themeMode;
  late final ReelExtractorService _extractorService;
  late final HomeViewModel _homeViewModel;
  late final ShareIntentService _shareIntentService;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    _extractorService = ReelExtractorService();
    final repository = DefaultReelRepository(
      extractorService: _extractorService,
      settingsService: widget.settingsService,
      historyService: DownloadHistoryService(),
    );
    _homeViewModel = HomeViewModel(
      repository: repository,
      backgroundService: BackgroundDownloadService(),
    );
    _shareIntentService = ShareIntentService();
  }

  Future<void> _handleThemeModeChanged(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    await widget.settingsService.saveThemeMode(mode);
  }

  @override
  void dispose() {
    _homeViewModel.dispose();
    _extractorService.dispose();
    _shareIntentService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ReelVault',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _themeMode,
      home: HomeView(
        viewModel: _homeViewModel,
        shareIntentService: _shareIntentService,
        currentThemeMode: _themeMode,
        onThemeModeChanged: _handleThemeModeChanged,
      ),
    );
  }
}
