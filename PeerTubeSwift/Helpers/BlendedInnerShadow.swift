//
//  BlendedInnerShadow.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 01.12.26.
//

import SwiftUI

struct BlendedInnerShadow<S: Shape>: ViewModifier {
  let shape: S
  let neutral: Color
  let shadow: ShadowStyle
  let blendMode: BlendMode

  func body(content: Content) -> some View {
    content.overlay {
      shape
        .fill(neutral.shadow(shadow))
        .blendMode(blendMode)
    }
  }
}

extension View {
  func topHighlight(opacity: Double, radius: CGFloat, y: CGFloat, enabled: Bool = true) -> some View
  {
    modifier(
      BlendedInnerShadow(
        shape: Capsule(),
        neutral: .black,
        shadow: .inner(color: .white.opacity(enabled ? opacity : 0), radius: radius, y: y),
        blendMode: .plusLighter
      )
    )
  }

  func bottomShadow(opacity: Double, radius: CGFloat, y: CGFloat, enabled: Bool = true) -> some View
  {
    modifier(
      BlendedInnerShadow(
        shape: Capsule(),
        neutral: .white,
        shadow: .inner(color: .black.opacity(enabled ? opacity : 0), radius: radius, y: y),
        blendMode: .plusDarker
      )
    )
  }
}
