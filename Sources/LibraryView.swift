import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Every wallpaper as a grid of previews. Clicking one switches to it.
struct LibraryView: View {
    @ObservedObject var preferences: Preferences
    let renderer: Renderer
    let thumbnails: Thumbnails
    let displays: [DisplayInfo]
    @State private var display = NSScreen.main?.uuid ?? ""
    /// Empty until the folder has been read.
    @State private var files: [Library.Item]?
    @State private var adding = false
    @State private var dropping = false
    @State private var problem: String?

    private var folder: URL { preferences.settings.libraryFolder }
    private var target: String { displays.contains { $0.id == display } ? display : displays.first?.id ?? "" }
    private var selected: Wallpaper { preferences.settings[target] }
    private var scenes: [Library.Item] { Scene.allCases.map { Library.Item(wallpaper: .scene($0)) } }
    /// Videos picked before there was a library, or before the folder was changed.
    private var elsewhere: [Library.Item] {
        guard let files else { return [] }
        let listed = Set(files.map(\.wallpaper))
        let used = preferences.settings.perDisplay ? displays.map { preferences.settings[$0.id] } : [selected]
        return Set(used).subtracting(listed).compactMap { $0.file.flatMap(Library.item) }.sorted { $0.wallpaper.title < $1.wallpaper.title }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Toggle("Different wallpaper on each display", isOn: $preferences.settings.perDisplay)
                Spacer()
                if preferences.settings.perDisplay {
                    Picker("Display", selection: Binding(get: { target }, set: { display = $0 })) { ForEach(displays) { Text($0.name).tag($0.id) } }.fixedSize()
                }
            }
            .frame(minHeight: 24).padding(.horizontal, 20).padding(.vertical, 10)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 16) {
                    // One list, because a lazy grid mixes up tiles that move between lists.
                    ForEach(scenes + (files ?? []) + elsewhere) { tile($0) }
                }
                .padding(20)
                if files?.isEmpty == true { Text("Drop videos or pictures here to add them.").foregroundStyle(.secondary).padding(.bottom, 20) }
            }
            .overlay { if dropping { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).padding(4).allowsHitTesting(false) } }
            .dropDestination(for: URL.self) { urls, _ in add(urls); return true } isTargeted: { dropping = $0 }
            Divider()
            if let problem { Text(problem).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10) }
            HStack {
                Text((folder.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(folder.path)
                Button("Show in Finder", action: showFolder)
                Button("Change Folder…", action: changeFolder)
                Spacer()
                if adding { ProgressView().controlSize(.small) }
                Button("Add…", action: chooseFiles).disabled(adding)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .task(id: folder) {
            // Also catches changes made in Finder. The view, and so this loop, only exists while the window is open.
            while !Task.isCancelled {
                let folder = folder, found = await Task.detached { Library.items(in: folder) }.value
                if !Task.isCancelled, found != files { files = found }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func tile(_ item: Library.Item) -> some View {
        Tile(item: item, selected: item.wallpaper == selected, renderer: renderer, thumbnails: thumbnails) { preferences.settings[target] = item.wallpaper }
            .contextMenu {
                if let file = item.wallpaper.file {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                    if files?.contains(item) == true { Button("Move to Trash") { trash(item, file) } }
                }
            }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Library.videos + Library.pictures
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.begin { if $0 == .OK { add(panel.urls) } }
    }

    private func add(_ urls: [URL]) {
        let folder = folder
        adding = true
        Task {
            let (added, failure) = await Task.detached {
                var added: [Wallpaper] = [], failure: String?
                for url in urls { do { added.append(try Library.add(url, to: folder)) } catch { failure = error.localizedDescription } }
                return (added, failure)
            }.value
            files = Library.items(in: folder)
            // Someone adding a single file most likely wants to see it.
            if urls.count == 1, let only = added.first { preferences.settings[target] = only }
            problem = failure
            adding = false
        }
    }

    private func trash(_ item: Library.Item, _ file: URL) {
        NSWorkspace.shared.recycle([file]) { _, error in
            DispatchQueue.main.async {
                problem = error?.localizedDescription
                guard error == nil else { return }
                files?.removeAll { $0 == item }
                preferences.settings.forget(item.wallpaper)
            }
        }
    }

    private func showFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func changeFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "Use Folder"
        panel.begin { if $0 == .OK, let url = panel.url { preferences.settings.folder = url.path == Library.standardFolder.path ? nil : url.path } }
    }
}

private struct Tile: View {
    let item: Library.Item
    let selected: Bool
    let renderer: Renderer
    let thumbnails: Thumbnails
    let choose: () -> Void
    @State private var picture: CGImage?
    @State private var hovering = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                Color.black.opacity(0.25)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() } }
                    .overlay { if hovering, picture != nil, !item.wallpaper.isImage { LivePreview(wallpaper: item.wallpaper, renderer: renderer) } }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : .primary.opacity(0.12), lineWidth: selected ? 4 : 1) }
                    .allowsHitTesting(false)
                Text(item.wallpaper.title).lineLimit(1).truncationMode(.middle).fontWeight(selected ? .semibold : .regular)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(item.wallpaper.title)
        .accessibilityLabel(item.wallpaper.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: item) { picture = await thumbnails.image(for: item) }
    }
}

private struct LivePreview: NSViewRepresentable {
    let wallpaper: Wallpaper
    let renderer: Renderer

    func makeNSView(context _: Context) -> NSView {
        let view = makeWallpaperView(wallpaper, renderer: renderer)
        // Carries on from the moment shown in the still picture.
        (view as? SceneView)?.seconds = 20
        view.playing = true
        return view
    }

    func updateNSView(_: NSView, context _: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator _: ()) { (view as? WallpaperView)?.playing = false }
}
