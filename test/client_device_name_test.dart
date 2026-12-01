import 'package:flutter_test/flutter_test.dart';
import 'package:remote_ai_sync/src/domain/client_device_name.dart';
import 'package:remote_ai_sync/src/domain/transport_protocol.dart';

void main() {
  test('uses a stable periodic-table suffix across client platforms', () {
    final webName = ClientDeviceName.create(
      installationId: 'client-installation-1',
      platform: 'Web',
    );
    final androidName = ClientDeviceName.create(
      installationId: 'client-installation-1',
      platform: 'Android',
    );

    expect(ClientDeviceName.elements, hasLength(118));
    expect(webName, startsWith('RemoteAISync Web · '));
    expect(androidName, startsWith('RemoteAISync Android · '));
    expect(webName.split(' · ').last, androidName.split(' · ').last);
    expect(
      ClientDeviceName.create(
        installationId: 'client-installation-1',
        platform: 'Web',
      ),
      webName,
    );
    expect(
      ClientDeviceName.create(
        installationId: 'client-installation-2',
        platform: 'Web',
      ),
      isNot(webName),
    );
  });

  test('round trips the client name in shared topology metadata', () {
    const name = 'RemoteAISync Web · Neon-12ABEF';
    final node = TopologyNode.fromJson({
      'id': 'client:device-1',
      'role': 'client',
      'online': true,
      'name': name,
    });

    expect(node.name, name);
    expect(node.toJson()['name'], name);
  });
}
