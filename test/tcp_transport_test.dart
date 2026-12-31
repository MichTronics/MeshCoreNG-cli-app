import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meshcli_ng/core/commands/mesh_commands.dart';
import 'package:meshcli_ng/core/models/connection_state.dart';
import 'package:meshcli_ng/core/packets/mesh_enums.dart';
import 'package:meshcli_ng/core/session/mesh_session.dart';
import 'package:meshcli_ng/core/transport/tcp/tcp_transport.dart';

void main() {
  late ServerSocket server;
  late TcpMeshTransport transport;

  setUp(() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    transport = TcpMeshTransport();
  });

  tearDown(() async {
    await transport.dispose();
    await server.close();
  });

  Future<Socket> connect() async {
    final accepted = server.first;
    final id = '127.0.0.1:${server.port}';
    await transport.connect(
        MeshDevice(id: id, name: id, type: MeshTransportType.tcp));
    final peer = await accepted;
    addTearDown(peer.destroy);
    return peer;
  }

  test('frames outbound payloads', () async {
    final peer = await connect();
    final received = peer.first;
    await transport.send(Uint8List.fromList([1, 2, 3]));
    expect(await received, [0x3c, 3, 0, 1, 2, 3]);
  });

  test('disconnect is the final state, even when the peer closes', () async {
    final peer = await connect();
    final states = <MeshConnectionStatus>[];
    final sub = transport.states.listen((s) => states.add(s.status));
    addTearDown(sub.cancel);
    await transport.disconnect();
    peer.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(states, [MeshConnectionStatus.disconnected]);
  });

  test('reconnect drops the old socket and any partial frame', () async {
    final accepted = StreamIterator(server);
    final id = '127.0.0.1:${server.port}';
    final device = MeshDevice(id: id, name: id, type: MeshTransportType.tcp);

    await transport.connect(device);
    await accepted.moveNext();
    final first = accepted.current;
    final firstClosed = first.drain<void>().catchError((Object _) {});
    first.add([0x3e, 9, 0, 1]);
    await first.flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await transport.connect(device);
    await accepted.moveNext();
    final second = accepted.current;
    addTearDown(first.destroy);
    addTearDown(second.destroy);
    await firstClosed.timeout(const Duration(seconds: 5));

    final frame = transport.frames.first;
    second.add([0x3e, 1, 0, 7]);
    await second.flush();
    expect(await frame.timeout(const Duration(seconds: 5)), [7]);
  });

  test('session round-trips commands without waiting for timeouts', () async {
    final session = MeshSession(transport);
    addTearDown(session.dispose);
    final requests = <int>[];
    server.listen((peer) {
      addTearDown(peer.destroy);
      peer.listen((data) {
        requests.add(data[3]);
        final reply = data[3] == MeshCommandType.appStart.code
            ? [MeshPacketType.selfInfo.code, ...List.filled(57, 0), 0x4e, 0x47]
            : [MeshPacketType.battery.code, 0x10, 0x0e];
        peer.add([0x3e, reply.length, 0, ...reply]);
      });
    });

    final id = '127.0.0.1:${server.port}';
    final info = await session
        .connect(MeshDevice(id: id, name: id, type: MeshTransportType.tcp))
        .timeout(const Duration(seconds: 2));
    expect(info.type, MeshPacketType.selfInfo);
    expect(info.payload['name'], 'NG');

    final battery = await session
        .send(MeshCommands.battery())
        .timeout(const Duration(seconds: 2));
    expect(battery.payload['level'], 3600);
    expect(requests.where((c) => c == MeshCommandType.appStart.code),
        hasLength(1));
  });

  test('reassembles split frames and separates coalesced ones', () async {
    final peer = await connect();
    peer.setOption(SocketOption.tcpNoDelay, true);
    final frames = transport.frames.take(2).toList();
    peer.add([0x3e, 3, 0, 1]);
    await peer.flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    peer.add([2, 3, 0x3e, 1, 0, 9]);
    await peer.flush();
    expect(await frames.timeout(const Duration(seconds: 5)), [
      [1, 2, 3],
      [9],
    ]);
  });
}
