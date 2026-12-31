import 'dart:io';

import '../models/connection_state.dart';
import 'ble/ble_transport.dart';
import 'ble/blue_plus_ble_transport.dart';
import 'mesh_transport.dart';
import 'serial/desktop_serial_transport.dart';
import 'serial/usb_serial_transport.dart';
import 'tcp/tcp_transport.dart';
import 'unsupported_transport.dart';

bool get supportsDesktopLibserialport =>
    Platform.isLinux || Platform.isWindows || Platform.isMacOS;

bool get supportsBleMeshTransport =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

/// Selects the concrete [MeshTransport] for the current operating system.
MeshTransport meshTransportFor(MeshTransportType type) {
  return switch (type) {
    MeshTransportType.usbSerial => supportsDesktopLibserialport
        ? DesktopSerialTransport()
        : UsbSerialTransport(),
    MeshTransportType.ble => switch (Platform.operatingSystem) {
        'android' || 'ios' => BleMeshTransport(),
        'macos' => BluePlusBleMeshTransport(),
        _ => UnsupportedTransport(
            MeshTransportType.ble,
            'BLE scanning is implemented for Android, iOS, and macOS. '
                'Use USB serial or TCP on other desktop platforms.',
          ),
      },
    MeshTransportType.tcp => TcpMeshTransport(),
  };
}