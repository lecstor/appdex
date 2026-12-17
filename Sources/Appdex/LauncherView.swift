import AppKit
import AppdexCore
import SwiftUI

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @FocusState private var searchFocused: Bool

    private let grid = Array(
        repeating: GridItem(.fixed(104), spacing: 8),
        count: LauncherModel.columns
    )

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider().opacity(0.4)
            content
        }
        .frame(width: 800, height: 560)
        .background(VisualEffectBackground())
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { searchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search apps", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .regular))
                .focused($searchFocused)
                .accessibilityLabel("Search apps")
            Text("\(model.results.count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.tertiary)
            Button {
                model.onOpenSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private var content: some View {
        if model.results.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "questionmark.app.dashed")
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
                Text(model.allApps.isEmpty ? "Scanning…" : "No apps match “\(model.query)”")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: grid, spacing: 8) {
                        ForEach(Array(model.results.enumerated()), id: \.element.id) { index, app in
                            // Hover only highlights; it never moves the keyboard
                            // selection, so Enter can't launch whatever happens
                            // to be under a stationary pointer.
                            // (Hover state lives on the model: `@State` is a macro in
                            // the macOS 26 SDK and needs Xcode's macro plugins.)
                            AppTile(
                                app: app,
                                subtitle: model.subtitles[app.id],
                                selected: index == model.selectedIndex,
                                hovered: model.hoveredID == app.id,
                                onHover: { inside in
                                    if inside { model.hoveredID = app.id }
                                    else if model.hoveredID == app.id { model.hoveredID = nil }
                                }
                            )
                                .id(app.id)
                                .onTapGesture { model.launch(app) }
                                .contextMenu {
                                    Button("Open") { model.launch(app) }
                                    Button("Show in Finder") { model.reveal(app) }
                                }
                        }
                    }
                    // 7 × 104 + 6 × 8 = 776; 12pt each side fills the 800pt panel.
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
                }
                .onChange(of: model.selectedIndex) { _, index in
                    guard model.results.indices.contains(index) else { return }
                    proxy.scrollTo(model.results[index].id)
                }
                .onChange(of: model.query) {
                    if let first = model.results.first { proxy.scrollTo(first.id, anchor: .top) }
                }
                // Reopening starts at the top even if neither query nor
                // selection changed since last time.
                .onChange(of: model.focusToken) {
                    if let first = model.results.first { proxy.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }
}

private struct AppTile: View {
    let app: AppEntry
    /// Where the app lives; only set when another app has the same name.
    let subtitle: String?
    let selected: Bool
    let hovered: Bool
    let onHover: (Bool) -> Void

    private var highlight: Color {
        if selected { return Color.accentColor.opacity(0.28) }
        if hovered { return Color.primary.opacity(0.08) }
        return .clear
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: IconCache.shared.icon(for: app))
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
            VStack(spacing: 1) {
                Text(app.name)
                    .font(.system(size: 11.5))
                    // Keep the tile height fixed: one line of name when a
                    // location label needs the second line.
                    .lineLimit(subtitle == nil ? 2 : 1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .multilineTextAlignment(.center)
            .frame(height: 30, alignment: .top)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(width: 104)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(highlight)
        )
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .help(app.url.path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.map { "\(app.name), \($0)" } ?? app.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Workspace icon lookups are not free; cache them per bundle path, and
/// reload when the app has been updated. The modification date comes from the
/// background scan (`AppEntry.modified`), so a lookup never touches the disk;
/// this runs for every visible tile on each redraw (e.g. on hover).
@MainActor
final class IconCache {
    static let shared = IconCache()
    private var cache: [String: (image: NSImage, modified: Date?)] = [:]

    func icon(for app: AppEntry) -> NSImage {
        if let cached = cache[app.id], cached.modified == app.modified { return cached.image }
        let image = NSWorkspace.shared.icon(forFile: app.url.path)
        image.size = NSSize(width: 128, height: 128)
        cache[app.id] = (image, app.modified)
        return image
    }

    /// Drops icons for apps that no longer exist or have changed on disk.
    func prune(keeping apps: [AppEntry]) {
        let modified = Dictionary(apps.map { ($0.id, $0.modified) }, uniquingKeysWith: { first, _ in first })
        cache = cache.filter { key, value in
            guard let current = modified[key] else { return false }
            return current == value.modified
        }
    }

    func clear() { cache.removeAll() }
}
