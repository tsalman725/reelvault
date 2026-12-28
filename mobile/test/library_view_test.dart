import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/services/open_request_service.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/ui/core/theme/app_theme.dart';
import 'package:reelvault/ui/features/library/view_models/library_view_model.dart';
import 'package:reelvault/ui/features/library/views/library_view.dart';

import 'support/fake_reel_repository.dart';

void main() {
  late FakeReelRepository repo;
  late LibraryViewModel viewModel;
  String? clipboard;
  Map<String, String?> openRequest = {};

  setUp(() {
    clipboard = null;
    openRequest = {};
    repo = FakeReelRepository(
      clips: [
        savedClip('boat', title: 'Sunset on the Padma', collection: 'Travel'),
        savedClip('goal', title: 'Last-minute winner', sourceUrl: reelA),
        savedClip('flute', title: 'Flute by the river', isAudio: true),
      ],
    );
  });

  Future<void> showLibrary(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    ThemeData? theme,
  }) async {
    // Created here rather than in setUp, so that it runs on the test's clock.
    viewModel = LibraryViewModel(repository: repo);
    tester.view
      ..physicalSize = size * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(viewModel.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' && clipboard != null
          ? {'text': clipboard}
          : null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.reelvault/open'),
      (call) async {
        final request = openRequest;
        openRequest = {};
        return request;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: LibraryView(
          viewModel: viewModel,
          openRequestService: OpenRequestService(),
          themeMode: ValueNotifier(ThemeMode.light),
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String title) => find.textContaining(title);

  testWidgets('searches the library', (tester) async {
    await showLibrary(tester);
    expect(tile('Sunset on the Padma'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'flute');
    await tester.pumpAndSettle();
    expect(tile('Sunset on the Padma'), findsNothing);
    expect(tile('Flute by the river'), findsOneWidget);
  });

  testWidgets('saves a copied link', (tester) async {
    clipboard = 'https://x.com/user/status/123';
    await showLibrary(tester);
    await tester.tap(find.text('Save copied link'));
    await tester.pumpAndSettle();
    expect(find.text('Demo clip'), findsOneWidget);

    await tester.tap(find.text('Save in 1080p'));
    await tester.pumpAndSettle();
    expect(viewModel.clips.first.platform, ReelPlatform.x);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('asks for a link when none was copied', (tester) async {
    await showLibrary(tester);
    await tester.tap(find.text('Paste a link'));
    await tester.pumpAndSettle();
    expect(find.text('Paste a video link'), findsOneWidget);
  });

  testWidgets('opens a clip, deletes it and brings it back', (tester) async {
    await showLibrary(tester);
    await tester.tap(tile('Sunset on the Padma'));
    await tester.pumpAndSettle();
    expect(find.text('demo_user, in Travel'), findsOneWidget);
    expect(find.text('Copy link'), findsNothing, reason: 'has no saved link');

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(tile('Sunset on the Padma'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(tile('Sunset on the Padma'), findsOneWidget);
    expect(repo.deletedIds, isEmpty);
  });

  testWidgets('plays a clip on the whole screen', (tester) async {
    const player = MethodChannel('com.reelvault/player');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      player,
      (call) async => call.method == 'open'
          ? {
              'textureId': 1,
              'width': 720,
              'height': 1280,
              'durationMs': 9000,
              'hasSound': false,
            }
          : null,
    );
    await showLibrary(tester);
    await tester.tap(tile('Last-minute winner'));
    await tester.pumpAndSettle();
    expect(find.text('This clip has no sound'), findsOneWidget);
    await tester.tap(find.byTooltip('Full screen'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Leave full screen'), findsOneWidget);

    await tester.tap(find.byTooltip('Leave full screen'));
    await tester.pumpAndSettle();
    expect(find.text('Last-minute winner'), findsOneWidget);
  });

  testWidgets('opens the clip the share card asks for', (tester) async {
    repo.waitingQuickSaves = [savedClip('shared', title: 'From the card')];
    openRequest = {'clipId': 'shared'};
    await showLibrary(tester);
    expect(find.text('From the card'), findsOneWidget);
    expect(find.byTooltip('Back to library'), findsOneWidget);
  });

  testWidgets('opens the save sheet for a shared link', (tester) async {
    openRequest = {'link': 'Look: $reelA'};
    await showLibrary(tester);
    expect(find.text('You already have this. Watch it'), findsOneWidget);
  });

  testWidgets('starts with instructions instead of an empty search',
      (tester) async {
    repo.storedClips = [];
    await showLibrary(tester);
    expect(find.text('Your clips will live here'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('explains the servers', (tester) async {
    await showLibrary(tester);
    Brightness? navigationIcons() =>
        SystemChrome.latestStyle?.systemNavigationBarIconBrightness;
    expect(navigationIcons(), Brightness.light, reason: 'on the dark dock');
    await tester.tap(find.text('Cloud'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ready for Instagram'), findsOneWidget);
    expect(find.textContaining('start the YouTube server'), findsOneWidget);
    expect(navigationIcons(), Brightness.dark, reason: 'on the white sheet');
  });

  // A layout that does not fit makes the test fail by itself.
  for (final (name, size, textScale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('large text', const Size(360, 740), 1.8),
    ('a phone on its side', const Size(844, 390), 1.0),
  ]) {
    testWidgets('fits $name', (tester) async {
      clipboard = 'https://x.com/user/status/123';
      await showLibrary(
        tester,
        size: size,
        textScale: textScale,
        theme: AppTheme.darkTheme,
      );
      await tester.tap(find.text('Save copied link'));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.text('Put it in')));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.text('Appearance')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        tile('Last-minute winner'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(tile('Last-minute winner'));
      await tester.pumpAndSettle();
      expect(find.text('Copy link'), findsOneWidget);
    });
  }
}
