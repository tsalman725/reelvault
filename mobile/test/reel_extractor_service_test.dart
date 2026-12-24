import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
import 'package:reelvault/domain/models/download_job.dart';

void main() {
  late HttpServer server;
  late Directory outputDir;
  late ReelExtractorService service;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    outputDir = await Directory.systemTemp.createTemp('reelvault_test');
    service = ReelExtractorService();
  });

  tearDown(() async {
    service.dispose();
    await server.close(force: true);
    await outputDir.delete(recursive: true);
  });

  Future<String> download(
    DownloadCancelToken token, {
    void Function(DownloadProgressEvent event)? onProgress,
  }) {
    return service.downloadReel(
      baseUrl: 'http://127.0.0.1:${server.port}',
      url: 'https://youtu.be/aqz-KE-bpKQ',
      outputDir: outputDir.path,
      cancelToken: token,
      onProgress: onProgress ?? (_) {},
    );
  }

  test('saves the file and reports progress', () async {
    server.listen((request) async {
      request.response.contentLength = 4096;
      request.response.add(List.filled(4096, 7));
      await request.response.close();
    });

    final events = <DownloadProgressEvent>[];
    final path = await download(DownloadCancelToken(), onProgress: events.add);

    expect(await File(path).length(), 4096);
    expect(events.last.progress, 1.0);
  });

  test('shows the server error message', () async {
    server.listen((request) async {
      request.response.statusCode = 422;
      request.response.write('{"detail": "This video is too long."}');
      await request.response.close();
    });

    await expectLater(
      download(DownloadCancelToken()),
      throwsA(predicate((e) => '$e'.contains('This video is too long.'))),
    );
  });

  test('can be cancelled while the server is preparing the file', () async {
    final token = DownloadCancelToken();
    server.listen((_) => token.cancel());

    await expectLater(
      download(token),
      throwsA(isA<DownloadCancelledException>()),
    );
  });

  test('cancelling mid-transfer stops it and deletes the partial file',
      () async {
    final token = DownloadCancelToken();
    server.listen((request) async {
      request.response.contentLength = 1000000;
      request.response.add(List.filled(200000, 7));
      await request.response.flush();
    });

    await expectLater(
      download(
        token,
        onProgress: (event) {
          if (event.progress != null) scheduleMicrotask(token.cancel);
        },
      ),
      throwsA(isA<DownloadCancelledException>()),
    );
    expect(outputDir.listSync(), isEmpty);
  });
}
