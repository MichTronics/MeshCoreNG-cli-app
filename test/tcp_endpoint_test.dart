import 'package:flutter_test/flutter_test.dart';
import 'package:meshcli_ng/core/transport/tcp/tcp_endpoint.dart';

void main() {
  group('TcpEndpoint.tryParse', () {
    test('parses host:port and trims whitespace', () {
      final endpoint = TcpEndpoint.tryParse('  192.168.1.50:5000  ');
      expect(endpoint, isNotNull);
      expect(endpoint!.host, '192.168.1.50');
      expect(endpoint.port, 5000);
      expect(endpoint.id, '192.168.1.50:5000');
    });

    test('accepts hostname endpoints', () {
      final endpoint = TcpEndpoint.tryParse('mesh-bridge.local:4403');
      expect(endpoint?.id, 'mesh-bridge.local:4403');
    });

    test('rejects empty, missing port, and invalid ports', () {
      expect(TcpEndpoint.tryParse(''), isNull);
      expect(TcpEndpoint.tryParse('192.168.1.50'), isNull);
      expect(TcpEndpoint.tryParse(':5000'), isNull);
      expect(TcpEndpoint.tryParse('192.168.1.50:'), isNull);
      expect(TcpEndpoint.tryParse('192.168.1.50:abc'), isNull);
      expect(TcpEndpoint.tryParse('192.168.1.50:0'), isNull);
      expect(TcpEndpoint.tryParse('192.168.1.50:65536'), isNull);
    });

    test('rejects URLs, IPv6, and hosts containing whitespace', () {
      expect(TcpEndpoint.tryParse('http://192.168.1.50:5000'), isNull);
      expect(TcpEndpoint.tryParse('fe80::1:5000'), isNull);
      expect(TcpEndpoint.tryParse('mesh bridge:5000'), isNull);
    });
  });
}