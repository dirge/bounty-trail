import 'package:bounty_trail/widgets/version_label.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('affiche la version et le numéro de build', (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'Bounty Trail', packageName: 'app.bountytrail.bounty_trail', version: '0.9.0', buildNumber: '42', buildSignature: '');
    await tester.pumpWidget(const MaterialApp(home: VersionLabel()));
    await tester.pump();
    expect(find.text('Version 0.9.0 (42)'), findsOneWidget);
  });
}
