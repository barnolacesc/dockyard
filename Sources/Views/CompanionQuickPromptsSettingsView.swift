// ABOUTME: Settings editor for Mobile Companion quick prompt presets.
// ABOUTME: Lets users add, edit, reorder, delete, or reset one-tap prompts synced live to connected phones.

import SwiftUI

struct CompanionQuickPromptsSettingsView: View {
    @State private var prompts: [CompanionQuickPrompt] = CompanionQuickPromptStore.load()
    @State private var editingPrompt: CompanionQuickPrompt?
    @State private var showingNewPromptSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Quick Prompts")
                Text("\(prompts.count)")
                    .font(.caption2.weight(.semibold))
                    .tabularNumbers()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())

                Spacer()

                Button("Reset Defaults") {
                    prompts = CompanionQuickPromptStore.resetToDefaults()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
                .disabled(prompts == CompanionQuickPromptStore.defaultPrompts)

                Button {
                    showingNewPromptSheet = true
                } label: {
                    Label("Add Prompt", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(prompts.count >= CompanionQuickPromptStore.maxPrompts)
            }

            Text("One-tap commands shown above the input bar in the Mobile Companion app. Changes sync immediately to connected phones.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if prompts.isEmpty {
                Text("No quick prompts configured. Add one or restore defaults.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(prompts.enumerated()), id: \.element.id) { index, item in
                        promptRow(item, index: index)
                        if index < prompts.count - 1 {
                            Divider().padding(.leading, 34)
                        }
                    }
                }
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .companionQuickPromptsChanged)) { _ in
            prompts = CompanionQuickPromptStore.load()
        }
        .sheet(isPresented: $showingNewPromptSheet) {
            CompanionQuickPromptEditorSheet(initialPrompt: nil) { created in
                prompts.append(created)
                prompts = CompanionQuickPromptStore.save(prompts)
            }
        }
        .sheet(item: $editingPrompt) { item in
            CompanionQuickPromptEditorSheet(initialPrompt: item) { updated in
                if let idx = prompts.firstIndex(where: { $0.id == updated.id }) {
                    prompts[idx] = updated
                    prompts = CompanionQuickPromptStore.save(prompts)
                }
            }
        }
    }

    private func promptRow(_ item: CompanionQuickPrompt, index: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.resolvedIcon.sfSymbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: DesignRadius.xs, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(item.prompt)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Button {
                    movePrompt(from: index, offset: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help(NSLocalizedString("Move up", comment: "Reorder quick prompt up"))
                .accessibilityLabel(Text("Move up"))

                Button {
                    movePrompt(from: index, offset: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(index == prompts.count - 1)
                .help(NSLocalizedString("Move down", comment: "Reorder quick prompt down"))
                .accessibilityLabel(Text("Move down"))

                Button {
                    editingPrompt = item
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .help(NSLocalizedString("Edit prompt", comment: "Edit quick prompt"))
                .accessibilityLabel(Text("Edit prompt"))

                Button {
                    prompts.removeAll { $0.id == item.id }
                    prompts = CompanionQuickPromptStore.save(prompts)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .help(NSLocalizedString("Delete prompt", comment: "Delete quick prompt"))
                .accessibilityLabel(Text("Delete prompt"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private func movePrompt(from index: Int, offset: Int) {
        let destination = index + offset
        guard prompts.indices.contains(index), prompts.indices.contains(destination) else { return }
        let item = prompts.remove(at: index)
        prompts.insert(item, at: destination)
        prompts = CompanionQuickPromptStore.save(prompts)
    }
}

private struct CompanionQuickPromptEditorSheet: View {
    let initialPrompt: CompanionQuickPrompt?
    let onSave: (CompanionQuickPrompt) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var promptText: String
    @State private var icon: CompanionQuickPromptIcon

    init(initialPrompt: CompanionQuickPrompt?, onSave: @escaping (CompanionQuickPrompt) -> Void) {
        self.initialPrompt = initialPrompt
        self.onSave = onSave
        _title = State(initialValue: initialPrompt?.title ?? "")
        _promptText = State(initialValue: initialPrompt?.prompt ?? "")
        _icon = State(initialValue: initialPrompt?.resolvedIcon ?? .zap)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(initialPrompt == nil ? "New Quick Prompt" : "Edit Quick Prompt")
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text("Button label")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("e.g. TL;DR, Recap, ELI5", text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Prompt text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $promptText)
                    .font(.body)
                    .frame(minHeight: 84, maxHeight: 140)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                    }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(CompanionQuickPromptIcon.allCases) { option in
                        Button {
                            icon = option
                        } label: {
                            Image(systemName: option.sfSymbolName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(icon == option ? Color.accentColor : .secondary)
                                .frame(width: 30, height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                                        .fill(icon == option ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                                        .strokeBorder(icon == option ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 0.75)
                                }
                        }
                        .buttonStyle(.plain)
                        .pressable()
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    let result = CompanionQuickPrompt(
                        id: initialPrompt?.id ?? UUID(),
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        prompt: promptText.trimmingCharacters(in: .whitespacesAndNewlines),
                        icon: icon.rawValue
                    )
                    onSave(result)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
