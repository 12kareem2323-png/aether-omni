import SwiftUI
import UniformTypeIdentifiers

#if canImport(LiquidGlass)
  import LiquidGlass
#endif

/// Place in the active vault folder's empty state or toolbar. The host
/// captures that folder's bookmark and calls the generated importDrop binding.
/// The operation is synchronous Rust work, dispatched away from the UI.
public struct ImportDestination: View {
  public typealias Import = @Sendable (URL) throws -> String
  private let performImport: Import
  @State private var feedback = ""
  @State private var picking = false
  @State private var busy = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  public init(performImport: @escaping Import) {
    self.performImport = performImport
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label("Import into this folder", systemImage: "tray.and.arrow.down")
        .font(.headline)
      Button(busy ? "Importing…" : "Choose files…") { picking = true }
        .disabled(busy)
      if !feedback.isEmpty { Text(feedback).font(.callout).textSelection(.enabled) }
    }
    .padding()
    .background { backdrop }
    .dropDestination(for: URL.self) { items, _ in
      guard !busy, !items.isEmpty else { return false }
      start(items)
      return true
    }
    .fileImporter(
      isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls): start(urls)
      case .failure(let error): feedback = error.localizedDescription
      }
    }
  }

  @ViewBuilder private var backdrop: some View {
    let shape = RoundedRectangle(cornerRadius: 14)
    if reduceTransparency {
      shape.fill(.background)
    } else {
      #if os(iOS) && canImport(LiquidGlass)
        if #available(iOS 26, *) {
          shape.fill(.clear).modifier(GlassEffectModifier(configuration: .default))
        } else {
          shape.fill(.regularMaterial)
        }
      #elseif os(macOS)
        if #available(macOS 26, *) {
          shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
          shape.fill(.regularMaterial)
        }
      #else
        shape.fill(.regularMaterial)
      #endif
    }
  }

  @MainActor private func start(_ urls: [URL]) {
    guard !busy else { return }
    busy = true
    let operation = performImport
    Task {
      let messages = await Task.detached(priority: .userInitiated) {
        urls.map { url -> String in
          let grant = url.isFileURL && url.startAccessingSecurityScopedResource()
          defer { if grant { url.stopAccessingSecurityScopedResource() } }
          do { return try operation(url) } catch {
            return "\(url.lastPathComponent): \(error.localizedDescription)"
          }
        }
      }.value
      feedback = messages.joined(separator: "\n")
      busy = false
    }
  }
}
