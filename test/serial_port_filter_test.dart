import 'package:flutter_test/flutter_test.dart';
import 'package:meshcli_ng/core/transport/serial/serial_port_filter.dart';

void main() {
  group('SerialPortFilter.availablePorts', () {
    test('returns ports unchanged on non-macOS', () {
      const ports = ['/dev/ttyUSB0', 'COM3'];
      expect(
        SerialPortFilter.availablePorts(ports, isMacOs: false),
        ports,
      );
    });

    test('prefers cu.* and hides matching tty.* on macOS', () {
      const ports = [
        '/dev/cu.usbserial-1410',
        '/dev/tty.usbserial-1410',
        '/dev/cu.Bluetooth-Incoming-Port',
      ];
      expect(
        SerialPortFilter.availablePorts(ports, isMacOs: true),
        [
          '/dev/cu.usbserial-1410',
          '/dev/cu.Bluetooth-Incoming-Port',
        ],
      );
    });

    test('keeps tty-only devices when no cu sibling exists', () {
      const ports = ['/dev/tty.Bluetooth-Incoming-Port'];
      expect(
        SerialPortFilter.availablePorts(ports, isMacOs: true),
        ports,
      );
    });
  });

  group('SerialPortFilter.displayName', () {
    test('keeps Windows COM names intact', () {
      expect(
        SerialPortFilter.displayName('COM4', isWindows: true),
        'COM4',
      );
    });

    test('returns basename on Unix paths', () {
      expect(
        SerialPortFilter.displayName('/dev/cu.usbmodem1101',
            isWindows: false),
        'cu.usbmodem1101',
      );
    });
  });
}