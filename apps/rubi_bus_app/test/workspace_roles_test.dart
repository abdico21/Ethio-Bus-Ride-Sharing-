import 'package:flutter_test/flutter_test.dart';
import 'package:rubi_bus_ride/main.dart';

void main() {
  group('workspaceRolesFromProfile', () {
    test('returns only recognized server roles', () {
      expect(
        workspaceRolesFromProfile({
          'roles': ['passenger', 'driver', 'unknown', 'ADMIN'],
        }),
        containsAll([WorkspaceRole.passenger, WorkspaceRole.driver, WorkspaceRole.admin]),
      );
      expect(
        workspaceRolesFromProfile({'roles': ['passenger', 'driver', 'unknown', 'ADMIN']}).length,
        3,
      );
    });

    test('returns no workspaces for malformed or missing roles', () {
      expect(workspaceRolesFromProfile({}), isEmpty);
      expect(workspaceRolesFromProfile({'roles': 'admin'}), isEmpty);
      expect(workspaceRolesFromProfile({'roles': [null, 3, ''] }), isEmpty);
    });
  });
}
