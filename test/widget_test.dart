import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcode_scanning_gun_app/main.dart';

void main() {
  testWidgets('app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const QCodeScanGunApp());
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
