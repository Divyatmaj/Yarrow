import SwiftUI

/// SwiftUI's `State` property wrapper under another name. In recent SDKs `@State` resolves to a
/// macro whose plug-in ships only with full Xcode, so with just the Command Line Tools views
/// fail to compile ("cannot assign to property: 'self' is immutable"). The alias names the
/// wrapper type directly and behaves the same.
typealias ViewState = SwiftUI.State
