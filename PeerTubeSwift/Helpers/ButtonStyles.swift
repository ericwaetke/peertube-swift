//
//  ButtonStyles.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 28.07.26.
//

import FontKit
import SwiftUI

enum RiverButtonLargeType {
  case primary
  case secondary
  case destructive
  case plain

  var backgroundResting: Color {
    switch self {
    case .primary:
      return Color.Fill.primary
    case .secondary:
      return Color.Fill.secondary
    case .destructive:
      return Color.Fill.destructive
    case .plain:
      return Color.clear
    }
  }

  var backgroundPressed: Color {
    switch self {
    case .primary:
      return backgroundResting.mix(with: .black, by: 0.2)
    case .plain:
      return Color.Fill.transparentPrimary
    default:
      return backgroundResting.mix(with: .black, by: 0.1)
    }
  }

  var foregroundStyle: Color {
    switch self {
    case .primary:
      return Color.Label.inverted
    case .secondary:
      return Color.Label.action
    case .destructive:
      return Color.Label.destructive
    case .plain:
      return Color.Label.action
    }
  }
}

struct RiverButtonLarge: ButtonStyle {
  let type: RiverButtonLargeType
  let foregroundStyle: Color

  init(type: RiverButtonLargeType) {
    self.type = type
    self.foregroundStyle = type.foregroundStyle
  }

  init(type: RiverButtonLargeType, foregroundStyle: Color) {
    self.type = type
    self.foregroundStyle = foregroundStyle
  }

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label
      .lineLimit(1)
      .font(CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 17, relativeTo: .body))
      .padding(.horizontal, 20)
      .padding(.vertical, 4)
      .frame(height: 52)
      .foregroundStyle(foregroundStyle)
      .clipShape(Capsule())
      .background {
        Capsule()
          .fill(
            RiverButtonLargeShadow(
              color: configuration.isPressed ? type.backgroundPressed : type.backgroundResting
            )
          )
      }
      .topHighlight(opacity: 0.14, radius: 4, y: 2, enabled: type != .plain)
      .bottomShadow(opacity: 0.1, radius: 2, y: -1, enabled: type != .plain)
      .compositingGroup()
      .colorEffect(ShaderLibrary.grain())
      .overlay {
        if type != .plain {
          Capsule()
            .fill(
              .clear

            )
            .stroke(Color.Border.primary, lineWidth: 0.3)
            .blendMode(.normal)

        }
      }
      .opacity(isEnabled ? 1 : 0.4)
      .animation(.easeInOut(duration: 0.15), value: isEnabled)
  }
}

// Overview on ShapeStyle Usage (e.g. light or dark color scheme) https://developer.apple.com/documentation/swiftui/shapestyle
struct RiverButtonLargeShadow: ShapeStyle {
  let color: Color
  func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
    return
      color
      .shadow(
        .drop(color: .black.opacity(0.15), radius: 2, y: 2)
      )
  }
}

enum RiverButtonToolbarType {
  case primary
  case secondary
  case plain

  var backgroundResting: Color {
    switch self {
    case .primary:
      return Color.Fill.primary
    case .secondary:
      return Color.Fill.secondary
    case .plain:
      return Color.clear
    }
  }

  var backgroundPressed: Color {
    switch self {
    case .primary:
      return backgroundResting.mix(with: .black, by: 0.2)
    case .secondary:
      return backgroundResting.mix(with: .black, by: 0.1)
    case .plain:
      return Color.Fill.transparentPrimary
    }
  }

  var foregroundStyle: Color {
    switch self {
    case .primary:
      return Color.Label.inverted
    case .secondary, .plain:
      return Color.Label.action
    }
  }
}

struct RiverButtonToolbar: ButtonStyle {
  let type: RiverButtonToolbarType

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label
      .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
      .padding(.horizontal, 16)
      .padding(.vertical, 4)
      .frame(height: 44)
      .foregroundStyle(type.foregroundStyle)
      .clipShape(Capsule())
      .background {
        Capsule()
          .fill(
            RiverButtonLargeShadow(
              color: configuration.isPressed ? type.backgroundPressed : type.backgroundResting
            )
          )
      }
      .topHighlight(opacity: 0.14, radius: 4, y: 2, enabled: type != .plain)
      .bottomShadow(opacity: 0.1, radius: 2, y: -1, enabled: type != .plain)
      .overlay {
        if type != .plain {
          Capsule()
            .stroke(Color.Border.primary, lineWidth: 0.3)
        }
      }
      .colorEffect(ShaderLibrary.grain())
      .compositingGroup()
      .opacity(isEnabled ? 1 : 0.4)
      .animation(.easeInOut(duration: 0.15), value: isEnabled)
  }
}

enum RiverButtonSmallType {
  case primary
  case secondary
  case plain

  var backgroundResting: Color {
    switch self {
    case .primary:
      return Color.Fill.primary
    case .secondary:
      return Color.Fill.secondary
    case .plain:
      return Color.clear
    }
  }

  var backgroundPressed: Color {
    switch self {
    case .primary:
      return backgroundResting.mix(with: .black, by: 0.2)
    case .secondary:
      return backgroundResting.mix(with: .black, by: 0.1)
    case .plain:
      return Color(uiColor: .secondarySystemFill)
    }
  }

  var foregroundStyle: Color {
    switch self {
    case .primary:
      return Color.Label.inverted
    case .secondary:
      return Color.Label.action
    case .plain:
      return Color.Label.action
    }
  }
}

struct RiverButtonSmall: ButtonStyle {
  let type: RiverButtonSmallType

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label
      .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 15, relativeTo: .subheadline))
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
      .frame(height: 28)
      .foregroundStyle(type.foregroundStyle)
      .clipShape(Capsule())
      .background {
        Capsule()
          .fill(
            RiverButtonLargeShadow(
              color: configuration.isPressed ? type.backgroundPressed : type.backgroundResting
            )
          )
      }
      .topHighlight(opacity: 0.14, radius: 2, y: 1, enabled: type != .plain)
      .bottomShadow(opacity: 0.1, radius: 1, y: -1, enabled: type != .plain)
      .overlay {
        if type != .plain {
          Capsule()
            .stroke(Color.Border.primary, lineWidth: 0.3)
        }
      }
      .colorEffect(ShaderLibrary.grain())
      .compositingGroup()
      .opacity(isEnabled ? 1 : 0.4)
      .animation(.easeInOut(duration: 0.15), value: isEnabled)
  }
}

struct RiverButtonSmallShadow: ShapeStyle {
  let color: Color
  func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
    return
      color
      .shadow(
        .drop(color: .black.opacity(0.15), radius: 2, y: 2)
      )
  }
}

struct RiverButtonToggleType {
  let active: Bool

  var backgroundResting: Color {
    if active {
      return Color.Fill.primary
    } else {
      return Color.Fill.transparentPrimary
    }
  }

  var backgroundPressed: Color {
    if active {
      return backgroundResting.mix(with: .black, by: 0.2)
    } else {
      return Color.Fill.transparentTertiary
    }
  }

  var foregroundStyle: Color {
    if active {
      return Color.Label.inverted
    } else {
      return Color.Label.secondary
    }
  }
}

struct RiverButtonToggle: ButtonStyle {
  let type: RiverButtonToggleType

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label
      .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 15, relativeTo: .subheadline))
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
      .frame(height: 28)
      .foregroundStyle(type.foregroundStyle)
      .clipShape(Capsule())
      .background {
        Capsule()
          .fill(configuration.isPressed ? type.backgroundPressed : type.backgroundResting)
      }
      .overlay {
        Capsule()
          .stroke(Color.Border.primary, lineWidth: 0.3)
      }
      .colorEffect(ShaderLibrary.grain())
      .compositingGroup()
      .opacity(isEnabled ? 1 : 0.4)
      .animation(.easeInOut(duration: 0.15), value: isEnabled)
  }

  init(active: Bool) {
    self.type = RiverButtonToggleType(active: active)
  }
}

#Preview {
  @Previewable @State var primaryButtonVisible = true
  @Previewable @State var toolbarButtonVisible = true
  @Previewable @State var smallButtonVisible = true

  ScrollView {
    HStack {
      VStack {
        VStack(alignment: .leading, spacing: 24) {
          Text("River Button Large").font(.headline)
          HStack {
            if primaryButtonVisible {
              Button("Primary") {
                Task {
                  withAnimation {
                    primaryButtonVisible = false
                  }

                  try await Task.sleep(for: .seconds(1))

                  withAnimation {
                    primaryButtonVisible = true
                  }
                }
              }
              .buttonStyle(RiverButtonLarge(type: .primary))
              .transition(.offset(y: 50).combined(with: .blurReplace))
            }
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonLarge(type: .primary))
            Button("Primary Disabled") {}
              .buttonStyle(RiverButtonLarge(type: .primary))
              .disabled(true)
          }
          HStack {
            Button("Secondary") {}
              .buttonStyle(RiverButtonLarge(type: .secondary))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonLarge(type: .secondary))
            Button("Secondary Disabled") {}
              .buttonStyle(RiverButtonLarge(type: .secondary))
              .disabled(true)
          }
          HStack {
            Button("Destructive") {}
              .buttonStyle(RiverButtonLarge(type: .destructive))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonLarge(type: .destructive))
            Button("Destructive Disabled") {}
              .buttonStyle(RiverButtonLarge(type: .destructive))
              .disabled(true)
          }
          HStack {
            Button("Plain") {}
              .buttonStyle(RiverButtonLarge(type: .plain))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonLarge(type: .plain))
            Button("Plain Disabled") {}
              .buttonStyle(RiverButtonLarge(type: .plain))
              .disabled(true)
            Button("red") {}
              .buttonStyle(RiverButtonLarge(type: .plain, foregroundStyle: .red))
          }
        }
        .padding()

        VStack(alignment: .leading, spacing: 24) {
          Text("River Button Toolbar").font(.headline)
          HStack {
            if toolbarButtonVisible {
              Button("Primary") {
                Task {
                  withAnimation {
                    toolbarButtonVisible = false
                  }

                  try await Task.sleep(for: .seconds(1))

                  withAnimation {
                    toolbarButtonVisible = true
                  }
                }
              }
              .buttonStyle(RiverButtonToolbar(type: .primary))
              .transition(.offset(y: 50).combined(with: .blurReplace))
            }
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonToolbar(type: .primary))
            Button("Primary Disabled") {}
              .buttonStyle(RiverButtonToolbar(type: .primary))
              .disabled(true)
          }
          HStack {
            Button("Secondary") {}
              .buttonStyle(RiverButtonToolbar(type: .secondary))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonToolbar(type: .secondary))
            Button("Secondary Disabled") {}
              .buttonStyle(RiverButtonToolbar(type: .secondary))
              .disabled(true)
          }
          HStack {
            Button("Plain") {}
              .buttonStyle(RiverButtonToolbar(type: .plain))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonToolbar(type: .plain))
            Button("Plain Disabled") {}
              .buttonStyle(RiverButtonToolbar(type: .plain))
              .disabled(true)
          }
        }
        .padding()

        VStack(alignment: .leading, spacing: 24) {
          Text("River Button Small").font(.headline)
          HStack {
            if smallButtonVisible {
              Button("Primary") {
                Task {
                  withAnimation {
                    smallButtonVisible = false
                  }

                  try await Task.sleep(for: .seconds(1))

                  withAnimation {
                    smallButtonVisible = true
                  }
                }
              }
              .buttonStyle(RiverButtonSmall(type: .primary))
              .transition(.offset(y: 50).combined(with: .blurReplace))
            }
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonSmall(type: .primary))
            Button("Primary Disabled") {}
              .buttonStyle(RiverButtonSmall(type: .primary))
              .disabled(true)
          }

          HStack {
            Button("Secondary") {}
              .buttonStyle(RiverButtonSmall(type: .secondary))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonSmall(type: .secondary))
            Button("Secondary Disabled") {}
              .buttonStyle(RiverButtonSmall(type: .secondary))
              .disabled(true)
          }

          HStack {
            Button("Plain") {}
              .buttonStyle(RiverButtonSmall(type: .plain))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonSmall(type: .plain))
            Button("Plain Disabled") {}
              .buttonStyle(RiverButtonSmall(type: .plain))
              .disabled(true)
          }
        }
        .padding()

        VStack(alignment: .leading, spacing: 24) {
          Text("River Button Toggle").font(.headline)
          HStack {
            Button("Inactive") {}
              .buttonStyle(RiverButtonToggle(active: false))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonToggle(active: false))
            Button("Inactive Disabled") {}
              .buttonStyle(RiverButtonToggle(active: false))
              .disabled(true)
          }
          HStack {
            Button("Active") {}
              .buttonStyle(RiverButtonToggle(active: true))
            Button {
            } label: {
              Image(systemName: "ellipsis")
            }
            .buttonStyle(RiverButtonToggle(active: true))
            Button("Active disabled") {}
              .buttonStyle(RiverButtonToggle(active: true))
              .disabled(true)
          }
        }
        .padding()
      }

      Spacer()
    }
  }
}
