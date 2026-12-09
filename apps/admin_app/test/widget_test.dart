import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ConfigError()));

    expect(find.textContaining('Configure the dedicated Ethio Bus SUPABASE_URL'), findsOneWidget);
  });
}
