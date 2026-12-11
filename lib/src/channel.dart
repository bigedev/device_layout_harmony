import 'dart:async';
import 'package:flutter/services.dart';

import 'events.dart';
import 'harmony_facts.dart';

/// 与 ArkTS 插件通信的通道客户端。
///
/// 所有失败都降级为「没有数据」：`PlatformException`、`MissingPluginException`、
/// 返回类型不符都只让对应字段为空，不向上抛异常，也不打日志（避免每次布局都刷屏）。
class HarmonyMetricsChannel {
  HarmonyMetricsChannel({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _method = methodChannel ?? const MethodChannel(methodName),
        _events = eventChannel ?? const EventChannel(eventName);

  /// 方法通道：一次读取三项事实。
  static const String methodName = 'device_layout/metrics';

  /// 事件通道：三个事件共用一个通道，用载荷里的 `event` 字段区分。
  static const String eventName = 'device_layout/metrics/events';

  final MethodChannel _method;
  final EventChannel _events;

  /// 读取一次完整快照。三项都失败时返回 [HarmonyWindowFacts.unavailable]。
  Future<HarmonyWindowFacts> read() async {
    final breakpoint = await _invokeMap('getWindowBreakpoint');
    final posture = await _invokeMap('getPosture');
    final regions = await _invokeList('getReservedRegions');
    if (breakpoint == null && posture == null && regions == null) {
      return HarmonyWindowFacts.unavailable;
    }
    return HarmonyWindowFacts(
      widthBreakpoint: _asInt(breakpoint?['widthBp']),
      heightBreakpoint: _asInt(breakpoint?['heightBp']),
      foldStatus: _asInt(posture?['rawStatus']),
      displayMode: _asInt(posture?['displayMode']),
      foldable: posture?['foldable'] is bool ? posture!['foldable'] as bool : null,
      reservedRegions: _asRects(regions),
      available: true,
    );
  }

  /// 事件流。通道不可用时流直接结束，不抛错。
  Stream<HarmonyMetricsEvent> get events => _events
      .receiveBroadcastStream()
      .handleError((Object _) {})
      .expand<HarmonyMetricsEvent>((raw) {
        final event = _parseEvent(raw);
        return event == null
            ? const <HarmonyMetricsEvent>[]
            : <HarmonyMetricsEvent>[event];
      });

  Future<Map<Object?, Object?>?> _invokeMap(String method) async {
    final raw = await _invoke(method);
    return raw is Map<Object?, Object?> ? raw : null;
  }

  Future<List<Object?>?> _invokeList(String method) async {
    final raw = await _invoke(method);
    return raw is List<Object?> ? raw : null;
  }

  Future<Object?> _invoke(String method) async {
    try {
      return await _method.invokeMethod<Object?>(method);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static HarmonyMetricsEvent? _parseEvent(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    switch (raw['event']) {
      case 'windowBreakpoint':
        return HarmonyBreakpointEvent(
          widthBreakpoint: _asInt(raw['widthBp']),
          heightBreakpoint: _asInt(raw['heightBp']),
        );
      case 'posture':
        return HarmonyPostureEvent(
          foldStatus: _asInt(raw['rawStatus']),
          displayMode: _asInt(raw['displayMode']),
        );
      case 'density':
        final dpr = _asDouble(raw['devicePixelRatio']);
        return dpr == null ? null : HarmonyDensityEvent(dpr);
      default:
        return null;
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static List<Rect> _asRects(List<Object?>? raw) {
    if (raw == null) return const <Rect>[];
    final rects = <Rect>[];
    for (final item in raw) {
      if (item is! Map<Object?, Object?>) continue;
      final left = _asDouble(item['left']) ?? 0;
      final top = _asDouble(item['top']) ?? 0;
      final width = _asDouble(item['width']) ?? 0;
      final height = _asDouble(item['height']) ?? 0;
      if (width <= 0 || height <= 0) continue;
      rects.add(Rect.fromLTWH(left, top, width, height));
    }
    return List<Rect>.unmodifiable(rects);
  }
}
