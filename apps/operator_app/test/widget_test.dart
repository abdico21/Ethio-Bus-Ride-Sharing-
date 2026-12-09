import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const ConfigurationApp());

    expect(find.textContaining('Configure SUPABASE_URL'), findsOneWidget);
  });
}
