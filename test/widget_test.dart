import 'package:flutter_test/flutter_test.dart';
import 'package:finans_abonelik_projesi/main.dart';

void main() {
  testWidgets('Splash ekranı yükleniyor', (tester) async {
    await tester.pumpWidget(const SubtrackApp());
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 3100));
    expect(find.byType(SubtrackApp), findsOneWidget);
  });
}
