import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../models/connection_state.dart';
import '../mesh_transport.dart';
import '../serial/serial_frame_codec.dart';
import 'tcp_endpoint.dart';

class TcpMeshTransport implements MeshTransport {
  final _frames = StreamController<Uint8List>.broadcast();
  final _states = StreamController<MeshConnectionSnapshot>.broadcast();
  // Companion TCP uses the same length-prefixed framing as USB serial.
  final _codec = SerialFrameCodec();
  Socket? _socket;
  StreamSubscription<Uint8List>? _inputSub;
  MeshDevice? _device;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<MeshConnectionSnapshot> get states => _states.stream;

  @override
  Future<List<MeshDevice>> scan({Duration timeout = const Duration(seconds: 4)}) async => const <MeshDevice>[];

  @override
  Future<void> connect(MeshDevice device) async {
    _device = device;
    _states.add(MeshConnectionSnapshot(status: MeshConnectionStatus.connecting, transportType: MeshTransportType.tcp, device: device));
    final endpoint = TcpEndpoint.tryParse(device.id);
    if (endpoint == null) {
      throw const TransportException('TCP device id must be host:port');
    }
    await _closeSocket();
    final socket = await Socket.connect(endpoint.host, endpoint.port,
        timeout: const Duration(seconds: 8));
    // Commands are tiny; Nagle's algorithm would hold them back.
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    _inputSub = socket.listen(_handleInput, onDone: _handleDisconnect, onError: _handleError);
    _states.add(MeshConnectionSnapshot(status: MeshConnectionStatus.connected, transportType: MeshTransportType.tcp, device: device));
  }

  void _handleInput(Uint8List data) {
    _codec.decode(data).forEach(_frames.add);
  }

  void _handleDisconnect() {
    _states.add(MeshConnectionSnapshot(status: MeshConnectionStatus.reconnecting, transportType: MeshTransportType.tcp, device: _device));
  }

  void _handleError(Object error) {
    _states.add(MeshConnectionSnapshot(status: MeshConnectionStatus.error, transportType: MeshTransportType.tcp, device: _device, message: '$error'));
  }

  @override
  Future<void> send(Uint8List payload) async {
    final socket = _socket;
    if (socket == null) throw const TransportException('TCP transport is not connected');
    socket.add(_codec.encode(payload));
    await socket.flush();
  }

  @override
  Future<void> disconnect() async {
    await _closeSocket();
    _device = null;
    _states.add(const MeshConnectionSnapshot(status: MeshConnectionStatus.disconnected, transportType: MeshTransportType.tcp));
  }

  Future<void> _closeSocket() async {
    await _inputSub?.cancel();
    _inputSub = null;
    _socket?.destroy();
    _socket = null;
    _codec.reset();
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _frames.close();
    await _states.close();
  }
}
