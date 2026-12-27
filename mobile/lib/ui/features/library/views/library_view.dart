import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/services/open_request_service.dart';
import '../../../../domain/models/download_job.dart';
import '../../../../domain/models/library_query.dart';
import '../../../../domain/models/saved_clip.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/choice_button.dart';
import '../../clip/views/clip_view.dart';
import '../../settings/views/settings_sheet.dart';
import '../view_models/library_view_model.dart';
import 'widgets/clip_cover.dart';
import 'widgets/clip_tile.dart';
import 'widgets/job_sheet.dart';
import 'widgets/save_sheet.dart';
import 'widgets/server_status.dart';

class LibraryView extends StatefulWidget {
  const LibraryView({
    super.key,
    required this.viewModel,
    required this.openRequestService,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final LibraryViewModel viewModel;
  final OpenRequestService openRequestService;
  final ValueNotifier<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  bool _isSaveSheetOpen = false;

  LibraryViewModel get _viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewModel.addListener(_showNotice);
    widget.openRequestService.setRequestHandler(_handleOpenRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleOpenRequest();
      _refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _viewModel.removeListener(_showNotice);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_viewModel.collectQuickSaves());
    _refresh();
  }

  void _refresh() {
    unawaited(_viewModel.checkServers());
    unawaited(_checkClipboard());
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted) _viewModel.inspectClipboardText(data?.text);
    } on PlatformException {
      return;
    }
  }

  void _showNotice() {
    final notice = _viewModel.takeNotice();
    if (notice == null) return;
    final undo = notice.undo;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(notice.text),
          // Gone just before the view model stops offering undo.
          duration: _viewModel.undoTime - const Duration(milliseconds: 500),
          persist: false,
          action: undo == null
              ? null
              : SnackBarAction(label: 'Undo', onPressed: undo),
        ),
      );
  }

  /// Opens what the share card or another app asked for.
  Future<void> _handleOpenRequest() async {
    final request = await widget.openRequestService.take();
    await _viewModel.ready;
    final clipId = request.clipId;
    if (clipId != null) {
      await _viewModel.collectQuickSaves();
      final clip = _viewModel.clipById(clipId);
      if (clip != null && mounted) {
        Navigator.popUntil(context, (route) => route.isFirst);
        _openClip(clip);
      }
    } else if (request.link != null && mounted) {
      if (!_isSaveSheetOpen) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
      unawaited(_openSaveSheet(request.link));
    }
  }

  Future<void> _pasteLink() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    _viewModel.inspectClipboardText(text);
    if (!mounted) return;
    // Without a usable link, the sheet asks for one instead of showing an error.
    await _openSaveSheet(_viewModel.copiedLink);
  }

  Future<void> _openSaveSheet(String? text) async {
    unawaited(_viewModel.startSaving(text));
    if (_isSaveSheetOpen) return;
    _isSaveSheetOpen = true;
    await _showSheet(
      SaveSheet(
        viewModel: _viewModel,
        onWatch: (clip) {
          Navigator.pop(context);
          _openClip(clip);
        },
      ),
    );
    _isSaveSheetOpen = false;
    _viewModel.cancelSaving();
  }

  Future<void> _showSheet(Widget sheet) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => sheet,
    );
  }

  void _openClip(SavedClip clip) {
    FocusScope.of(context).unfocus();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ClipView(viewModel: _viewModel, clipId: clip.id),
      ),
    );
  }

  void _openStatus() {
    _showSheet(
      ServerStatusSheet(
        viewModel: _viewModel,
        onOpenSettings: () {
          Navigator.pop(context);
          _openSettings();
        },
      ),
    );
  }

  void _openSettings() {
    _showSheet(
      SettingsSheet(
        viewModel: _viewModel,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle(Theme.of(context).brightness),
      child: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          final query = _viewModel.query;
          // Back would close the app and end its downloads, so hide it instead.
          return PopScope(
            canPop: !_viewModel.hasPendingDownloads && query.showsEverything,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (!query.showsEverything) {
                _searchController.clear();
                _viewModel
                  ..search('')
                  ..showFilter(LibraryFilter.all);
              } else {
                _viewModel.moveAppToBackground();
              }
            },
            child: Scaffold(
              body: _buildLibrary(context),
              bottomNavigationBar: _Dock(
                copiedLink: _viewModel.copiedLink,
                onSettings: _openSettings,
                onPaste: _pasteLink,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLibrary(BuildContext context) {
    final query = _viewModel.query;
    final clips = _viewModel.visibleClips;
    final jobs =
        query.showsEverything ? _viewModel.jobs : const <DownloadJob>[];
    final collections = _viewModel.collections;
    final isLibraryEmpty = _viewModel.clips.isEmpty;
    const side = EdgeInsets.symmetric(horizontal: 16);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 0),
            sliver: SliverToBoxAdapter(child: _buildHeader()),
          ),
          if (!isLibraryEmpty) ...[
            SliverPadding(
              padding: side.copyWith(top: 8),
              sliver: SliverToBoxAdapter(child: _buildSearch(context)),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(top: 12),
              sliver: SliverToBoxAdapter(child: _buildFilters(context)),
            ),
          ],
          if (query.showsEverything && collections.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.only(top: 14),
              sliver: SliverToBoxAdapter(
                child: _CollectionRow(
                  viewModel: _viewModel,
                  collections: collections,
                ),
              ),
            ),
          if (clips.isEmpty && jobs.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyMessage(isLibraryEmpty: isLibraryEmpty),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  const gap = 8.0;
                  final width = constraints.crossAxisExtent;
                  final columns = (width / 150).ceil().clamp(3, 8);
                  final tileWidth = (width - gap * (columns - 1)) / columns;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: gap,
                      mainAxisSpacing: 14,
                      mainAxisExtent: ClipTile.heightFor(context, tileWidth),
                    ),
                    itemCount: jobs.length + clips.length,
                    itemBuilder: (context, index) {
                      if (index < jobs.length) {
                        final job = jobs[index];
                        return JobTile(
                          key: ValueKey('job ${job.id}'),
                          job: job,
                          onTap: () => _showSheet(
                            JobSheet(viewModel: _viewModel, job: job),
                          ),
                        );
                      }
                      final clip = clips[index - jobs.length];
                      return ClipTile(
                        key: ValueKey(clip.id),
                        viewModel: _viewModel,
                        clip: clip,
                        onTap: () => _openClip(clip),
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'ReelVault',
            style: TextStyle(
              fontFamily: AppTheme.labelFont,
              fontSize: 29,
              height: 1.1,
              letterSpacing: -0.4,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        ServerStatusButton(viewModel: _viewModel, onPressed: _openStatus),
      ],
    );
  }

  Widget _buildSearch(BuildContext context) {
    final colors = AppColors.of(context);
    return TextField(
      controller: _searchController,
      onChanged: _viewModel.search,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        fillColor: colors.surface,
        hintText: 'Search title or creator',
        prefixIcon: Icon(Icons.search_rounded, color: colors.mutedInk),
        suffixIcon: _viewModel.query.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _searchController.clear();
                  _viewModel.search('');
                },
              ),
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final query = _viewModel.query;
    final surface = AppColors.of(context).surface;
    final collection = query.collection;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 8,
        children: [
          if (collection != null)
            ChoiceButton(
              label: collection,
              isSelected: true,
              onPressed: () => _viewModel.showCollection(null),
            ),
          for (final filter in LibraryFilter.values)
            ChoiceButton(
              label: filter.label,
              isSelected: collection == null && filter == query.filter,
              idleColor: surface,
              onPressed: () => _viewModel.showFilter(filter),
            ),
        ],
      ),
    );
  }
}

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({required this.viewModel, required this.collections});

  final LibraryViewModel viewModel;
  final List<ClipCollection> collections;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 10,
        children: [
          for (final collection in collections)
            _CollectionCard(viewModel: viewModel, collection: collection),
        ],
      ),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.viewModel, required this.collection});

  final LibraryViewModel viewModel;
  final ClipCollection collection;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final clips = collection.clips;
    final count = clips.length;
    return Material(
      color: colors.soft,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => viewModel.showCollection(collection.name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 18, 10),
          child: Row(
            children: [
              SizedBox(
                width: count > 1 ? 46 : 32,
                height: 52,
                child: Stack(
                  children: [
                    if (count > 1)
                      Positioned(left: 14, top: 0, child: _cover(clips[1])),
                    Positioned(
                      left: 0,
                      bottom: count > 1 ? 0 : 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: colors.soft,
                            width: 2,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                        ),
                        child: _cover(clips.first),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 68, maxWidth: 150),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      collection.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      count == 1 ? '1 clip' : '$count clips',
                      style: TextStyle(fontSize: 13, color: colors.mutedInk),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cover(SavedClip clip) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        width: 32,
        height: 44,
        child: ClipCover(viewModel: viewModel, clip: clip),
      ),
    );
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage({required this.isLibraryEmpty});

  final bool isLibraryEmpty;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isLibraryEmpty ? 'Your clips will live here' : 'No matching clips',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            isLibraryEmpty
                ? 'Copy a video link and tap Paste a link. Or tap Share in '
                    'Instagram, Facebook, X or YouTube, and choose ReelVault.'
                : 'Try another word, or tap All to see everything.',
            style: TextStyle(
              fontSize: 16,
              height: 1.4,
              color: AppColors.of(context).mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}

/// The bar at the bottom, within reach of a thumb.
class _Dock extends StatelessWidget {
  const _Dock({
    required this.copiedLink,
    required this.onSettings,
    required this.onPaste,
  });

  final String? copiedLink;
  final VoidCallback onSettings;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ColoredBox(
      color: colors.dock,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Settings',
                onPressed: onSettings,
                icon: const Icon(Icons.tune_rounded),
                style: IconButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: colors.dockButton,
                  fixedSize: const Size.square(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onPaste,
                  icon: const Icon(Icons.download_rounded),
                  label: Text(
                    copiedLink == null ? 'Paste a link' : 'Save copied link',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
