/// Parses companion TCP endpoints in `host:port` form for [TcpMeshTransport].
class TcpEndpoint {
  const TcpEndpoint({required this.host, required this.port});

  final String host;
  final int port;

  /// Device id consumed by [TcpMeshTransport.connect].
  String get id => '$host:$port';

  /// Returns a [TcpEndpoint] when [raw] is a non-empty host and a valid TCP port,
  /// otherwise `null`. Whitespace is trimmed. IPv6 bracket form is not supported.
  static TcpEndpoint? tryParse(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      return null;
    }
    final separator = value.lastIndexOf(':');
    if (separator <= 0 || separator == value.length - 1) {
      return null;
    }
    final host = value.substring(0, separator).trim();
    final portText = value.substring(separator + 1).trim();
    if (host.isEmpty ||
        portText.isEmpty ||
        host.contains(RegExp(r'[\s:/]'))) {
      return null;
    }
    final port = int.tryParse(portText);
    if (port == null || port < 1 || port > 65535) {
      return null;
    }
    return TcpEndpoint(host: host, port: port);
  }
}