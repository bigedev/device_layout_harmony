import 'dart:async';

import 'package:device_layout/device_layout.dart';
import 'package:device_layout_harmony/device_layout_harmony.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChannel extends HarmonyMetricsChannel {
  _FakeChannel(this.initial);

  final HarmonyWindowFacts initial;
  final StreamController<HarmonyMetricsEvent> controller =
      StreamController<HarmonyMetricsEvent>.broadcast();

  @override
  Future<HarmonyWindowFacts> read() async => initial;

  @override
  Stream<HarmonyMetricsEvent> get events => controller.stream;
}

void main() {
  testWidgets('把姿态与保留区注入 DeviceLayoutScope', (tester) async {
    final channel = _FakeChannel(const HarmonyWindowFacts(
      widthBreakpoint: 2,
      heightBreakpoint: 1,
      foldStatus: 3,
      displayMode: 2,
      foldable: true,
      reservedRegions: <Rect>[Rect.fromLTWH(0, 300, 800, 8)],
      devicePixelRatio: 3,
      available: true,
    ));
    addTearDown(channel.controller.close);

    LayoutResult? layout;
    HarmonyWindowFacts? facts;

    await tester.pumpWidget(
      DeviceLayoutHarmonyScope(
        channel: channel,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(900, 1200)),
          child: DeviceLayoutScope(
            config: const DeviceLayoutConfig(
              platform: PlatformSpecs.harmony,
              debounce: Duration.zero,
            ),
            child: Builder(builder: (context) {
              layout = DeviceLayout.of(context);
              facts = HarmonyFactsScope.of(context);
              return const SizedBox();
            }),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(layout!.metrics.posture, WindowPosture.halfOpened);
    expect(layout!.metrics.rawPostureCode, 3);
    expect(layout!.metrics.reservedRegions, hasLength(1));
    expect(facts!.widthBreakpoint, 2);
    expect(facts!.available, isTrue);
  });

  testWidgets('姿态事件到达后快照与布局一起更新', (tester) async {
    final channel = _FakeChannel(const HarmonyWindowFacts(
      foldStatus: 1,
      foldable: true,
      available: true,
    ));
    addTearDown(channel.controller.close);

    LayoutResult? layout;

    await tester.pumpWidget(
      DeviceLayoutHarmonyScope(
        channel: channel,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(900, 1200)),
          child: DeviceLayoutScope(
            config: const DeviceLayoutConfig(
              platform: PlatformSpecs.harmony,
              debounce: Duration.zero,
            ),
            child: Builder(builder: (context) {
              layout = DeviceLayout.of(context);
              return const SizedBox();
            }),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(layout!.metrics.posture, WindowPosture.unfolded);

    channel.controller.add(const HarmonyPostureEvent(foldStatus: 2));
    // 广播流经一个微任务送达，快照更新后再走一帧布局。
    await tester.pump();
    await tester.pump();

    expect(layout!.metrics.posture, WindowPosture.folded);
    expect(layout!.metrics.rawPostureCode, 2);
  });

  testWidgets('通道不可用时保持纯 Dart 行为', (tester) async {
    final channel = _FakeChannel(HarmonyWindowFacts.unavailable);
    addTearDown(channel.controller.close);

    LayoutResult? layout;

    await tester.pumpWidget(
      DeviceLayoutHarmonyScope(
        channel: channel,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: DeviceLayoutScope(
            config: const DeviceLayoutConfig(
              platform: PlatformSpecs.harmony,
              debounce: Duration.zero,
            ),
            child: Builder(builder: (context) {
              layout = DeviceLayout.of(context);
              return const SizedBox();
            }),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(layout!.metrics.posture, WindowPosture.notFoldable);
    expect(layout!.metrics.reservedRegions, isEmpty);
    expect(layout!.widthClass, WindowWidthClass.compact);
  });
}
