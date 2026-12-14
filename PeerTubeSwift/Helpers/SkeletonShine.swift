//
//  SkeletonShine.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 14.12.26.
//

import SwiftUI

extension View {
  /// Adds an animated, grainy shine that sweeps diagonally across the view
  /// over a faintly grained background, for use on skeleton loading
  /// placeholders (see `skeletonShine` in `loading.metal`).
  ///
  /// All placeholders driven by this modifier share the same sweep phase
  /// (derived from absolute time), so multiple skeletons shine in sync.
  /// With Reduce Motion enabled the shine is frozen mid-sweep instead of
  /// animating.
  ///
  /// - Parameter duration: Duration of one sweep across the view, in seconds.
  func skeletonShine(duration: TimeInterval = 1.8) -> some View {
    modifier(SkeletonShineModifier(duration: duration))
  }
}

private struct SkeletonShineModifier: ViewModifier {
  var duration: TimeInterval

  @State private var size: CGSize = .zero
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
      content
        .onGeometryChange(for: CGSize.self) { proxy in
          proxy.size
        } action: { newSize in
          size = newSize
        }
        .colorEffect(
          ShaderLibrary.skeletonShine(
            .float(progress(at: timeline.date)),
            .float2(CGPoint(x: size.width, y: size.height))
          )
        )
    }
  }

  /// Sweep position in [0, 1]. Computed in `Double` before converting to
  /// `Float` for the shader, so the large absolute timestamps stay precise.
  private func progress(at date: Date) -> Float {
    if reduceMotion { return 0.5 }
    let seconds = date.timeIntervalSinceReferenceDate
    return Float(seconds.truncatingRemainder(dividingBy: duration) / duration)
  }
}
