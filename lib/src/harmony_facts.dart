import 'dart:ui' show Rect;

import 'package:device_layout/device_layout.dart';
import 'package:flutter/foundation.dart';

/// 一次读取到的鸿蒙窗口事实。
///
/// 数值单位一律逻辑像素（与 ArkTS 的 vp 1:1）；平台原值原样保留，不做解释，
/// 解释交给核心库（如 [posture] 用 `postureFromHarmonyStatus`）。
@immutable
class HarmonyWindowFacts {
  const HarmonyWindowFacts({
    this.widthBreakpoint,
    this.heightBreakpoint,
    this.foldStatus,
    this.displayMode,
    this.foldable,
    this.reservedRegions = const <Rect>[],
    this.devicePixelRatio,
    this.available = false,
  });

  /// 宽度断点原值：0 xs / 1 sm / 2 md / 3 lg / 4 xl。
  /// 官方默认阈值 320 / 600 / 840 / 1440vp。
  final int? widthBreakpoint;

  /// 高宽比断点原值：0 sm / 1 md / 2 lg；阈值是高 ÷ 宽 0.8 / 1.2，不是绝对高度。
  final int? heightBreakpoint;

  /// `display.getFoldStatus()` 原值：0 unknown、1 expanded、2 folded、3 half-folded，
  /// 11 / 12 / 13 / 21 / 22 / 23 为双轴组合值。
  final int? foldStatus;

  /// `display.getFoldDisplayMode()` 原值：0 unknown、1 full、2 main、3 sub、4 coordination。
  final int? displayMode;

  /// `display.isFoldable()`；null = 未读到（插件未注册或字段缺失）。
  ///
  /// 三态是必要的：不可折叠设备上 `getFoldStatus()` 会返回 0（unknown），
  /// 只有 `false` 才能把「确实不可折叠」与「读不到」分开（[posture]）。
  final bool? foldable;

  /// 必须避开的矩形（折痕 / 铰链 / 摄像头遮挡），逻辑像素。
  final List<Rect> reservedRegions;

  /// 原生 `display.densityPixels`；与 Flutter 的 `devicePixelRatio` 应一致。
  final double? devicePixelRatio;

  /// 通道是否可用。false = 插件未注册或三项读取全部失败，其余字段均为降级值。
  final bool available;

  /// 折叠姿态。三级判定：
  ///
  /// 1. 通道不可用（[foldStatus] 为 null）→ `notFoldable`，与纯 Dart 行为一致；
  /// 2. 原生明确返回不可折叠（[foldable] 为 false）→ `notFoldable`：不可折叠设备上
  ///    原值恒为 0，照原值映射会得到 `unknown`；
  /// 3. 其余照原值映射，0 仍是 `unknown` —— 折叠机上读不到状态时不猜。
  WindowPosture get posture {
    if (foldStatus == null) return WindowPosture.notFoldable;
    if (foldable == false) return WindowPosture.notFoldable;
    return postureFromHarmonyStatus(foldStatus);
  }

  /// 全降级快照：插件未注册 / 通道全部失败时使用。
  static const HarmonyWindowFacts unavailable = HarmonyWindowFacts();

  /// 只替换给出的字段；null 表示保持原值。
  HarmonyWindowFacts copyWith({
    int? widthBreakpoint,
    int? heightBreakpoint,
    int? foldStatus,
    int? displayMode,
    bool? foldable,
    List<Rect>? reservedRegions,
    double? devicePixelRatio,
    bool? available,
  }) {
    return HarmonyWindowFacts(
      widthBreakpoint: widthBreakpoint ?? this.widthBreakpoint,
      heightBreakpoint: heightBreakpoint ?? this.heightBreakpoint,
      foldStatus: foldStatus ?? this.foldStatus,
      displayMode: displayMode ?? this.displayMode,
      foldable: foldable ?? this.foldable,
      reservedRegions: reservedRegions ?? this.reservedRegions,
      devicePixelRatio: devicePixelRatio ?? this.devicePixelRatio,
      available: available ?? this.available,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HarmonyWindowFacts &&
        other.widthBreakpoint == widthBreakpoint &&
        other.heightBreakpoint == heightBreakpoint &&
        other.foldStatus == foldStatus &&
        other.displayMode == displayMode &&
        other.foldable == foldable &&
        other.devicePixelRatio == devicePixelRatio &&
        other.available == available &&
        listEquals(other.reservedRegions, reservedRegions);
  }

  @override
  int get hashCode => Object.hash(
        widthBreakpoint,
        heightBreakpoint,
        foldStatus,
        displayMode,
        foldable,
        devicePixelRatio,
        available,
        Object.hashAll(reservedRegions),
      );

  @override
  String toString() => 'HarmonyWindowFacts('
      'widthBp: $widthBreakpoint, '
      'heightBp: $heightBreakpoint, '
      'foldStatus: $foldStatus, '
      'displayMode: $displayMode, '
      'foldable: $foldable, '
      'reservedRegions: $reservedRegions, '
      'devicePixelRatio: $devicePixelRatio, '
      'available: $available)';
}
