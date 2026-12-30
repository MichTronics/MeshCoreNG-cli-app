/// Pure helpers for desktop serial port lists (testable without hardware).
class SerialPortFilter {
  /// On macOS, each USB serial adapter appears as both `/dev/cu.*` (call-out)
  /// and `/dev/tty.*` (dial-in). Prefer `cu` ports and hide matching `tty` entries.
  static List<String> availablePorts(
    Iterable<String> rawPorts, {
    required bool isMacOs,
  }) {
    final ports = rawPorts.toList(growable: false);
    if (!isMacOs) {
      return ports;
    }
    final calloutPorts =
        ports.where((name) => name.contains('/cu.')).toSet();
    return ports
        .where((name) {
          if (!name.contains('/tty.')) {
            return true;
          }
          final callout = name.replaceFirst('/tty.', '/cu.');
          return !calloutPorts.contains(callout);
        })
        .toList(growable: false);
  }

  static String displayName(String portPath, {required bool isWindows}) {
    if (isWindows) {
      return portPath;
    }
    final slash = portPath.lastIndexOf('/');
    if (slash < 0 || slash >= portPath.length - 1) {
      return portPath;
    }
    return portPath.substring(slash + 1);
  }
}