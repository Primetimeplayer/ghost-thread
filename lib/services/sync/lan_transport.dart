import 'sync_service.dart';
import 'lan_transport_stub.dart'
    if (dart.library.io) 'lan_transport_io.dart'
    as platform;

class LanPeerAddress {
  const LanPeerAddress(this.id, this.address, this.port);
  final String id;
  final String address;
  final int port;
}

abstract class LanTransport {
  static bool get supported => platform.supportsLan;
  static LanTransport create(SyncService service) => platform.openLan(service);
  Future<({List<String> addresses, int port})> start();
  Future<List<LanPeerAddress>> discover();
  Future<int> sync(LanPeerAddress peer);
  Future<void> stop();
}
