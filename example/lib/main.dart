import 'package:device_layout/device_layout.dart';
import 'package:device_layout_harmony/device_layout_harmony.dart';
import 'package:flutter/material.dart';

void main() => runApp(const App());

/// 最小示例：伴生包挂在 `DeviceLayoutScope` 之上，页面只读快照。
///
/// 完整示例（宽度样本列表、1 / 2 / 3 栏、派生平台选择）在 `device_layout/example`。
class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return DeviceLayoutHarmonyScope(
      child: DeviceLayoutScope(
        config: const DeviceLayoutConfig(
          platform: PlatformSpecs.harmony,
          debounce: Duration(milliseconds: 120),
        ),
        child: MaterialApp(
          title: 'device_layout_harmony',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
          ),
          home: const FactsPage(),
        ),
      ),
    );
  }
}

class FactsPage extends StatelessWidget {
  const FactsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = DeviceLayout.of(context);
    final facts = HarmonyFactsScope.of(context);
    final metrics = layout.metrics;
    final entries = <String, String>{
      'channel': facts.available ? 'live' : 'unavailable',
      'foldable': switch (facts.foldable) {
        true => 'yes',
        false => 'no',
        null => '—',
      },
      'fold status': '${facts.foldStatus ?? '—'}',
      'display mode': '${facts.displayMode ?? '—'}',
      'width bp': '${facts.widthBreakpoint ?? '—'}',
      'height bp': '${facts.heightBreakpoint ?? '—'}',
      'posture': metrics.posture.name,
      'reserved': '${metrics.reservedRegions.length}',
      'window':
          '${metrics.width.toStringAsFixed(0)} × '
          '${metrics.height.toStringAsFixed(0)}',
      'width class': layout.standards.widthClass.name,
      'columns': '${layout.standards.grid.columns}',
      'panes': '${layout.standards.recommendedPanes}',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('device_layout_harmony')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          for (final entry in entries.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: <Widget>[
                  SizedBox(width: 120, child: Text(entry.key)),
                  Text(
                    entry.value,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
