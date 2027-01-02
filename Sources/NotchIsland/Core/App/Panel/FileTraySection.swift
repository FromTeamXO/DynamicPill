import AppKit
import SwiftUI

// Compositing the dial as one fixed-size view keeps the symbol and both
// rings concentric when the preset row disappears and the panel resizes.
struct TimerDial: View {
    let fraction: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(PremiumPalette.amber.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(PremiumPalette.amber, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: fraction)
            Image(systemName: "timer")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PremiumPalette.amber)
        }
        .frame(width: 40, height: 40)
        .padding(2) // Keep the entire 3-point stroke inside the compositing layer.
        .drawingGroup()
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

struct FileSection: View {
    private enum SubTab: String, CaseIterable {
        case files
        case clipboard
    }

    let model: ActivityModel
    @ObservedObject var trayManager: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var clipboard: ClipboardHistoryManager
    @ObservedObject var snippets: SnippetsAndLauncherStore
    let targeted: Bool
    let pinTray: () -> Void
    @State private var activeSubTab: SubTab = .files
    @State private var convertStatus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        model: ActivityModel,
        trayManager: DropTrayManager,
        airDrop: AirDropController,
        receipts: AirDropReceipts,
        clipboard: ClipboardHistoryManager,
        snippets: SnippetsAndLauncherStore,
        targeted: Bool,
        pinTray: @escaping () -> Void
    ) {
        self.model = model
        self.trayManager = trayManager
        self.airDrop = airDrop
        self.receipts = receipts
        self.clipboard = clipboard
        self.snippets = snippets
        self.targeted = targeted
        self.pinTray = pinTray
    }

    var body: some View {
        VStack(spacing: 10) {
            // Titanium sub-switcher header: Files (N) | Clipboard (N) + Paste + AirDrop
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    subTabButton(.files, label: "Files", count: trayManager.items.count)
                    subTabButton(.clipboard, label: "Clipboard", count: clipboard.entries.count)
                }
                .padding(2)
                .background(PremiumPalette.cardRecessed, in: Capsule())
                .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))

                Spacer(minLength: 2)

                Button {
                    pinTray()
                    trayManager.pasteFromClipboard()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Paste")
                    }
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.88))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(PremiumPalette.cardRecessed, in: Capsule())
                    .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .help("Paste file, image, or text from clipboard")

                Button {
                    airDrop.present(trayManager.items.map(\.url))
                } label: {
                    HStack(spacing: 3.5) {
                        if let status = airDrop.status {
                            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || status != .active)) { context in
                                TransferMark(status: status, phase: (context.date.timeIntervalSinceReferenceDate / 1.25).truncatingRemainder(dividingBy: 1), compact: true)
                            }
                        } else {
                            AirDropMark()
                        }
                        Text(trayManager.items.count > 1 ? "Send All" : "AirDrop")
                    }
                    .foregroundStyle(PremiumPalette.slateBlue)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(PremiumPalette.slateBlue.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(PremiumPalette.slateBlue.opacity(0.32), lineWidth: 0.55))
                }
                .disabled(airDrop.isPresenting || trayManager.importing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .buttonStyle(PressStyle())

            if activeSubTab == .clipboard {
                clipboardView
                    .transition(.opacity)
            } else {
                filesView
                    .transition(.opacity)
            }

            if let convertStatus {
                Text(convertStatus)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PremiumPalette.slateBlue)
            } else if trayManager.importing {
                Text("Adding files…")
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            } else if let message = trayManager.notice {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            } else if let url = receipts.latest {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    HStack(spacing: 6) {
                        AirDropMark()
                        Text("Received \(url.lastPathComponent)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "folder")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.9))
            } else if let message = airDrop.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: activeSubTab)
        .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: trayManager.notice)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: trayManager.items)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: targeted)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: receipts.latest)
    }

    private func subTabButton(_ tab: SubTab, label: String, count: Int) -> some View {
        let selected = activeSubTab == tab
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80)) {
                activeSubTab = tab
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? PremiumPalette.obsidianBottom : PremiumPalette.slateBlue)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(selected ? PremiumPalette.pearl : PremiumPalette.slateBlue.opacity(0.16), in: Capsule())
                }
            }
            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? PremiumPalette.cardElevated : Color.clear)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.14) : Color.clear, lineWidth: 0.55)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    @ViewBuilder
    private var filesView: some View {
        if trayManager.items.isEmpty {
            VStack(spacing: 5) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(targeted ? PremiumPalette.pearl : PremiumPalette.inkSecondary)
                    .scaleEffect(targeted && !reduceMotion ? 1.14 : 1.0)
                Text(targeted ? "Release to stage files" : "Drop files here or on the notch")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(targeted ? PremiumPalette.pearl : PremiumPalette.inkPrimary.opacity(0.86))
                Text("Right-click any file to convert, zip, or create GIF")
                    .font(.system(size: 9.5))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(targeted ? PremiumPalette.slateBlue.opacity(0.10) : PremiumPalette.cardRecessed.opacity(0.65))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: targeted
                                ? [PremiumPalette.pearl.opacity(0.68), PremiumPalette.slateBlue.opacity(0.55)]
                                : [Color.white.opacity(0.16), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: targeted ? 1.25 : 0.9, dash: [5, 4])
                    )
            }
        } else {
            VStack(spacing: 6) {
                ForEach(trayManager.items) { item in
                    trayItemRow(item)
                }
                if trayManager.items.count > 1 {
                    HStack {
                        Spacer()
                        Button("Clear All") {
                            trayManager.clearAll()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .disabled(trayManager.importing)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var clipboardView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                TextField("Search text, file, or OCR text…", text: $clipboard.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !clipboard.searchQuery.isEmpty {
                    Button { clipboard.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(PremiumPalette.cardRecessed, in: Capsule())
            .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))

            HStack {
                HStack(spacing: 4) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(PremiumPalette.sage)
                    Text("Password-manager safe · RAM-only")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer()
                if !snippets.snippets.isEmpty {
                    Menu {
                        ForEach(snippets.snippets) { snippet in
                            Button {
                                _ = snippets.pasteSnippet(snippet)
                                model.haptics.perform(.generic)
                                model.showBriefNotice(
                                    "Copied · \(snippet.title)",
                                    symbol: "text.badge.plus",
                                    color: PremiumPalette.sage,
                                    seconds: 1.8
                                )
                            } label: {
                                Text(snippet.trigger.isEmpty ? snippet.title : "\(snippet.title) (\(snippet.trigger))")
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "text.badge.plus")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("Snippets")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(PremiumPalette.pearl)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if clipboard.entries.contains(where: { !$0.isPinned }) {
                    Button("Clear Unpinned") { clipboard.clearUnpinned() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.amber.opacity(0.92))
                }
                if !clipboard.entries.isEmpty {
                    Button("Clear All") { clipboard.clearAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.rose.opacity(0.9))
                }
            }

            let items = clipboard.filteredEntries
            if items.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 15))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    Text(clipboard.searchQuery.isEmpty ? "Copy text, images, or files to capture." : "No matching clipboard entries.")
                        .font(.system(size: 11))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                VStack(spacing: 5) {
                    ForEach(items.prefix(12)) { entry in
                        HStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(PremiumPalette.slateBlue.opacity(0.13))
                                Image(systemName: entry.kind == .image ? "photo" : (entry.kind == .file ? "doc.fill" : "text.alignleft"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(PremiumPalette.slateBlue)
                            }
                            .frame(width: 26, height: 26)

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(entry.displayTitle)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.92))
                                    .lineLimit(1)
                                if let ocr = entry.ocrText, !ocr.isEmpty {
                                    HStack(spacing: 4) {
                                        Text("OCR")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(PremiumPalette.sage)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 0.5)
                                            .background(PremiumPalette.sage.opacity(0.14), in: Capsule())
                                        Text(ocr)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(PremiumPalette.inkSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            if let ocr = entry.ocrText, !ocr.isEmpty {
                                Button("OCR") { clipboard.copyOCRText(entry) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help("Copy recognized OCR text")
                            }
                            let transformSource: String? = (entry.kind == .text && !entry.text.isEmpty)
                                ? entry.text
                                : ((entry.ocrText?.isEmpty == false) ? entry.ocrText : nil)
                            if let sourceText = transformSource {
                                Menu {
                                    ForEach(ClipboardTransform.allCases) { transform in
                                        Button {
                                            if ClipboardTransforms.applyAndCopy(transform, to: sourceText) != nil {
                                                model.haptics.perform(.generic)
                                                model.showBriefNotice(
                                                    "Copied · \(transform.shortLabel)",
                                                    symbol: transform.symbol,
                                                    color: PremiumPalette.sage,
                                                    seconds: 1.8
                                                )
                                            } else {
                                                model.showBriefNotice(
                                                    "Invalid \(transform.shortLabel) input",
                                                    symbol: "exclamationmark.triangle.fill",
                                                    color: PremiumPalette.amber,
                                                    seconds: 2.0
                                                )
                                            }
                                        } label: {
                                            Label(transform.title, systemImage: transform.symbol)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "wand.and.stars")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(PremiumPalette.champagne)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .help("Transform clipboard text")
                            }
                            Button { clipboard.togglePin(id: entry.id) } label: {
                                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(entry.isPinned ? PremiumPalette.amber : PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help(entry.isPinned ? "Unpin entry" : "Pin entry")
                            Button { _ = clipboard.copyPlainText(id: entry.id) } label: {
                                Image(systemName: "doc.plaintext")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Copy as plain text")
                            Button { _ = clipboard.sendToFileTray(id: entry.id, tray: trayManager) } label: {
                                Image(systemName: "tray.and.arrow.down")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Send to File Tray")
                            Button("Copy") { clipboard.copyToClipboard(entry) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            Button { clipboard.remove(entry) } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete entry")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background { ObsidianCardSurface(cornerRadius: 10) }
                    }
                }
            }
        }
    }

    private func formattedFileSize(for url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let bytes = values.fileSize else { return "File" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func trayItemRow(_ item: TrayItem) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: trayManager.icon(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .padding(3)
                .background(PremiumPalette.cardElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(formattedFileSize(for: item.url))
                    .font(.system(size: 9.5))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Button { airDrop.present([item.url]) } label: {
                    AirDropMark()
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.slateBlue)
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.slateBlue.opacity(0.13), in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.slateBlue.opacity(0.28), lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .disabled(airDrop.isPresenting)
                .help("AirDrop \(item.fileName)")

                Button { trayManager.reveal(item) } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.80))
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.cardRecessed, in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .help("Reveal in Finder")

                Button { trayManager.remove(item) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.cardRecessed, in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .help("Remove from tray")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { ObsidianCardSurface(cornerRadius: 12) }
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("Open") { trayManager.open(item) }
            Button("Reveal in Finder") { trayManager.reveal(item) }
            Divider()
            let ext = item.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp"].contains(ext) {
                Menu("Convert Image") {
                    ForEach(QuickImageFormat.allCases) { format in
                        Button("Convert to \(format.title)") {
                            let dir = convertOutputDir()
                            runConvert("Converting to \(format.title)") {
                                try await FileQuickConvert.convertImage(at: item.url, to: format, in: dir)
                            }
                        }
                    }
                }
            }
            if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                Button("Convert Video → GIF") {
                    let dir = convertOutputDir()
                    runConvert("Creating GIF") {
                        try await FileQuickConvert.videoToGIF(at: item.url, in: dir)
                    }
                }
            }
            Button("Zip") {
                let dir = convertOutputDir()
                runConvert("Zipping") {
                    try await FileQuickConvert.zip(url: item.url, in: dir)
                }
            }
            if ext == "zip" {
                Button("Unzip") {
                    let dir = convertOutputDir()
                    runConvert("Unzipping") {
                        try await FileQuickConvert.unzip(url: item.url, in: dir)
                    }
                }
            }
            Divider()
            Button("Remove") { trayManager.remove(item) }
        }
    }

    private func convertOutputDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DynamicPillConvert", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func runConvert(_ label: String, work: @escaping () async throws -> URL) {
        convertStatus = "\(label)…"
        Task {
            do {
                let outURL = try await work()
                _ = trayManager.addFiles(urls: [outURL])
                convertStatus = "Added \(outURL.lastPathComponent)"
            } catch {
                convertStatus = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(3))
            convertStatus = nil
        }
    }

    private func trayItemCard(_ item: TrayItem) -> some View {
        VStack(spacing: 5) {
            Image(nsImage: trayManager.icon(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 32, height: 32)

            Text(item.fileName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .frame(width: 66)

            HStack(spacing: 6) {
                Button { airDrop.present([item.url]) } label: {
                    AirDropMark()
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.slateBlue)
                }
                .buttonStyle(PressStyle())
                .disabled(airDrop.isPresenting)
                .help("AirDrop \(item.fileName)")
                .accessibilityLabel("AirDrop \(item.fileName)")

                SharePickerButton(url: item.url)

                Button {
                    trayManager.reveal(item)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .buttonStyle(PressStyle())

                Button {
                    trayManager.remove(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { ObsidianCardSurface(cornerRadius: 14) }
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("Open") { trayManager.open(item) }
            Button("Reveal in Finder") { trayManager.reveal(item) }
            Divider()
            let ext = item.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp"].contains(ext) {
                Menu("Convert Image") {
                    ForEach(QuickImageFormat.allCases) { format in
                        Button("Convert to \(format.title)") {
                            let dir = convertOutputDir()
                            runConvert("Converting to \(format.title)") {
                                try await FileQuickConvert.convertImage(at: item.url, to: format, in: dir)
                            }
                        }
                    }
                }
            }
            if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                Button("Convert Video → GIF") {
                    let dir = convertOutputDir()
                    runConvert("Creating GIF") {
                        try await FileQuickConvert.videoToGIF(at: item.url, in: dir)
                    }
                }
            }
            Button("Zip") {
                let dir = convertOutputDir()
                runConvert("Zipping") {
                    try await FileQuickConvert.zip(url: item.url, in: dir)
                }
            }
            if ext == "zip" {
                Button("Unzip") {
                    let dir = convertOutputDir()
                    runConvert("Unzipping") {
                        try await FileQuickConvert.unzip(url: item.url, in: dir)
                    }
                }
            }
            Divider()
            Button("Remove") { trayManager.remove(item) }
        }
    }

}
