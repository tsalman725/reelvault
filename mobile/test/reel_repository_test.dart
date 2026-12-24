import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reelvault/data/repositories/reel_repository.dart';
import 'package:reelvault/data/services/download_history_service.dart';
import 'package:reelvault/data/services/pc_server_finder.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
import 'package:reelvault/data/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const cloud = 'https://cloud.example.com';
const youtubeLink = 'https://youtu.be/aqz-KE-bpKQ';
const reelLink = 'https://www.instagram.com/reel/AAA/';

class FakeFinder extends PcServerFinder {
  FakeFinder(this.address);

  final String? address;
  int searches = 0;

  @override
  Future<String?> find() async {
    searches++;
    return address;
  }
}

void main() {
  final requests = <String>[];
  var pcIsOn = true;
  late FakeFinder finder;
  late SettingsService settings;

  Future<DefaultReelRepository> createRepository({
    String pc = '',
    String? pcOnWifi,
  }) async {
    SharedPreferences.setMockInitialValues({});
    requests.clear();
    finder = FakeFinder(pcOnWifi);
    settings = SettingsService();
    await settings.saveServerUrl(cloud);
    await settings.saveYoutubeServerUrl(pc);
    final client = MockClient((request) async {
      if (!pcIsOn && request.url.host == '192.168.0.10') {
        throw http.ClientException('Connection refused');
      }
      requests.add('${request.url.origin}${request.url.path}');
      return http.Response(jsonEncode({'status': 'ok', 'title': 'Demo'}), 200);
    });
    return DefaultReelRepository(
      extractorService: ReelExtractorService(httpClient: client),
      settingsService: settings,
      historyService: DownloadHistoryService(),
      pcServerFinder: finder,
    );
  }

  setUp(() => pcIsOn = true);

  test('sends only YouTube links to the PC', () async {
    final repository = await createRepository(pc: '192.168.0.10:8000');

    await repository.fetchReelPreview(reelLink);
    expect(requests, ['$cloud/api/v1/extract']);

    requests.clear();
    await repository.fetchReelPreview(youtubeLink);
    expect(requests, [
      'http://192.168.0.10:8000/health',
      'http://192.168.0.10:8000/api/v1/extract',
    ]);
    expect(finder.searches, 0);
  });

  test('uses the cloud server for YouTube when no PC is found', () async {
    final repository = await createRepository();
    await repository.fetchReelPreview(youtubeLink);
    expect(requests, ['$cloud/api/v1/extract']);
  });

  test('explains when the PC cannot be reached', () async {
    final repository = await createRepository(pc: '192.168.0.10:8000');
    pcIsOn = false;
    await expectLater(
      repository.fetchReelPreview(youtubeLink),
      throwsA(predicate((e) => '$e'.contains('Could not find your PC'))),
    );
    expect(requests, isEmpty);
  });

  test('finds the PC the first time and remembers it', () async {
    const pc = 'http://192.168.0.20:18765';
    final repository = await createRepository(pcOnWifi: pc);

    await repository.fetchReelPreview(youtubeLink);
    expect(requests.last, '$pc/api/v1/extract');
    expect(await settings.loadYoutubeServerUrl(), pc);

    await repository.fetchReelPreview(youtubeLink);
    expect(finder.searches, 1);
  });

  test('finds the PC again after its address changes', () async {
    const newPc = 'http://10.0.0.5:18765';
    final repository =
        await createRepository(pc: '192.168.0.10:8000', pcOnWifi: newPc);
    pcIsOn = false;

    await repository.fetchReelPreview(youtubeLink);
    expect(requests.last, '$newPc/api/v1/extract');
    expect(await settings.loadYoutubeServerUrl(), newPc);
  });

  test('uses http for home network addresses and https elsewhere', () {
    expect(
      SettingsService.normalizeBaseUrl(' 192.168.0.10:8000/ '),
      'http://192.168.0.10:8000',
    );
    expect(
      SettingsService.normalizeBaseUrl('172.20.1.2:8000'),
      'http://172.20.1.2:8000',
    );
    expect(
      SettingsService.normalizeBaseUrl('api.example.com'),
      'https://api.example.com',
    );
    expect(SettingsService.normalizeBaseUrl(''), '');
  });
}
