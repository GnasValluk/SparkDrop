import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';

void main() {
  test('peer parses every advertised address', () {
    final peer = PeerDevice.fromJson({
      'id': 'a1b2c3d4e5f60718',
      'name': 'Phone',
      'platform': 'android',
      'address': '192.168.42.129:47200',
      'addresses': [
        {
          'host': '192.168.42.129',
          'port': 47200,
          'kind': 'usb',
          'interface': 'rndis0',
          'rtt_ms': 1,
          'mbps': 38.4,
          'source': 'udp+unicast',
        },
        {
          'host': '192.168.1.8',
          'port': 47200,
          'kind': 'wifi',
          'interface': 'wlan0',
          'source': 'udp',
        },
      ],
      'trusted': true,
      'online': true,
      'source': 'udp+unicast',
    });

    expect(peer.addresses, hasLength(2));
    expect(peer.addresses.first.kind, 'usb');
    expect(peer.addresses.first.interface, 'rndis0');
    expect(peer.addresses.first.mbps, 38.4);
    expect(peer.addresses.last.address, '192.168.1.8:47200');
    expect(peer.ip, '192.168.42.129:47200');
  });

  test('peer tolerates snapshots without addresses', () {
    final peer = PeerDevice.fromJson({
      'id': 'a1b2c3d4e5f60718',
      'name': 'Old peer',
      'platform': 'windows',
      'trusted': false,
      'online': true,
      'source': 'udp',
    });

    expect(peer.addresses, isEmpty);
    expect(peer.ip, '—');
  });

  test('transfer carries the node notice code through to the UI', () {
    final transfer = ActiveTransfer.fromJson({
      'session_id': 's1',
      'direction': 'send',
      'peer_id': 'peer',
      'peer_name': 'Laptop',
      'state': 'completed',
      'bytes_done': 10,
      'bytes_total': 10,
      'files_done': 1,
      'files_total': 1,
      'speed_bps': 0,
      'notice': 'resume_unavailable',
    });

    expect(transfer.notice, 'resume_unavailable');

    final legacy = ActiveTransfer.fromJson({'session_id': 's2'});
    expect(legacy.notice, isNull);
  });

  test('status parses links and keeps older snapshots working', () {
    final status = NodeStatus.fromJson({
      'device_id': 'a1b2c3d4e5f60718',
      'fingerprint': 'ab' * 32,
      'name': 'Laptop',
      'platform': 'windows',
      'port': 47200,
      'receive_dir': 'Downloads/SparkDrop',
      'auto_accept': true,
      'max_threads': 0,
      'conflict': 'rename',
      'started_at': 1700000000,
      'interfaces': ['192.168.1.5'],
      'links': [
        {
          'kind': 'wifi',
          'interface': 'wlan0',
          'address': '192.168.1.5',
          'prefix_len': 24,
          'link_mbps': 144,
          'ssid': 'Home',
          'band_ghz': 2.4,
          'channel': 6,
        },
      ],
    });

    expect(status.links, hasLength(1));
    expect(status.links.first.kind, 'wifi');
    expect(status.links.first.linkMbps, 144);
    expect(status.links.first.channel, 6);

    final legacy = NodeStatus.fromJson({
      'device_id': 'a1b2c3d4e5f60718',
      'fingerprint': 'ab' * 32,
      'name': 'Laptop',
      'port': 47200,
      'receive_dir': 'Downloads/SparkDrop',
      'interfaces': <String>[],
    });
    expect(legacy.links, isEmpty);
  });

  test('polls are equal only when the payload is identical', () {
    const json = {
      'running': true,
      'status': {'name': 'Laptop'},
      'peers': <dynamic>[],
      'transfers': <dynamic>[],
      'offers': <dynamic>[],
      'warnings': <dynamic>[],
    };
    final first = NodeSnapshot.fromJson(json, signature: 'reply-a');
    final same = NodeSnapshot.fromJson(json, signature: 'reply-a');
    final changed = NodeSnapshot.fromJson(json, signature: 'reply-b');

    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(changed));
    // Snapshots without a signature (start, tests) never compare equal, so a
    // publisher can never drop a state it has not actually seen twice.
    expect(NodeSnapshot.fromJson(json), isNot(NodeSnapshot.fromJson(json)));
  });
}
