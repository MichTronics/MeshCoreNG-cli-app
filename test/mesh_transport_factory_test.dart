import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meshcli_ng/core/models/connection_state.dart';
import 'package:meshcli_ng/core/transport/ble/ble_transport.dart';
import 'package:meshcli_ng/core/transport/ble/blue_plus_ble_transport.dart';
import 'package:meshcli_ng/core/transport/mesh_transport_factory.dart';
import 'package:meshcli_ng/core/transport/serial/desktop_serial_transport.dart';
import 'package:meshcli_ng/core/transport/serial/usb_serial_transport.dart';
import 'package:meshcli_ng/core/transport/tcp/tcp_transport.dart';
import 'package:meshcli_ng/core/transport/unsupported_transport.dart';

void main() {
  test('meshTransportFor returns TCP everywhere', () {
    final transport = meshTransportFor(MeshTransportType.tcp);
    expect(transport, isA<TcpMeshTransport>());
    transport.dispose();
  });

  test('meshTransportFor selects BLE implementation per OS', () {
    final transport = meshTransportFor(MeshTransportType.ble);
  if (Platform.isMacOS) {
      expect(transport, isA<BluePlusBleMeshTransport>());
    } else if (Platform.isAndroid || Platform.isIOS) {
      expect(transport, isA<BleMeshTransport>());
    } else {
      expect(transport, isA<UnsupportedTransport>());
    }
    transport.dispose();
  });

  test('meshTransportFor selects USB serial backend per OS', () {
    final transport = meshTransportFor(MeshTransportType.usbSerial);
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      expect(transport, isA<DesktopSerialTransport>());
    } else if (Platform.isAndroid) {
      expect(transport, isA<UsbSerialTransport>());
    }
    transport.dispose();
  });
}