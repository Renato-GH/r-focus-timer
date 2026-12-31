//
//  PresetManagementView.swift
//  FocusTimer
//
//  管理预设：自定义预设可以添加、编辑、删除、拖动排序，内置预设只读
//

import SwiftUI
import SwiftData

struct PresetManagementView: View {
    @Query(sort: \TimerPreset.order) private var presets: [TimerPreset]
    @Environment(\.modelContext) private var modelContext
    @State private var editor: PresetEditor?
    @State private var deleting: TimerPreset?

    private var service: PresetService { PresetService(context: modelContext) }
    private var builtInPresets: [TimerPreset] { presets.filter(\.isBuiltIn) }
    private var customPresets: [TimerPreset] { presets.filter { !$0.isBuiltIn } }

    var body: some View {
        // 与设置页同样的分组表单样式
        Form {
            SettingsSection("Custom Presets") {
                ForEach(customPresets) { preset in
                    CustomPresetRow(preset: preset) {
                        editor = .edit(preset)
                    } onDelete: {
                        deleting = preset
                    }
                }
                #if os(iOS)
                .onMove { source, destination in
                    move(source.map { customPresets[$0].id },
                         before: destination < customPresets.count ? customPresets[destination].id : nil)
                }
                #else
                .reorderable()
                #endif

                Button {
                    editor = .add
                } label: {
                    Label("Add Preset…", systemImage: "plus.circle.fill")
                        .foregroundStyle(.tint)
                        .settingsRowTapArea()
                }
                .buttonStyle(.plain)
            }

            SettingsSection("Built-In Presets") {
                ForEach(builtInPresets) { preset in
                    LabeledContent(preset.displayName, value: preset.displayText)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(preset.displayName), \(preset.detailedDescription)")
                }
            }
        }
        // 两个平台的 Form 各只支持一种排序：iPhone 用系统的排序手柄，按住就能拖；Mac 上 onMove 不起作用
        #if os(iOS)
        .environment(\.editMode, .constant(.active))
        #else
        .reorderContainer(for: TimerPreset.self) { difference in
            let target: UUID? = if case .before(let id) = difference.destination.position { id } else { nil }
            move(difference.sources, before: target)
        }
        #endif
        .formStyle(.grouped)
        .font(AppFont.body)
        .navigationTitle("Manage Presets")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $editor) { editor in
            PresetEditorSheet(editor: editor, defaultName: service.unusedName())
        }
        .alert("Delete “\(deleting?.displayName ?? "")”?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { preset in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                withAnimation { service.delete(preset) }
            }
        } message: { _ in
            Text("This can’t be undone.")
        }
    }

    private func move(_ ids: [UUID], before target: UUID?) {
        withAnimation { service.moveCustom(ids, before: target) }
    }
}

// MARK: - 自定义预设的一行

private struct CustomPresetRow: View {
    let preset: TimerPreset
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // 字号很大时按钮换到文字下面
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: DesignTokens.Spacing.xs))
        layout {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text(preset.displayName)
                // 一行放不下时，专注和休息各占一行，不从词中间断开
                ViewThatFits(in: .horizontal) {
                    Text(preset.detailedDescription)
                        .lineLimit(1)
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                        Text(preset.focusDescription)
                        Text(preset.breakDescription)
                    }
                }
                .font(AppFont.detail)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                iconButton("Edit", systemImage: "pencil", action: onEdit)
                iconButton("Delete", systemImage: "trash", action: onDelete)
            }

            #if os(macOS)
            // 提示这一行可以拖动；iPhone 上是系统的排序手柄
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            #endif
        }
        .contentShape(Rectangle())
    }

    /// 图标小，可点的范围放大；borderless 让一行里的两个按钮各点各的
    private func iconButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(minWidth: DesignTokens.Preset.rowButtonSize, minHeight: DesignTokens.Preset.rowButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
    }
}

// MARK: - 添加 / 编辑弹窗

/// 弹窗在做什么
enum PresetEditor: Identifiable {
    case add
    case edit(TimerPreset)

    var id: UUID? {
        if case .edit(let preset) = self { preset.id } else { nil }
    }
}

/// 添加和编辑共用：名称、专注、休息
struct PresetEditorSheet: View {
    let editor: PresetEditor
    /// 不填名称时用的名称：添加时是没用过的「自定义 N」，编辑时是原来的名称
    private let fallbackName: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var focus: PhaseDuration
    @State private var rest: PhaseDuration
    @FocusState private var focusedField: DurationField?

    init(editor: PresetEditor, defaultName: String) {
        self.editor = editor
        let config: SessionConfig
        switch editor {
        case .add:
            config = .fallback
            fallbackName = defaultName
            _name = State(initialValue: "")
        case .edit(let preset):
            config = preset.sessionConfig
            fallbackName = preset.name
            _name = State(initialValue: preset.name)
        }
        _focus = State(initialValue: PhaseDuration(.work, seconds: config.workSeconds))
        _rest = State(initialValue: PhaseDuration(.rest, seconds: config.restSeconds))
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Name") {
                    TextField("Name", text: $name, prompt: Text("\(fallbackName) (optional)"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                }
                DurationRow(phase: .work, duration: $focus, focusedField: $focusedField)
                if focus.total < SessionConfig.shortPhaseLimit {
                    Text("Focus sessions shorter than 1 minute don’t count toward your statistics.")
                        .font(AppFont.detail)
                        .foregroundStyle(.secondary)
                }
                DurationRow(phase: .rest, duration: $rest, focusedField: $focusedField)
            }
            .formStyle(.grouped)
            .font(AppFont.body)
            // 离开输入框就采用输入的值
            .onChange(of: focusedField) { old, _ in
                switch old {
                case .work: focus.commit()
                case .rest: rest.commit()
                case nil: break
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { Text(confirmTitle) }
                }
                #if os(iOS)
                // 数字键盘上没有回车
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
                #endif
            }
        }
        #if os(macOS)
        .frame(width: DesignTokens.Window.presetEditorWidth)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }

    private var title: LocalizedStringKey {
        if case .add = editor { "Add Preset" } else { "Edit Preset" }
    }

    private var confirmTitle: LocalizedStringKey {
        if case .add = editor { "Add" } else { "Save" }
    }

    /// Mac 上点按钮不会让输入框失去焦点，所以先采用输入的值
    private func save() {
        focus.commit()
        rest.commit()
        let service = PresetService(context: modelContext)
        let name = PresetService.normalizedName(name) ?? fallbackName
        switch editor {
        case .add: service.add(name: name, workSeconds: focus.total, restSeconds: rest.total)
        case .edit(let preset): service.update(preset, name: name, workSeconds: focus.total, restSeconds: rest.total)
        }
        dismiss()
    }
}

// MARK: - 时长输入

/// 正在输入哪个数字框
enum DurationField: Hashable {
    case work(DurationUnit)
    case rest(DurationUnit)

    init(_ phase: Phase, _ unit: DurationUnit) {
        self = phase == .work ? .work(unit) : .rest(unit)
    }
}

enum DurationUnit: Hashable {
    case minutes
    case seconds
}

/// 一个阶段一行：分、秒两个数字框
private struct DurationRow: View {
    let phase: Phase
    @Binding var duration: PhaseDuration
    let focusedField: FocusState<DurationField?>.Binding

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // 字号很大时分、秒各占一行
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: DesignTokens.Spacing.xs))
        LabeledContent {
            layout {
                HStack(spacing: DesignTokens.Spacing.xs) {
                    DurationInput("\(phase.shortName) minutes", entry: $duration.minutes, field: DurationField(phase, .minutes), focusedField: focusedField)
                    Text("min")
                }
                HStack(spacing: DesignTokens.Spacing.xs) {
                    DurationInput("\(phase.shortName) seconds", entry: $duration.seconds, field: DurationField(phase, .seconds), focusedField: focusedField)
                    Text("sec")
                }
            }
            .foregroundStyle(.primary)
        } label: {
            // 数字框的旁白名称里已经有阶段名
            Text(phase.shortName)
                .accessibilityHidden(true)
        }
    }
}

/// 数字框：点进去就全选；Mac 上旁边有箭头，框里按 ↑↓ 也一样
private struct DurationInput: View {
    /// 界面上不显示，给旁白用
    private let title: LocalizedStringKey
    @Binding private var entry: DurationEntry
    private let field: DurationField
    private let focusedField: FocusState<DurationField?>.Binding

    @State private var selection: TextSelection?
    @ScaledMetric(relativeTo: .body) private var width = DesignTokens.Preset.durationFieldWidth

    init(_ title: LocalizedStringKey, entry: Binding<DurationEntry>, field: DurationField, focusedField: FocusState<DurationField?>.Binding) {
        self.title = title
        _entry = entry
        self.field = field
        self.focusedField = focusedField
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.xxs) {
            // 清空时淡淡地显示原来的值，留空就用它
            TextField(title, text: $entry.text, selection: $selection, prompt: Text(verbatim: entry.committedText))
                .labelsHidden()
                // iPhone 的旁白不念输入框标题，这里单独写明
                .accessibilityLabel(title)
                .multilineTextAlignment(.center)
                .monospacedDigit()
                .frame(width: width)
                .focused(focusedField, equals: field)
                #if os(iOS)
                .keyboardType(.numberPad)
                .padding(.vertical, DesignTokens.Spacing.xxs)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.small))
                #else
                .textFieldStyle(.roundedBorder)
                // 点进来时先由这一层接住，再把焦点给输入框，和按 Tab 进来一样会全选；
                // 直接点到输入框的话，松开鼠标时系统会把光标放到点击处，冲掉全选
                .overlay {
                    if focusedField.wrappedValue != field {
                        Color.clear
                            .contentShape(Rectangle())
                            .pointerStyle(.horizontalText)
                            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in focusedField.wrappedValue = field })
                            .accessibilityHidden(true)
                    }
                }
                #endif
                .onChange(of: entry.text) { entry.keepDigits() }
                .onChange(of: focusedField.wrappedValue) { _, new in
                    if new == field { selectAll() }
                }
                .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                    entry.step(press.key == .upArrow ? 1 : -1)
                    selectAll()
                    return .handled
                }
                // 只采用输入的值，不关掉弹窗
                .onKeyPress(.return) {
                    entry.commit()
                    selectAll()
                    return .handled
                }
            #if os(macOS)
            Stepper(title) { entry.step(1) } onDecrement: { entry.step(-1) }
                .labelsHidden()
            #endif
        }
    }

    /// 等输入框换上新文字再选，否则选中的范围会丢
    private func selectAll() {
        Task {
            selection = TextSelection(range: entry.text.startIndex..<entry.text.endIndex)
        }
    }
}

// MARK: - 预览

#Preview {
    NavigationStack {
        PresetManagementView()
    }
    .modelContainer(Persistence.shared.container)
}
