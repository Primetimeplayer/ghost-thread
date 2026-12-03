import 'lan_transport.dart';
import 'sync_service.dart';

bool get supportsLan => false;
LanTransport openLan(SyncService _) => _UnavailableLan();

class _UnavailableLan implements LanTransport {
  @override
  Future<({List<String> addresses, int port})> start() async =>
      throw UnsupportedError('LAN sync is unavailable in this browser.');
  @override
  Future<List<LanPeerAddress>> discover() async => [];
  @override
  Future<int> sync(LanPeerAddress peer) async =>
      throw UnsupportedError('LAN sync is unavailable in this browser.');
  @override
  Future<void> stop() async {}
}
