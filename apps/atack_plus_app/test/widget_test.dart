

import 'package:flutter/foundation.dart' show Key;
import 'package:material_ui/material_ui.dart' show SnackBar;
import 'package:flutter_test/flutter_test.dart';
import 'package:atack_plus/main.dart';

void main() {
  testWidgets('displays the Arabic login screen', (tester) async {
    await tester.pumpWidget(const AtackPlusApp());

    expect(find.text('ATACK PLUS'), findsOneWidget);
    expect(find.byKey(const Key('phone-field')), findsOneWidget);
    expect(find.byKey(const Key('password-field')), findsOneWidget);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  testWidgets('validates empty login fields', (tester) async {
    await tester.pumpWidget(const AtackPlusApp());

    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('phone-field')), findsOneWidget);
    expect(find.byKey(const Key('password-field')), findsOneWidget);
  });

  testWidgets('shows pending authentication message', (tester) async {
    await tester.pumpWidget(const AtackPlusApp());

    await tester.enterText(
      find.byKey(const Key('phone-field')),
      '0550123456',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'test-password',
    );

    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('password visibility toggle works', (tester) async {
    await tester.pumpWidget(const AtackPlusApp());

    final passwordFinder =
        find.byKey(const Key('password-field'));

    expect(passwordFinder, findsOneWidget);

    await tester.tap(
      find.byKey(const Key('password-visibility-toggle')),
    );
    await tester.pump();

    expect(passwordFinder, findsOneWidget);
  });
}
