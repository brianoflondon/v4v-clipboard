import AppKit
import ClipboardCore
import SwiftUI

struct ClipboardWindowView: View {
    @ObservedObject private var model = AppModel.shared
    @State private var searchText = ""

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !model.hotkeysReady {
                accessBanner
                Divider()
            }
            if let status = model.status, !status.isEmpty {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                Divider()
            }
            stackList
            Divider()
            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $model.editor) { request in
            PasswordEditor(request: request)
        }
        .sheet(isPresented: $model.showingSettings) {
            SettingsView()
        }
        .sheet(item: $model.textEditor) { request in
            TextEditSheet(request: request)
        }
        .confirmationDialog(
            "Delete this password?",
            isPresented: deletePresented,
            titleVisibility: .visible
        ) {
            Button("Delete Password", role: .destructive) {
                if let id = model.pendingDeleteID {
                    model.delete(id: id)
                }
            }
            Button("Cancel", role: .cancel) {
                model.pendingDeleteID = nil
            }
        } message: {
            Text("The secret is removed from the Keychain.")
        }
        .confirmationDialog(
            "Clear unlocked copies?",
            isPresented: $model.confirmClearUnlocked,
            titleVisibility: .visible
        ) {
            Button("Clear Unlocked", role: .destructive) {
                model.clearUnlocked()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Locked rows and passwords stay.")
        }
        .onAppear {
            model.start()
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { model.pendingDeleteID != nil },
            set: { if !$0 { model.pendingDeleteID = nil } }
        )
    }

    private var accessBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.hotkeyProblem ?? "Control-0 through Control-9 are not active yet.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("Turn on V4V Clipboard in Input Monitoring. If it is already on, turn it off and on again, then click the button below.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Allow Keyboard Shortcuts") {
                model.requestAccessibility()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
    }

    private var stackList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if searchQuery.isEmpty {
                    fullList
                } else {
                    searchResults
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var fullList: some View {
        if model.stack.items.isEmpty {
            emptyState
        }
        ForEach(1...9, id: \.self) { number in
            slotRow(number)
            if number < 9 || !model.stack.olderItems.isEmpty {
                Divider().padding(.leading, 32)
            }
        }
        if !model.stack.olderItems.isEmpty {
            Text("Older")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)
            ForEach(Array(model.stack.olderItems.enumerated()), id: \.element.id) { index, clip in
                ClipRow(clip: clip)
                if index < model.stack.olderItems.count - 1 {
                    Divider().padding(.leading, 32)
                }
            }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let matches = matchingClips
        if matches.isEmpty {
            Text("No matches.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        } else {
            ForEach(Array(matches.enumerated()), id: \.element.id) { index, clip in
                ClipRow(clip: clip)
                if index < matches.count - 1 {
                    Divider().padding(.leading, 32)
                }
            }
        }
    }

    private var matchingClips: [Clip] {
        let query = searchQuery
        let slotted = (1...9).compactMap { model.stack.item(inSlot: $0) }
        return (slotted + model.stack.olderItems).filter { $0.matchesSearch(query) }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Copies land in the first open slot.")
            Text("Control-0 shows and hides this window. Control-1 through Control-9 copy those slots.")
            Text("Click a number to move that row onto a slot. It stays locked there. Add Password stores a secret in the Keychain.")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(16)
    }

    @ViewBuilder
    private func slotRow(_ number: Int) -> some View {
        if let clip = model.stack.item(inSlot: number) {
            ClipRow(clip: clip)
        } else {
            emptySlot(number)
        }
    }

    private func emptySlot(_ number: Int) -> some View {
        HStack(spacing: 6) {
            SlotBadge(number: number)
            Text("Empty")
                .font(.callout)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .help("Control-\(number) is empty")
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button("Add Password") {
                    model.beginCreatePassword()
                }
                Spacer(minLength: 4)
                Button("Clear Unlocked") {
                    model.confirmClearUnlocked = true
                }
                .disabled(!model.stack.items.contains { !$0.sticksInHistory })
                Button {
                    model.showSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Settings")
                Menu {
                    Toggle("Open at Login", isOn: Binding(
                        get: { model.openAtLogin },
                        set: { model.setOpenAtLogin($0) }
                    ))
                    Button("Quit V4V Clipboard") {
                        NSApp.terminate(nil)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Open at Login and Quit")
            }
            searchField
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search", text: $searchText)
                .textFieldStyle(.plain)
                .font(.callout)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        .help("Search every copy, including older history")
    }
}

private struct SlotBadge: View {
    let number: Int?

    var body: some View {
        Text(number.map(String.init) ?? "·")
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(number == nil ? Color.secondary : Color.primary)
            .frame(width: 18, height: 18)
            .background(number == nil ? Color.clear : Color.primary.opacity(0.06), in: Circle())
    }
}

private struct ClipRow: View {
    @ObservedObject private var model = AppModel.shared
    let clip: Clip
    @State private var revealedSecret: String?
    @State private var hovering = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Menu {
                moveMenuItems
            } label: {
                SlotBadge(number: clip.slot)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Move to a slot")

            Button {
                model.copy(id: clip.id)
            } label: {
                preview
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy")

            if clip.kind == .password {
                revealButton
            }
            Button {
                model.toggleLock(id: clip.id)
            } label: {
                Image(systemName: clip.locked ? "lock.fill" : "lock")
                    .frame(width: 22, height: 18)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(clip.locked ? Color.accentColor : Color.secondary)
            .help(clip.locked ? "Unlock" : "Lock on this number")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(rowFill)
                .animation(.easeInOut(duration: 0.2), value: model.copiedID == clip.id)
        )
        .onHover { inside in
            hovering = inside
            hoverTask?.cancel()
            guard inside, model.copyOnHover else { return }
            let id = clip.id
            hoverTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                model.copy(id: id)
            }
        }
        .contextMenu {
            Button("Copy") { model.copy(id: clip.id) }
            if clip.kind == .text {
                Button("Copy as Plain Text") { model.copy(id: clip.id, plain: true) }
                Button("Copy with Formatting") { model.copy(id: clip.id, plain: false) }
                    .disabled(!model.hasRichText(id: clip.id))
                Button("Edit Text") { model.beginEditText(id: clip.id) }
            }
            Button(clip.locked ? "Unlock" : "Lock") { model.toggleLock(id: clip.id) }
            Menu("Move to Slot") {
                moveMenuItems
            }
            if clip.kind == .text {
                Button("Save as Password") { model.beginConvert(id: clip.id) }
            }
            if clip.kind == .password {
                Button("Edit Password") { model.beginEditPassword(id: clip.id) }
            }
            Divider()
            Button("Delete", role: .destructive) {
                if clip.kind == .password {
                    model.pendingDeleteID = clip.id
                } else {
                    model.delete(id: clip.id)
                }
            }
        }
    }

    private var rowFill: Color {
        if model.copiedID == clip.id {
            return Color.green.opacity(0.22)
        }
        if hovering {
            return Color.primary.opacity(0.05)
        }
        return Color.clear
    }

    @ViewBuilder
    private var moveMenuItems: some View {
        ForEach(1...9, id: \.self) { number in
            Button {
                model.move(id: clip.id, toSlot: number)
            } label: {
                if clip.slot == number {
                    Label("Slot \(number)", systemImage: "checkmark")
                } else {
                    Text("Slot \(number)")
                }
            }
            .disabled(clip.slot == number)
        }
    }

    private var preview: some View {
        HStack(alignment: .center, spacing: 6) {
            if let image = model.thumbnail(for: clip) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 36, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: iconName)
                    .frame(width: 14, height: 16)
                    .foregroundStyle(.secondary)
                    .help(model.hasRichText(id: clip.id) ? "Formatted text" : "Plain text")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(clip.listPreview)
                    .font(.callout)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
                if clip.kind == .password {
                    Text(revealedSecret ?? "••••••••")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive()
                } else {
                    HStack(spacing: 4) {
                        if model.hasRichText(id: clip.id) {
                            Text("Formatted")
                        }
                        Text(clip.createdAt, format: .relative(presentation: .named))
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                }
            }
        }
    }

    private var revealButton: some View {
        Image(systemName: revealedSecret == nil ? "eye" : "eye.slash")
            .frame(width: 22, height: 18)
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if revealedSecret == nil {
                            revealedSecret = model.passwordSecret(id: clip.id) ?? "Unavailable"
                        }
                    }
                    .onEnded { _ in
                        revealedSecret = nil
                    }
            )
            .help("Hold to reveal")
    }

    private var iconName: String {
        switch clip.kind {
        case .text: return model.hasRichText(id: clip.id) ? "doc.richtext" : "doc.text"
        case .image: return "photo"
        case .files: return "doc"
        case .password: return "key"
        }
    }
}

private struct SettingsView: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Window opacity")
                    Spacer()
                    Text("\(Int((model.windowOpacity * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { model.windowOpacity },
                        set: { model.setWindowOpacity($0) }
                    ),
                    in: 0.4...1
                )
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Keep the window on top")
                Picker("Keep the window on top", selection: Binding(
                    get: { model.keepOnTop },
                    set: { model.setKeepOnTop($0) }
                )) {
                    Text("No").tag(false)
                    Text("Yes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Yes keeps this window above other apps' windows.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Copy when you hover over a row")
                Picker("Copy when you hover over a row", selection: Binding(
                    get: { model.copyOnHover },
                    set: { model.setCopyOnHover($0) }
                )) {
                    Text("No").tag(false)
                    Text("Yes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Yes copies a row after the pointer rests on it. No keeps click to copy.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Paste text")
                Picker("Paste text", selection: Binding(
                    get: { model.pasteAsPlainText },
                    set: { model.setPasteAsPlainText($0) }
                )) {
                    Text("As copied").tag(false)
                    Text("Plain text").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("As copied keeps bold, links, and other formatting. Plain text sends only the words. A row's menu can choose either.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Drag any edge or corner to resize the window. The size is remembered.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { model.showingSettings = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 300)
    }
}

private struct TextEditSheet: View {
    @ObservedObject private var model = AppModel.shared
    let request: TextEditRequest
    @State private var attributed: NSAttributedString

    init(request: TextEditRequest) {
        self.request = request
        _attributed = State(initialValue: request.initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Text")
                .font(.headline)
            ClipTextEditor(attributed: $attributed)
                .frame(height: 200)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.15))
                )
            Text(request.rich
                 ? "This copy includes formatting. Edit it here, then paste as copied or as plain text."
                 : "This copy is plain text. Bold and other formatting you add here is kept.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { model.cancelTextEdit() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.saveTextEdit(id: request.id, attributed: attributed) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

private struct ClipTextEditor: NSViewRepresentable {
    @Binding var attributed: NSAttributedString

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.usesFontPanel = true
        textView.drawsBackground = true
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.textStorage?.setAttributedString(attributed)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ClipTextEditor

        init(_ parent: ClipTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.attributed = NSAttributedString(attributedString: textView.attributedString())
        }
    }
}

private struct PasswordEditor: View {
    @ObservedObject private var model = AppModel.shared
    let request: EditorRequest
    @State private var label: String
    @State private var secret: String

    init(request: EditorRequest) {
        self.request = request
        _label = State(initialValue: request.label)
        _secret = State(initialValue: request.secret)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Label", text: $label, prompt: Text("Work email"))
            SecureField(secretPrompt, text: $secret)
                .onSubmit(save)
            if let passwordError = model.passwordError {
                Text(passwordError)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.cancelEditor() }
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private var title: String {
        switch request.mode {
        case .create: return "Add Password"
        case .edit: return "Edit Password"
        case .convert: return "Save as Password"
        }
    }

    private var detail: String {
        switch request.mode {
        case .create:
            return "The secret is stored in the Keychain. The list shows the label and bullets, and the row starts locked."
        case .edit:
            return "Leave the password blank to keep the one already in the Keychain."
        case .convert:
            return "This removes the text from the clipboard list and stores it as a locked password."
        }
    }

    private var secretPrompt: String {
        switch request.mode {
        case .edit: return "New password"
        case .create, .convert: return "Password"
        }
    }

    private var canSave: Bool {
        switch request.mode {
        case .edit: return true
        case .create, .convert: return !secret.isEmpty
        }
    }

    private func save() {
        guard canSave else { return }
        _ = model.saveEditor(label: label, secret: secret)
    }
}
