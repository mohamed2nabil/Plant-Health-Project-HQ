import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multi_crop_disease_detector/services/connection_status_service.dart';

void main() {
  test('offline skips the backend probe; connected needs readiness', () async {
    var interfaces = [ConnectivityResult.none];
    var ready = false;
    var calls = 0;
    final service = ConnectionStatusService(
      monitor: false,
      checkConnectivity: () async => interfaces,
      probe: () async {
        calls++;
        return ready;
      },
    );
    addTearDown(service.dispose);
    expect(service.status, ConnectionStatus.checking);
    await service.refresh();
    expect(service.status, ConnectionStatus.offline);
    expect(calls, 0);

    interfaces = [ConnectivityResult.wifi];
    await service.refresh();
    expect(service.status, ConnectionStatus.serverUnavailable);

    ready = true;
    await service.refresh();
    expect(service.status, ConnectionStatus.online);

    interfaces = [ConnectivityResult.none];
    await service.refresh();
    expect(service.status, ConnectionStatus.offline);
    expect(calls, 2);
  });
}
