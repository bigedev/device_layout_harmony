import 'package:device_layout_harmony_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('没有插件时全部字段降级，但页面照常渲染', (tester) async {
    await tester.pumpWidget(const App());
    await tester.pumpAndSettle();

    expect(find.text('device_layout_harmony'), findsOneWidget);
    expect(find.text('unavailable'), findsOneWidget);
    expect(find.text('notFoldable'), findsOneWidget);
  });
}
