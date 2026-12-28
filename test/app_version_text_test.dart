import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sto_prep/core/widgets/app_version_text.dart';

void main() {
  testWidgets('menampilkan versi APK yang terpasang', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'STO',
      packageName: 'com.maj.sto_prep',
      version: '1.2.0',
      buildNumber: '10200',
      buildSignature: '',
    );
    await tester.pumpWidget(
      MaterialApp(home: AppVersionText(builder: (v) => 'STO $v')),
    );
    await tester.pumpAndSettle();
    expect(find.text('STO v1.2.0 (10200)'), findsOneWidget);
  });
}
