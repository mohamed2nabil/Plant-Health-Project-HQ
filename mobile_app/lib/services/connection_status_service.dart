import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';

enum ConnectionStatus { checking, online, offline, serverUnavailable }

/// Network interfaces alone do not prove Internet access. A public readiness
/// request confirms the configured backend is usable, without sending a JWT.
class ConnectionStatusService extends ChangeNotifier with WidgetsBindingObserver {
  ConnectionStatusService({
    Future<List<ConnectivityResult>> Function()? checkConnectivity,
    Future<bool> Function()? probe,
    bool monitor = true,
  }) : _checkConnectivity =
           checkConnectivity ?? Connectivity().checkConnectivity,
       _probe = probe ?? _probeBackend,
       _monitor = monitor {
    if (monitor) {
      WidgetsBinding.instance.addObserver(this);
      _subscription = Connectivity().onConnectivityChanged.listen(
        (_) => unawaited(refresh()),
        onError: (Object _) => unawaited(refresh()),
      );
      _timer = Timer.periodic(
        const Duration(seconds: 30), (_) => unawaited(refresh()),
      );
      unawaited(refresh());
    }
  }

  final Future<List<ConnectivityResult>> Function() _checkConnectivity;
  final Future<bool> Function() _probe;
  final bool _monitor;
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _timer;
  bool _disposed = false;
  int _generation = 0;
  ConnectionStatus _status = ConnectionStatus.checking;

  ConnectionStatus get status => _status;

  Future<void> refresh() async {
    if (_disposed) return;
    final generation = ++_generation;
    var next = ConnectionStatus.serverUnavailable;
    try {
      final connections = await _checkConnectivity().timeout(
        const Duration(seconds: 4),
      );
      if (_disposed || generation != _generation) return;
      if (connections.isEmpty ||
          connections.every((result) => result == ConnectivityResult.none)) {
        next = ConnectionStatus.offline;
      } else {
        next = await _probe().timeout(const Duration(seconds: 8))
            ? ConnectionStatus.online
            : ConnectionStatus.serverUnavailable;
      }
    } catch (_) {
      // A plugin or health-check failure is not proof of a disconnected device.
      next = ConnectionStatus.serverUnavailable;
    }
    if (_disposed || generation != _generation || next == _status) return;
    _status = next;
    notifyListeners();
  }

  static Future<bool> _probeBackend() async {
    final base = ApiConfig.resolveBaseUrl();
    if (base == null) return false;
    final client = http.Client();
    try {
      final response = await client.get(
        Uri.parse('$base/api/v1/health/ready'),
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return false;
      final result = jsonDecode(utf8.decode(response.bodyBytes));
      return result is Map && result['status'] == 'ok';
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    if (_monitor) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
