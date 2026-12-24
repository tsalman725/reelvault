import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/services/pc_server_finder.dart';

void main() {
  late RawDatagramSocket pc;
  late PcServerFinder finder;

  setUp(() async {
    pc = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    finder = PcServerFinder(
      port: pc.port,
      targets: [InternetAddress.loopbackIPv4],
      timeout: const Duration(milliseconds: 1200),
    );
  });

  tearDown(() => pc.close());

  void answerWith(String answer) {
    pc.listen((_) {
      final question = pc.receive();
      if (question == null) return;
      expect(ascii.decode(question.data), 'REELVAULT_DISCOVER_V1');
      pc.send(ascii.encode(answer), question.address, question.port);
    });
  }

  test('returns the address of the PC that answers', () async {
    answerWith('REELVAULT_SERVER_V1 18765');
    expect(await finder.find(), 'http://127.0.0.1:18765');
  });

  test('ignores answers from other programs', () async {
    answerWith('HELLO 1234');
    expect(await finder.find(), isNull);
  });

  test('returns null when no PC answers', () async {
    expect(await finder.find(), isNull);
  });
}
