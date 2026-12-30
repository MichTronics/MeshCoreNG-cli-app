import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../models/connection_state.dart';
import '../../protocol/mesh_protocol.dart';
import '../mesh_transport.dart';

/// macOS desktop BLE using CoreBluetooth via [FlutterBluePlus].
class BluePlusBleMeshTransport implements MeshTransport {
  final _frames = StreamController<Uint8List>.broadcast();
  final _states = StreamController<MeshConnectionSnapshot>.broadcast();
  final Map<String, BluetoothDevice> _devicesById = {};

  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<BluetoothConnectionState>? _connectionSub;
  StreamSubscription<List<int>>? _notifySub;
  BluetoothCharacteristic? _rxChar;
  MeshDevice? _connectedMeshDevice;

  static final _uartService = Guid(MeshBleUuids.uartService);
  static final _uartRx = Guid(MeshBleUuids.uartRx);
  static final _uartTx = Guid(MeshBleUuids.uartTx);

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<MeshConnectionSnapshot> get states => _states.stream;

  @override
  Future<List<MeshDevice>> scan(
      {Duration timeout = const Duration(seconds: 4)}) async {
    if (!Platform.isMacOS) {
      throw const TransportException(
          'BluePlusBleMeshTransport is only supported on macOS.');
    }
    _devicesById.clear();
    _states.add(const MeshConnectionSnapshot(
        status: MeshConnectionStatus.scanning,
        transportType: MeshTransportType.ble));
    await _ensureAdapterReady();

    final collected = <String, ScanResult>{};
    _scanSub = FlutterBluePlus.scanResults.listen((results) {
      for (final result in results) {
        if (_isMeshCoreCandidate(result)) {
          collected[result.device.remoteId.str] = result;
        }
      }
    });

    await FlutterBluePlus.startScan(timeout: timeout);
    await Future<void>.delayed(timeout);
    await FlutterBluePlus.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;

    _states.add(const MeshConnectionSnapshot(
        status: MeshConnectionStatus.disconnected,
        transportType: MeshTransportType.ble));

    final preferred =
        collected.values.where((r) => _isPreferredCandidate(r)).toList();
    final fallback = preferred.isNotEmpty
        ? preferred
        : collected.values
            .where((r) => _advertisedName(r).isNotEmpty)
            .toList();

    return fallback.map((result) {
      final id = result.device.remoteId.str;
      _devicesById[id] = result.device;
      final name = _advertisedName(result);
      return MeshDevice(
        id: id,
        name: name.isEmpty ? 'MeshCore BLE' : name,
        type: MeshTransportType.ble,
        rssi: result.rssi,
        subtitle: id,
      );
    }).toList(growable: false);
  }

  Future<void> _ensureAdapterReady() async {
    final supported = await FlutterBluePlus.isSupported;
    if (!supported) {
      throw const TransportException('Bluetooth is not supported on this Mac.');
    }
    final state = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(const Duration(seconds: 5), onTimeout: () {
      return FlutterBluePlus.adapterStateNow;
    });
    if (state != BluetoothAdapterState.on) {
      throw TransportException('Bluetooth is not enabled (${state.name}).');
    }
  }

  /// macOS scan often leaves [BluetoothDevice.platformName] empty; adv data has the name.
  String _advertisedName(ScanResult result) {
    final platform = result.device.platformName.trim();
    if (platform.isNotEmpty) {
      return platform;
    }
    return result.advertisementData.advName.trim();
  }

  bool _isMeshCoreCandidate(ScanResult result) {
    return _isPreferredCandidate(result) || _advertisedName(result).isNotEmpty;
  }

  bool _isPreferredCandidate(ScanResult result) {
    final name = _advertisedName(result).toLowerCase();
    if (name.contains('meshcore')) {
      return true;
    }
    final serviceUuids =
        result.advertisementData.serviceUuids.map((u) => u.str.toUpperCase());
    return serviceUuids.contains(MeshBleUuids.uartService.toUpperCase());
  }

  @override
  Future<void> connect(MeshDevice device) async {
    final bleDevice = _devicesById[device.id] ?? BluetoothDevice.fromId(device.id);
    _devicesById[device.id] = bleDevice;
    _connectedMeshDevice = device;
    _states.add(MeshConnectionSnapshot(
        status: MeshConnectionStatus.connecting,
        transportType: MeshTransportType.ble,
        device: device));

    StreamSubscription<List<int>>? notifySub;
    StreamSubscription<BluetoothConnectionState>? connectionSub;
    try {
      await bleDevice.connect(
          timeout: const Duration(seconds: 12), mtu: null);
      final services = await bleDevice.discoverServices();
      BluetoothService? uart;
      for (final service in services) {
        if (service.uuid == _uartService) {
          uart = service;
          break;
        }
      }
      if (uart == null) {
        throw const TransportException(
            'MeshCore UART service not found on this peripheral.');
      }

      BluetoothCharacteristic? rx;
      BluetoothCharacteristic? tx;
      for (final characteristic in uart.characteristics) {
        if (characteristic.uuid == _uartRx) {
          rx = characteristic;
        } else if (characteristic.uuid == _uartTx) {
          tx = characteristic;
        }
      }
      if (rx == null || tx == null) {
        throw const TransportException(
            'MeshCore UART RX/TX characteristics not found.');
      }

      _rxChar = rx;
      await tx.setNotifyValue(true);
      notifySub = tx.onValueReceived.listen((data) {
        if (data.isEmpty) {
          return;
        }
        _frames.add(Uint8List.fromList(data));
      });
      connectionSub = bleDevice.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _states.add(MeshConnectionSnapshot(
              status: MeshConnectionStatus.reconnecting,
              transportType: MeshTransportType.ble,
              device: device));
        }
      });
      bleDevice.cancelWhenDisconnected(notifySub, next: true);
      bleDevice.cancelWhenDisconnected(connectionSub, next: true);
      _notifySub = notifySub;
      _connectionSub = connectionSub;

      _states.add(MeshConnectionSnapshot(
          status: MeshConnectionStatus.connected,
          transportType: MeshTransportType.ble,
          device: device));
    } catch (error) {
      await notifySub?.cancel();
      await connectionSub?.cancel();
      _notifySub = null;
      _connectionSub = null;
      _rxChar = null;
      if (bleDevice.isConnected) {
        await bleDevice.disconnect();
      }
      _states.add(MeshConnectionSnapshot(
          status: MeshConnectionStatus.error,
          transportType: MeshTransportType.ble,
          device: device,
          message: '$error'));
      rethrow;
    }
  }

  @override
  Future<void> send(Uint8List payload) async {
    final characteristic = _rxChar;
    if (characteristic == null) {
      throw const TransportException(
          'BLE UART RX characteristic is not connected');
    }
    await characteristic.write(payload, withoutResponse: false);
  }

  @override
  Future<void> disconnect() async {
    await _notifySub?.cancel();
    await _connectionSub?.cancel();
    _notifySub = null;
    _connectionSub = null;
    _rxChar = null;
    final id = _connectedMeshDevice?.id;
    if (id != null) {
      final device = _devicesById[id];
      if (device != null && device.isConnected) {
        await device.disconnect();
      }
    }
    _connectedMeshDevice = null;
    _states.add(const MeshConnectionSnapshot(
        status: MeshConnectionStatus.disconnected,
        transportType: MeshTransportType.ble));
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _frames.close();
    await _states.close();
  }
}