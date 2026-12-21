import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iuran_sampah_bumdes/main.dart';

void main() {
  testWidgets('IuranApp builds without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const IuranApp());
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
