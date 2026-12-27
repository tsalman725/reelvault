import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/domain/models/download_job.dart';
import 'package:reelvault/domain/models/library_query.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/ui/features/library/view_models/library_view_model.dart';

import 'support/fake_reel_repository.dart';

void main() {
  Future<LibraryViewModel> createViewModel(FakeReelRepository repo) async {
    final vm = LibraryViewModel(
      repository: repo,
      undoTime: const Duration(milliseconds: 40),
    );
    addTearDown(vm.dispose);
    await vm.ready;
    await pumpEventQueue();
    return vm;
  }

  Future<void> saveLink(LibraryViewModel vm, String url) async {
    await vm.startSaving(url);
    vm.save();
    await pumpEventQueue();
  }

  group('saving a link', () {
    test('goes from link to saved clip', () async {
      final repo = FakeReelRepository();
      final vm = await createViewModel(repo);

      await vm.startSaving('Look at this $reelA');
      expect(vm.saveStep, SaveStep.ready);
      expect(vm.preview?.platform, ReelPlatform.instagram);

      vm
        ..chooseOption(DownloadOption.p720)
        ..chooseCollection('Football')
        ..save();
      await pumpEventQueue();

      expect(repo.startedOptions, [DownloadOption.p720]);
      expect(vm.jobs, isEmpty);
      expect(vm.clips.single.collection, 'Football');
      expect(repo.storedClips.length, 1);
      expect(vm.takeNotice()?.text, 'Saved to Football');
    });

    test('remembers the choices and passes them to the share card', () async {
      final repo = FakeReelRepository();
      final vm = await createViewModel(repo);

      vm
        ..chooseOption(DownloadOption.mp3)
        ..setSavesSharedLinksDirectly(false);
      await pumpEventQueue();

      expect(repo.storedPreferences.option, DownloadOption.mp3);
      expect(repo.syncedPreferences?.savesSharedLinksDirectly, isFalse);
    });

    test('explains links it cannot use, and server problems', () async {
      final repo = FakeReelRepository(failFetch: true);
      final vm = await createViewModel(repo);

      await vm.startSaving('https://example.com/video');
      expect(vm.saveStep, SaveStep.failed);
      expect(vm.saveError, contains('not a Facebook'));

      await vm.startSaving(reelA);
      expect(vm.saveError, 'This video is unavailable.');
      expect(vm.link, reelA);
    });

    test('ignores a preview that arrives after cancelling', () async {
      final repo = FakeReelRepository()..holdFetch = Completer<void>();
      final vm = await createViewModel(repo);

      final fetching = vm.startSaving(reelA);
      expect(vm.saveStep, SaveStep.fetching);
      vm.cancelSaving();
      repo.holdFetch!.complete();
      await fetching;

      expect(vm.saveStep, SaveStep.enterLink);
      expect(vm.preview, isNull);
    });

    test('notices a clip that is already saved in the same form', () async {
      final clip = savedClip('1', sourceUrl: reelA);
      final vm = await createViewModel(FakeReelRepository(clips: [clip]));

      await vm.startSaving(reelA);
      expect(vm.alreadySaved?.id, '1');

      vm.chooseOption(DownloadOption.mp3);
      expect(vm.alreadySaved, isNull);
    });

    test('offers a copied link until it is used', () async {
      final vm = await createViewModel(FakeReelRepository());

      vm.inspectClipboardText('nothing here');
      expect(vm.copiedLink, isNull);
      vm.inspectClipboardText(reelA);
      expect(vm.copiedLink, reelA);

      await vm.startSaving(vm.copiedLink);
      vm.inspectClipboardText(reelA);
      expect(vm.copiedLink, isNull);
    });
  });

  group('downloads', () {
    test('run one at a time', () async {
      final repo = FakeReelRepository(holdDownloads: true);
      final vm = await createViewModel(repo);

      await saveLink(vm, reelA);
      await saveLink(vm, reelB);
      expect(repo.startedUrls, [reelA]);
      expect(vm.jobs.map((job) => job.status), [
        DownloadJobStatus.downloading,
        DownloadJobStatus.queued,
      ]);

      repo.heldDownloads.first.complete();
      await pumpEventQueue();
      expect(repo.startedUrls, [reelA, reelB]);

      repo.heldDownloads.last.complete();
      await pumpEventQueue();
      expect(vm.hasPendingDownloads, isFalse);
      expect(vm.clips.length, 2);
    });

    test('move on to the next one after a cancel', () async {
      final repo = FakeReelRepository(holdDownloads: true);
      final vm = await createViewModel(repo);

      await saveLink(vm, reelA);
      await saveLink(vm, reelB);
      vm.cancelJob(vm.jobs.first);
      await pumpEventQueue();

      expect(vm.jobs.single.metadata.sourceUrl, reelB);
      expect(vm.clips, isEmpty);
    });

    test('ignore a link that is already in the queue', () async {
      final vm =
          await createViewModel(FakeReelRepository(holdDownloads: true));

      await saveLink(vm, reelA);
      await saveLink(vm, reelA);
      expect(vm.jobs.length, 1);
      expect(vm.takeNotice()?.text, 'This is already being saved');
    });

    test('can be retried after a failure', () async {
      final repo = FakeReelRepository(failDownload: true);
      final vm = await createViewModel(repo);

      await saveLink(vm, reelA);
      expect(vm.jobs.single.status, DownloadJobStatus.failed);
      expect(vm.jobs.single.statusText, 'Download failed.');

      repo.failDownload = false;
      vm.retryJob(vm.jobs.single);
      await pumpEventQueue();
      expect(vm.jobs, isEmpty);
      expect(vm.clips.length, 1);
    });
  });

  group('library', () {
    test('filters by site and collection', () async {
      final vm = await createViewModel(
        FakeReelRepository(
          clips: [
            savedClip('1', collection: 'Travel'),
            savedClip('2', platform: ReelPlatform.x, collection: 'Travel'),
            savedClip('3', platform: ReelPlatform.x),
          ],
        ),
      );

      vm.showFilter(LibraryFilter.x);
      expect(vm.visibleClips.map((c) => c.id), ['2', '3']);
      vm.showCollection('Travel');
      expect(vm.visibleClips.map((c) => c.id), ['1', '2']);
    });

    test('likes and moves clips, and keeps the changes', () async {
      final repo = FakeReelRepository(clips: [savedClip('1')]);
      final vm = await createViewModel(repo);

      await vm.toggleLike(vm.clips.single);
      await vm.moveToCollection(vm.clips.single, 'Food');
      expect(repo.storedClips.single.isLiked, isTrue);
      expect(vm.collections.single.name, 'Food');

      await vm.moveToCollection(vm.clips.single, null);
      expect(repo.storedClips.single.collection, isNull);
    });

    test('deletes a clip only once undo is no longer offered', () async {
      final repo =
          FakeReelRepository(clips: [savedClip('1'), savedClip('2')]);
      final vm = await createViewModel(repo);

      vm.deleteClip(vm.clips.first);
      expect(vm.clips.map((c) => c.id), ['2']);
      vm.takeNotice()!.undo!();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(vm.clips.length, 2);
      expect(repo.deletedIds, isEmpty);

      vm.deleteClip(vm.clips.first);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(repo.deletedIds, ['1']);
      expect(repo.storedClips.map((c) => c.id), ['2']);
    });

    test('collects clips saved from the share card once', () async {
      final repo = FakeReelRepository(clips: [savedClip('old', savedAt: 1)]);
      final vm = await createViewModel(repo);

      repo.waitingQuickSaves = [savedClip('shared', savedAt: 2)];
      await vm.collectQuickSaves();
      expect(vm.clips.map((c) => c.id), ['shared', 'old']);
      expect(repo.waitingQuickSaves, isEmpty);

      repo.waitingQuickSaves = [savedClip('shared', savedAt: 2)];
      await vm.collectQuickSaves();
      expect(vm.clips.length, 2);
    });

    test('reads missing lengths from the files', () async {
      final repo = FakeReelRepository(
        clips: [
          savedClip('1', durationSeconds: 0),
          savedClip('gone', durationSeconds: 0),
        ],
      )..fileDurations['1'] = 42;
      final vm = await createViewModel(repo);

      expect(vm.clips.map((c) => c.durationSeconds), [42, 0]);
      expect(repo.storedClips.first.durationSeconds, 42);
    });
  });

  group('servers', () {
    test('shows which ones can be used', () async {
      final repo = FakeReelRepository();
      final vm = await createViewModel(repo);

      await vm.checkServers();
      expect(vm.mainServer.connected, isTrue);
      expect(vm.youtubeServer.connected, isFalse);

      repo
        ..isCloudReachable = false
        ..pcOnWifi = 'http://192.168.0.10:18765';
      await vm.checkServers();
      expect(vm.mainServer.connected, isTrue, reason: 'checked a moment ago');

      await vm.checkServers(force: true);
      expect(vm.mainServer.connected, isFalse);
      expect(vm.mainServer.message, contains('internet connection'));
      expect(vm.youtubeServer.connected, isTrue);
      expect(vm.youtubeServer.url, 'http://192.168.0.10:18765');
    });

    test('the PC address can be found, saved and cleared', () async {
      final repo = FakeReelRepository();
      final vm = await createViewModel(repo);

      expect(await vm.findYoutubeServer(), isNull);
      expect(vm.youtubeServer.message, contains('No PC found'));

      await vm.saveAndTestYoutubeServer('http://192.168.0.10:18765');
      expect(vm.youtubeServer.connected, isTrue);

      await vm.saveAndTestYoutubeServer('');
      expect(vm.youtubeServer.connected, isFalse);
      expect(vm.youtubeServer.message, contains('look for your PC'));
      expect(vm.mainServer.url, repo.storedServerUrl);
    });
  });
}
