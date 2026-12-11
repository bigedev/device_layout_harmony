import 'package:device_layout/device_layout.dart';
import 'package:device_layout_harmony/device_layout_harmony.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(HarmonyMetricsChannel.methodName);
  const eventChannelName = HarmonyMetricsChannel.eventName;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(methodChannel, null);
  });

  group('快照读取', () {
    test('解析三项载荷并按逻辑像素读保留区', () async {
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'getWindowBreakpoint':
            return <String, Object?>{'widthBp': 2, 'heightBp': 1};
          case 'getPosture':
            return <String, Object?>{
              'foldable': true,
              'rawStatus': 3,
              'displayMode': 2,
            };
          case 'getReservedRegions':
            return <Object?>[
              <String, Object?>{
                'left': 0.0,
                'top': 300.0,
                'width': 800.0,
                'height': 8.0,
              },
            ];
        }
        return null;
      });

      final facts = await HarmonyMetricsChannel().read();

      expect(facts.available, isTrue);
      expect(facts.widthBreakpoint, 2);
      expect(facts.heightBreakpoint, 1);
      expect(facts.foldStatus, 3);
      expect(facts.displayMode, 2);
      expect(facts.foldable, isTrue);
      expect(facts.posture, WindowPosture.halfOpened);
      expect(facts.reservedRegions, <Rect>[const Rect.fromLTWH(0, 300, 800, 8)]);
    });

    test('不可折叠设备：foldable=false + 原值 0 → notFoldable', () async {
      // 真机口径（平板 MLR-AL00）：isFoldable() 为 false，getFoldStatus() 恒为 0。
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'getWindowBreakpoint':
            return <String, Object?>{'widthBp': 2, 'heightBp': 2};
          case 'getPosture':
            return <String, Object?>{
              'foldable': false,
              'rawStatus': 0,
              'displayMode': 0,
            };
          case 'getReservedRegions':
            return <Object?>[];
        }
        return null;
      });

      final facts = await HarmonyMetricsChannel().read();

      expect(facts.foldable, isFalse);
      expect(facts.foldStatus, 0);
      expect(facts.posture, WindowPosture.notFoldable);
    });

    test('折叠能力未上报时原值 0 仍是 unknown', () async {
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'getPosture':
            return <String, Object?>{'rawStatus': 0};
        }
        return null;
      });

      final facts = await HarmonyMetricsChannel().read();

      expect(facts.foldable, isNull);
      expect(facts.posture, WindowPosture.unknown);
    });

    test('通道抛错时整份快照降级，不抛异常', () async {
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        throw PlatformException(code: '1300002', message: 'window abnormal');
      });

      final facts = await HarmonyMetricsChannel().read();

      expect(facts.available, isFalse);
      expect(facts.posture, WindowPosture.notFoldable);
      expect(facts.reservedRegions, isEmpty);
      expect(facts.foldStatus, isNull);
    });

    test('非法矩形与缺字段被跳过', () async {
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'getWindowBreakpoint':
            return <String, Object?>{'widthBp': 1};
          case 'getPosture':
            return <String, Object?>{'foldable': false};
          case 'getReservedRegions':
            return <Object?>[
              <String, Object?>{'left': 0, 'top': 0, 'width': 0, 'height': 10},
              <String, Object?>{'left': 10, 'top': 10, 'width': 20, 'height': 20},
              'not a map',
            ];
        }
        return null;
      });

      final facts = await HarmonyMetricsChannel().read();

      expect(facts.reservedRegions, hasLength(1));
      expect(facts.foldStatus, isNull);
      expect(facts.posture, WindowPosture.notFoldable);
    });
  });

  group('事件流', () {
    test('按 event 字段分流并忽略未知事件', () async {
      messenger.setMockMethodCallHandler(
        const MethodChannel(eventChannelName),
        (call) async => null,
      );

      final events = <HarmonyMetricsEvent>[];
      final subscription = HarmonyMetricsChannel().events.listen(events.add);
      await Future<void>.delayed(Duration.zero);

      const codec = StandardMethodCodec();
      Future<void> push(Object? payload) => messenger.handlePlatformMessage(
            eventChannelName,
            codec.encodeSuccessEnvelope(payload),
            (ByteData? data) {},
          );

      await push(<String, Object?>{
        'event': 'posture',
        'rawStatus': 2,
        'displayMode': 1,
      });
      await push(<String, Object?>{'event': 'density', 'devicePixelRatio': 3.0});
      await push(<String, Object?>{'event': 'windowBreakpoint', 'widthBp': 3});
      await push(<String, Object?>{'event': 'unknown'});
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(3));
      expect(events[0], isA<HarmonyPostureEvent>());
      expect((events[0] as HarmonyPostureEvent).foldStatus, 2);
      expect(events[1], isA<HarmonyDensityEvent>());
      expect((events[1] as HarmonyDensityEvent).devicePixelRatio, 3.0);
      expect(events[2], isA<HarmonyBreakpointEvent>());
      expect((events[2] as HarmonyBreakpointEvent).widthBreakpoint, 3);

      await subscription.cancel();
    });
  });
}
