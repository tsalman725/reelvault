import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds the ReelVault server running on a PC on the same Wi-Fi.
///
/// Must match `backend/app/discovery.py`.
class PcServerFinder {
  PcServerFinder({
    this.port = 18766,
    this.targets,
    this.timeout = const Duration(seconds: 3),
  });

  static const String _question = 'REELVAULT_DISCOVER_V1';
  static final RegExp _answer = RegExp(r'^REELVAULT_SERVER_V1 (\d{1,5})$');

  final int port;
  final Duration timeout;

  /// Addresses to ask. Defaults to everyone on the local network.
  final List<InternetAddress>? targets;

  /// Returns the server's address, or null if no PC answers in time.
  Future<String?> find() async {
    final found = Completer<String?>();
    final sockets = <RawDatagramSocket>[];
    Timer? repeat;
    try {
      // Dart closes a socket after a failed send, so each target gets its own.
      final asks = <void Function()>[];
      for (final target in targets ?? await _broadcastAddresses()) {
        final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        sockets.add(socket);
        socket.broadcastEnabled = true;
        socket.listen(
          (_) => _readAnswer(socket, found),
          onError: (Object _) {},
        );
        asks.add(() => _ask(socket, target));
      }

      void askAll() {
        for (final ask in asks) {
          ask();
        }
      }

      askAll();
      // Wi-Fi often drops broadcasts, so ask more than once.
      repeat = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => askAll(),
      );
      return await found.future.timeout(timeout, onTimeout: () => null);
    } on SocketException {
      return null;
    } finally {
      repeat?.cancel();
      for (final socket in sockets) {
        socket.close();
      }
    }
  }

  void _ask(RawDatagramSocket socket, InternetAddress target) {
    try {
      socket.send(ascii.encode(_question), target, port);
    } on SocketException {
      return;
    }
  }

  void _readAnswer(RawDatagramSocket socket, Completer<String?> found) {
    final datagram = socket.receive();
    if (datagram == null || found.isCompleted) return;
    final text = ascii.decode(datagram.data, allowInvalid: true);
    final serverPort = _answer.firstMatch(text)?.group(1);
    if (serverPort != null) {
      found.complete('http://${datagram.address.address}:$serverPort');
    }
  }

  Future<List<InternetAddress>> _broadcastAddresses() async {
    final addresses = {'255.255.255.255'};
    final interfaces =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    for (final network in interfaces) {
      for (final address in network.addresses) {
        // Some routers only pass on broadcasts sent to the home network itself.
        final parts = address.address.split('.');
        addresses.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
    return addresses.map(InternetAddress.new).toList();
  }
}
