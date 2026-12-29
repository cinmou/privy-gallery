import SwiftUI
import LocalAuthentication

struct PrivacySecuritySettingsView: View {
    @ObservedObject var session: AppSessionViewModel
    let controls: SettingsPrivacySectionView
    @AppStorage(AppSettingsKey.privacySettingsGuideShown)
    private var privacySettingsGuideShown = false
    @State private var showingGuideAlert = false

    var body: some View {
        Group {
        #if targetEnvironment(macCatalyst)
        MacSettingsPageContainer {
            controls

            MacSettingsSection {
                NavigationLink {
                    PasswordSettingsView(session: session)
                } label: {
                    HStack {
                        Text(String(localized: "密码管理"))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()

                NavigationLink {
                    SpaceSettingsView(session: session)
                } label: {
                    HStack {
                        Text(String(localized: "空间管理"))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        #else
        List {
            controls

            Section {
                NavigationLink(String(localized: "密码管理")) {
                    PasswordSettingsView(session: session)
                }
                NavigationLink(String(localized: "空间管理")) {
                    SpaceSettingsView(session: session)
                }
            }
        }
        .listStyle(.insetGrouped)
        #endif
        }
        .navigationTitle(String(localized: "隐私与安全"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !privacySettingsGuideShown else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, !privacySettingsGuideShown else { return }
            showingGuideAlert = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            showingGuideAlert = false
        }
        .alert(String(localized: "隐私与安全说明"), isPresented: $showingGuideAlert) {
            Button(String(localized: "知道了"), role: .cancel) {
                privacySettingsGuideShown = true
            }
        } message: {
            #if targetEnvironment(macCatalyst)
            Text(String(localized: "• 防窥与导入清理：截屏后自动锁定、录屏或投屏时隐藏内容，导入后可删除系统相册原图。\n• 安全预览模式：开启强加密媒体库，隐藏缩略图并仅在内存中解密预览。\n• 密码管理：修改空间密码、开启生物识别，或设置输入即清空全部数据的胁迫密码。\n• 空间管理：创建独立第二空间、设置生物识别平时与分时段进入的空间，或验证密码后删除当前空间。"))
            #else
            Text(String(localized: "• 防窥与导入清理：截屏、翻转朝下或合上屏幕后自动锁定，录屏或投屏时隐藏内容，导入后可删除系统相册原图。\n• 伪装 App 为相机：图标固定为相机，打开即真相机，连点顶部“照片 / 视频” 3 次进入解锁页。\n• 安全预览模式：开启强加密媒体库，隐藏缩略图并仅在内存中解密预览。\n• 密码管理：修改空间密码、开启生物识别，或设置输入即清空全部数据的胁迫密码。\n• 空间管理：创建独立第二空间、设置生物识别（支持分时段与内外屏）与控制中心进入空间，或验证密码后删除当前空间。"))
            #endif
        }
    }
}

private struct SpaceNameEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var primarySpaceName: String
    @Binding var secondarySpaceName: String

    let onSave: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 12) {
                    TextField(String(localized: "主要空间名称"), text: $primarySpaceName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.next)

                    TextField(String(localized: "第二空间名称"), text: $secondarySpaceName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)
                }
                .padding(20)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
                .padding(.top, 24)
            }
        }
        .background(SettingsAppearance.pageBackground.ignoresSafeArea())
        .navigationTitle(String(localized: "编辑空间名称"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .fontWeight(.medium)
                }
                    .accessibilityLabel(String(localized: "取消"))
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onSave()
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                }
                .tint(.blue)
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel(String(localized: "保存空间名称"))
            }
        }
    }
}

private struct PasswordSettingsView: View {
    @ObservedObject var session: AppSessionViewModel
    @AppStorage(AppSettingsKey.autoSubmitNumericPasscode)
    private var autoSubmitNumericPasscode = AppSettingsKey.defaultAutoSubmitNumericPasscode
    @State private var savingSensitiveSettings = false
    @State private var completionAlert: SettingsCompletionAlert?
    @State private var showingChangePassword = false
    @State private var showingCoercionSetup = false
    @State private var showingRemoveCoercionAlert = false

    var body: some View {
        Group {
        #if targetEnvironment(macCatalyst)
        MacSettingsPageContainer {
            MacSettingsSection(String(localized: "密码管理")) {
                MacSettingsActionRow(
                    String(localized: "修改密码"),
                    buttonTitle: String(localized: "编辑")
                ) {
                    showingChangePassword = true
                }

                Divider()

                MacSettingsToggleRow(String(localized: "数字密码输入完成后自动解锁"), isOn: $autoSubmitNumericPasscode)
            }

            MacSettingsSection(
                session.biometricDisplayName,
                footer: String.localizedStringWithFormat(String(localized: "使用 %@ 解锁你的私密空间。%@ 仅用于本机身份验证，我们不会访问或保存你的生物识别数据。"), session.biometricDisplayName, session.biometricDisplayName)
            ) {
                MacSettingsToggleRow(
                    String.localizedStringWithFormat(String(localized: "允许 %@ 解锁"), session.biometricDisplayName),
                    isOn: biometricEnabledBinding,
                    isDisabled: savingSensitiveSettings || !session.canUseBiometrics
                )
            }

            MacSettingsSection(
                String(localized: "胁迫密码"),
                footer: String(localized: "胁迫密码是全局唯一的。当你被迫解锁应用时，输入这个预设密码，系统会立即触发并抹除所有数据，请谨慎使用。")
            ) {
                MacSettingsActionRow(
                    String(localized: "胁迫密码"),
                    buttonTitle: session.hasCoercionPasscode(for: .spaceA) ? String(localized: "修改胁迫密码") : String(localized: "设置胁迫密码")
                ) {
                    showingCoercionSetup = true
                }

                if session.hasCoercionPasscode(for: .spaceA) {
                    Divider()

                    MacSettingsActionRow(
                        String(localized: "关闭胁迫密码"),
                        buttonTitle: String(localized: "关闭"),
                        role: .destructive
                    ) {
                        showingRemoveCoercionAlert = true
                    }
                }
            }
        }
        #else
        List {
            Section {
                Button(String(localized: "修改密码")) {
                    showingChangePassword = true
                }

                Toggle(String(localized: "数字密码输入完成后自动解锁"), isOn: $autoSubmitNumericPasscode)
            } header: {
                Text(String(localized: "密码管理"))
            }

            Section {
                Toggle(String.localizedStringWithFormat(String(localized: "允许 %@ 解锁"), session.biometricDisplayName), isOn: biometricEnabledBinding)
                    .disabled(savingSensitiveSettings || !session.canUseBiometrics)
            } header: {
                Text(session.biometricDisplayName)
            } footer: {
                Text(String.localizedStringWithFormat(String(localized: "使用 %@ 解锁你的私密空间。%@ 仅用于本机身份验证，我们不会访问或保存你的生物识别数据。"), session.biometricDisplayName, session.biometricDisplayName))
            }

            Section {
                Button(session.hasCoercionPasscode(for: .spaceA) ? String(localized: "修改胁迫密码") : String(localized: "设置胁迫密码")) {
                    showingCoercionSetup = true
                }

                if session.hasCoercionPasscode(for: .spaceA) {
                    Button(String(localized: "关闭胁迫密码"), role: .destructive) {
                        showingRemoveCoercionAlert = true
                    }
                }
            } header: {
                Text(String(localized: "胁迫密码"))
            } footer: {
                Text(String(localized: "胁迫密码是全局唯一的。当你被迫解锁应用时，输入这个预设密码，系统会立即触发并抹除所有数据，请谨慎使用。"))
            }
        }
        .listStyle(.insetGrouped)
        #endif
        }
        .toggleStyle(.switch)
        .navigationTitle(String(localized: "密码管理"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingChangePassword) {
            ChangePasswordView(session: session)
        }
        .sheet(isPresented: $showingCoercionSetup) {
            CoercionPasscodeSetupView(session: session) {
                showingCoercionSetup = false
                completionAlert = SettingsCompletionAlert(message: String(localized: "胁迫密码创建完成"))
            }
        }
        .alert(String(localized: "关闭胁迫密码？"), isPresented: $showingRemoveCoercionAlert) {
            Button(String(localized: "取消"), role: .cancel) {}
            Button(String(localized: "关闭"), role: .destructive) {
                session.removeCoercionPasscode(for: .spaceA)
                completionAlert = SettingsCompletionAlert(message: String(localized: "胁迫密码已关闭"))
            }
        } message: {
            Text(String(localized: "关闭后，输入胁迫密码将不再触发自动清空。"))
        }
        .alert(item: $completionAlert) { alert in
            Alert(title: Text(alert.message), dismissButton: .default(Text(String(localized: "知道了"))))
        }
    }

    private var biometricEnabledBinding: Binding<Bool> {
        Binding(
            get: { session.isBiometricUnlockEnabled },
            set: { newValue in
                if newValue {
                    requestEnableBiometricUnlock()
                } else {
                    session.setBiometricUnlockEnabled(false)
                    completionAlert = SettingsCompletionAlert(message: String.localizedStringWithFormat(String(localized: "%@ 解锁未开启"), session.biometricDisplayName))
                }
            }
        )
    }

    private func requestEnableBiometricUnlock() {
        savingSensitiveSettings = true
        session.authenticateOwner(policy: .deviceOwnerAuthenticationWithBiometrics, reason: String.localizedStringWithFormat(String(localized: "使用 %@ 解锁你的私密空间"), session.biometricDisplayName)) { success in
            savingSensitiveSettings = false
            session.setBiometricUnlockEnabled(success)
            if success {
                completionAlert = SettingsCompletionAlert(message: String.localizedStringWithFormat(String(localized: "%@ 解锁已开启"), session.biometricDisplayName))
            } else {
                completionAlert = SettingsCompletionAlert(message: String.localizedStringWithFormat(String(localized: "%@ 验证失败，请继续使用密码解锁"), session.biometricDisplayName))
            }
        }
    }

}

private struct SpaceSettingsView: View {
    @ObservedObject var session: AppSessionViewModel
    #if !targetEnvironment(macCatalyst)
    @State private var controlCenterTargetSpace: QuickEntryTargetSpace = QuickEntrySettingsStore.controlCenterTargetSpace()
    #endif
    @State private var biometricSettings = BiometricUnlockSettings.load()
    @State private var primarySpaceName = ""
    @State private var secondarySpaceName = ""
    @State private var completionAlert: SettingsCompletionAlert?
    @State private var showingDirectSecondSpaceSetup = false
    @State private var showingSpaceNameEditor = false
    @State private var showingDeleteSpacePasscodePrompt = false
    @State private var deleteSpacePasscode = ""
    @State private var verifiedDeletePasscode: String?
    @State private var pendingDeletePasscodeError: String?
    @State private var showingDeleteSpaceConfirmationAlert = false
    @State private var isDeletingSpace = false

    var body: some View {
        Group {
        #if targetEnvironment(macCatalyst)
        MacSettingsPageContainer {
            if session.isPasscodeConfigured(for: .spaceB) {
                MacSettingsSection(
                    String(localized: "空间管理"),
                    footer: String.localizedStringWithFormat(String(localized: "当前空间：%@"), session.displayName(for: currentSpace))
                ) {
                    HStack {
                        Text(String(localized: "主要空间"))
                        Spacer()
                        Text(session.displayName(for: .spaceA))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    HStack {
                        Text(String(localized: "第二空间"))
                        Spacer()
                        Text(session.displayName(for: .spaceB))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    MacSettingsActionRow(
                        String(localized: "编辑空间名称"),
                        buttonTitle: String(localized: "编辑")
                    ) {
                        reloadSpaceSettingsState()
                        showingSpaceNameEditor = true
                    }
                }
            } else {
                MacSettingsSection(
                    String(localized: "第二空间"),
                    footer: String(localized: "第二空间会拥有独立密码、独立密钥和独立媒体数据。")
                ) {
                    MacSettingsActionRow(
                        String(localized: "设置第二空间"),
                        buttonTitle: String(localized: "设置")
                    ) {
                        showingDirectSecondSpaceSetup = true
                    }
                }
            }

            if session.isBiometricUnlockEnabled && hasSecondSpace {
                MacSettingsSection(session.biometricDisplayName) {
                    HStack {
                        Text(biometricSettings.mode == .scheduled ? String(localized: "平时解锁空间") : String(localized: "默认解锁空间"))
                        Spacer()
                        Picker(biometricSettings.mode == .scheduled ? String(localized: "平时解锁空间") : String(localized: "默认解锁空间"), selection: manualSpaceBinding) {
                            ForEach(availableSpaces) { space in
                                Text(session.displayName(for: space)).tag(space)
                            }
                        }
                        .labelsHidden()
                    }

                    Divider()

                    MacSettingsToggleRow(String(localized: "分时段解锁"), isOn: scheduledModeBinding)
                }
                .controlSize(.small)
                .pickerStyle(.menu)

                if biometricSettings.mode == .scheduled {
                    ForEach(Array(biometricSettings.scheduleRules.enumerated()), id: \.element.id) { index, rule in
                        let isLastRule = index == biometricSettings.scheduleRules.count - 1
                        let showFooterHere = isLastRule && biometricSettings.scheduleRules.count >= BiometricUnlockSettings.maxScheduleRulesCount
                        MacSettingsSection(
                            biometricSettings.scheduleRules.count > 1
                                ? String.localizedStringWithFormat(String(localized: "时间段 %lld"), Int64(index + 1))
                                : String(localized: "指定时间段"),
                            footer: showFooterHere ? scheduleFooterSummary : nil
                        ) {
                            NavigationLink {
                                BiometricScheduleWeekdaysView(weekdays: weekdaysBinding(for: rule.id))
                            } label: {
                                HStack {
                                    Text(String(localized: "重复"))
                                    Spacer()
                                    Text(BiometricWeekday.summary(for: rule.weekdays))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider()

                            HStack {
                                Text(String(localized: "开始时间"))
                                Spacer()
                                DatePicker(String(localized: "开始时间"), selection: startDateBinding(for: rule.id), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }

                            Divider()

                            HStack {
                                Text(String(localized: "结束时间"))
                                Spacer()
                                DatePicker(String(localized: "结束时间"), selection: endDateBinding(for: rule.id), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }

                            Divider()

                            HStack {
                                Text(String(localized: "解锁进入"))
                                Spacer()
                                Picker(String(localized: "解锁进入"), selection: ruleOuterSpaceBinding(for: rule.id)) {
                                    ForEach(availableSpaces) { space in
                                        Text(session.displayName(for: space)).tag(space)
                                    }
                                }
                                .labelsHidden()
                            }

                            if biometricSettings.scheduleRules.count > 1 {
                                Divider()

                                MacSettingsActionRow(
                                    String(localized: "删除时间段"),
                                    buttonTitle: String(localized: "删除"),
                                    role: .destructive
                                ) {
                                    deleteScheduleRule(id: rule.id)
                                }
                            }
                        }
                        .controlSize(.small)
                        .pickerStyle(.menu)
                    }

                    if biometricSettings.scheduleRules.count < BiometricUnlockSettings.maxScheduleRulesCount {
                        MacSettingsSection(footer: scheduleFooterSummary) {
                            MacSettingsActionRow(
                                String(localized: "添加时间段"),
                                buttonTitle: String(localized: "添加")
                            ) {
                                addScheduleRule()
                            }
                        }
                    }
                }
            }

            MacSettingsSection(footer: deleteCurrentSpaceFooter) {
                MacSettingsActionRow(
                    String(localized: "删除当前空间"),
                    buttonTitle: String(localized: "删除"),
                    role: .destructive,
                    isDisabled: isDeletingSpace
                ) {
                    beginDeleteCurrentSpace()
                }
            }
        }
        #else
        List {
            if session.isPasscodeConfigured(for: .spaceB) {
                Section {
                    LabeledContent(String(localized: "主要空间")) {
                        Text(session.displayName(for: .spaceA))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent(String(localized: "第二空间")) {
                        Text(session.displayName(for: .spaceB))
                            .foregroundStyle(.secondary)
                    }

                    Button(String(localized: "编辑空间名称")) {
                        reloadSpaceSettingsState()
                        showingSpaceNameEditor = true
                    }
                } header: {
                    Text(String(localized: "空间管理"))
                } footer: {
                    Text(String.localizedStringWithFormat(String(localized: "当前空间：%@"), session.displayName(for: currentSpace)))
                }
            } else {
                Section {
                    Button(String(localized: "设置第二空间")) {
                        showingDirectSecondSpaceSetup = true
                    }
                } header: {
                    Text(String(localized: "第二空间"))
                } footer: {
                    Text(String(localized: "第二空间会拥有独立密码、独立密钥和独立媒体数据。"))
                }
            }

            if session.isBiometricUnlockEnabled && hasSecondSpace {
                Section {
                    if showsDisplaySplit {
                        Toggle(String(localized: "区分内外屏"), isOn: splitByDisplayBinding)
                    }

                    if showsDisplaySplit && biometricSettings.splitByDisplay {
                        Picker(biometricSettings.mode == .scheduled ? String(localized: "平时外屏") : String(localized: "外屏"), selection: manualSpaceBinding) {
                            ForEach(availableSpaces) { space in
                                Text(session.displayName(for: space)).tag(space)
                            }
                        }

                        Picker(biometricSettings.mode == .scheduled ? String(localized: "平时内屏") : String(localized: "内屏"), selection: manualInnerSpaceBinding) {
                            ForEach(availableSpaces) { space in
                                Text(session.displayName(for: space)).tag(space)
                            }
                        }
                    } else {
                        Picker(biometricSettings.mode == .scheduled ? String(localized: "平时解锁空间") : String(localized: "默认解锁空间"), selection: manualSpaceBinding) {
                            ForEach(availableSpaces) { space in
                                Text(session.displayName(for: space)).tag(space)
                            }
                        }
                    }

                    Toggle(String(localized: "分时段解锁"), isOn: scheduledModeBinding)
                } header: {
                    Text(session.biometricDisplayName)
                } footer: {
                    if let summary = nonScheduledDisplaySplitFooterSummary {
                        Text(summary)
                    }
                }

                if biometricSettings.mode == .scheduled {
                    ForEach(Array(biometricSettings.scheduleRules.enumerated()), id: \.element.id) { index, rule in
                        let isLastRule = index == biometricSettings.scheduleRules.count - 1
                        let showFooterHere = isLastRule && biometricSettings.scheduleRules.count >= BiometricUnlockSettings.maxScheduleRulesCount
                        Section {
                            NavigationLink {
                                BiometricScheduleWeekdaysView(weekdays: weekdaysBinding(for: rule.id))
                            } label: {
                                LabeledContent(String(localized: "重复"), value: BiometricWeekday.summary(for: rule.weekdays))
                            }

                            DatePicker(String(localized: "开始时间"), selection: startDateBinding(for: rule.id), displayedComponents: .hourAndMinute)
                            DatePicker(String(localized: "结束时间"), selection: endDateBinding(for: rule.id), displayedComponents: .hourAndMinute)

                            if showsDisplaySplit && biometricSettings.splitByDisplay {
                                Picker(String(localized: "外屏"), selection: ruleOuterSpaceBinding(for: rule.id)) {
                                    ForEach(availableSpaces) { space in
                                        Text(session.displayName(for: space)).tag(space)
                                    }
                                }

                                Picker(String(localized: "内屏"), selection: ruleInnerSpaceBinding(for: rule.id)) {
                                    ForEach(availableSpaces) { space in
                                        Text(session.displayName(for: space)).tag(space)
                                    }
                                }
                            } else {
                                Picker(String(localized: "解锁进入"), selection: ruleOuterSpaceBinding(for: rule.id)) {
                                    ForEach(availableSpaces) { space in
                                        Text(session.displayName(for: space)).tag(space)
                                    }
                                }
                            }

                            if biometricSettings.scheduleRules.count > 1 {
                                Button(String(localized: "删除时间段"), role: .destructive) {
                                    deleteScheduleRule(id: rule.id)
                                }
                            }
                        } header: {
                            if biometricSettings.scheduleRules.count > 1 {
                                Text(String.localizedStringWithFormat(String(localized: "时间段 %lld"), Int64(index + 1)))
                            } else {
                                Text(String(localized: "指定时间段"))
                            }
                        } footer: {
                            if showFooterHere {
                                Text(scheduleFooterSummary)
                            }
                        }
                    }

                    if biometricSettings.scheduleRules.count < BiometricUnlockSettings.maxScheduleRulesCount {
                        Section {
                            Button(String(localized: "添加时间段")) {
                                addScheduleRule()
                            }
                        } footer: {
                            Text(scheduleFooterSummary)
                        }
                    }
                }
            }

            Section {
                Picker(String(localized: "控制中心进入空间"), selection: controlCenterTargetSpaceBinding) {
                    ForEach(availableControlCenterTargets) { target in
                        Text(controlCenterTargetTitle(for: target)).tag(target)
                    }
                }
            }

            Section {
                Button(String(localized: "删除当前空间"), role: .destructive) {
                    beginDeleteCurrentSpace()
                }
                .disabled(isDeletingSpace)
            } footer: {
                Text(deleteCurrentSpaceFooter)
            }
        }
        .listStyle(.insetGrouped)
        #endif
        }
        .toggleStyle(.switch)
        .navigationTitle(String(localized: "空间管理"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reloadSpaceSettingsState()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            deleteSpacePasscode = ""
            verifiedDeletePasscode = nil
            pendingDeletePasscodeError = nil
            showingDeleteSpacePasscodePrompt = false
            showingDeleteSpaceConfirmationAlert = false
        }
        .sheet(isPresented: $showingDirectSecondSpaceSetup) {
            SecondSpaceSetupView(session: session) {
                showingDirectSecondSpaceSetup = false
                reloadSpaceSettingsState()
                completionAlert = SettingsCompletionAlert(message: String(localized: "第二空间创建完成"))
            }
        }
        .sheet(isPresented: $showingDeleteSpacePasscodePrompt, onDismiss: handleDeletePasscodeSheetDismissed) {
            SettingsPasscodePromptView(
                title: String(localized: "验证密码"),
                message: String(localized: "请输入当前空间的密码以继续。"),
                kind: currentSpacePasscodeKind,
                passcode: $deleteSpacePasscode,
                onCancel: {
                    deleteSpacePasscode = ""
                },
                onConfirm: {
                    verifyPasscodeForSpaceDeletion()
                }
            )
        }
        .fullScreenCover(isPresented: $showingSpaceNameEditor) {
            NavigationStack {
                SpaceNameEditorView(
                    primarySpaceName: $primarySpaceName,
                    secondarySpaceName: $secondarySpaceName
                ) {
                    session.updateDisplayName(primarySpaceName, for: .spaceA)
                    session.updateDisplayName(secondarySpaceName, for: .spaceB)
                    reloadSpaceSettingsState()
                    completionAlert = SettingsCompletionAlert(message: String(localized: "空间名称已更新"))
                }
            }
        }
        .alert(deleteSpaceAlertTitle, isPresented: $showingDeleteSpaceConfirmationAlert) {
            Button(String(localized: "取消"), role: .cancel) {
                verifiedDeletePasscode = nil
            }
            Button(String(localized: "删除"), role: .destructive) {
                executeDeleteCurrentSpace()
            }
        } message: {
            Text(deleteSpaceAlertMessage)
        }
        .alert(item: $completionAlert) { alert in
            Alert(title: Text(alert.message), dismissButton: .default(Text(String(localized: "知道了"))))
        }
    }

    private var availableSpaces: [VaultSpaceKind] {
        VaultSpaceKind.allCases.filter { session.isPasscodeConfigured(for: $0) }
    }

    #if !targetEnvironment(macCatalyst)
    private var availableControlCenterTargets: [QuickEntryTargetSpace] {
        session.isPasscodeConfigured(for: .spaceB)
            ? [.followDefault, .spaceA, .spaceB]
            : [.followDefault, .spaceA]
    }

    private var controlCenterTargetSpaceBinding: Binding<QuickEntryTargetSpace> {
        Binding(
            get: {
                availableControlCenterTargets.contains(controlCenterTargetSpace)
                    ? controlCenterTargetSpace
                    : .followDefault
            },
            set: { newValue in
                controlCenterTargetSpace = newValue
                QuickEntrySettingsStore.setControlCenterTargetSpace(newValue)
            }
        )
    }

    private func controlCenterTargetTitle(for target: QuickEntryTargetSpace) -> String {
        switch target {
        case .followDefault:
            return String(localized: "跟随默认解锁设置")
        case .spaceA:
            return session.displayName(for: .spaceA)
        case .spaceB:
            return session.displayName(for: .spaceB)
        }
    }
    #endif

    private var currentSpace: VaultSpaceKind {
        session.activeSpace ?? .spaceA
    }

    private var hasSecondSpace: Bool {
        session.isPasscodeConfigured(for: .spaceB)
    }

    private var currentSpacePasscodeKind: AppPasscodeKind {
        session.configuredPasscodeKind(for: currentSpace) ?? .fourDigits
    }

    private var deleteCurrentSpaceFooter: String {
        if hasSecondSpace {
            return String(localized: "删除当前空间全部内容，剩余空间保留为主要空间。")
        }
        return String(localized: "删除当前空间全部内容，并回到初始设置。")
    }

    private var deleteSpaceAlertTitle: String {
        String.localizedStringWithFormat(
            String(localized: "删除“%@”？"),
            session.displayName(for: currentSpace)
        )
    }

    private var deleteSpaceAlertMessage: String {
        if hasSecondSpace {
            return String(localized: "操作不可恢复。当前空间的全部内容将被永久删除，剩余空间保留为主要空间。")
        }
        return String(localized: "操作不可恢复。当前空间的全部内容将被永久删除，应用回到初始设置。")
    }

    private func beginDeleteCurrentSpace() {
        deleteSpacePasscode = ""
        verifiedDeletePasscode = nil
        pendingDeletePasscodeError = nil
        showingDeleteSpacePasscodePrompt = true
    }

    private func verifyPasscodeForSpaceDeletion() {
        let enteredPasscode = deleteSpacePasscode
        deleteSpacePasscode = ""
        let result = session.validatePasscode(enteredPasscode, for: currentSpace)
        switch result {
        case .success:
            verifiedDeletePasscode = enteredPasscode
            pendingDeletePasscodeError = nil
        case .failure:
            verifiedDeletePasscode = nil
            pendingDeletePasscodeError = String(localized: "密码错误")
        }
    }

    private func handleDeletePasscodeSheetDismissed() {
        if verifiedDeletePasscode != nil {
            showingDeleteSpaceConfirmationAlert = true
        } else if let error = pendingDeletePasscodeError {
            pendingDeletePasscodeError = nil
            completionAlert = SettingsCompletionAlert(message: error)
        }
    }

    private func executeDeleteCurrentSpace() {
        guard !isDeletingSpace, let passcode = verifiedDeletePasscode else { return }
        verifiedDeletePasscode = nil
        let targetSpace = currentSpace
        isDeletingSpace = true
        Task { @MainActor in
            let result = await session.deleteSpace(targetSpace, verifyingPasscode: passcode)
            isDeletingSpace = false
            if case let .failure(message) = result {
                completionAlert = SettingsCompletionAlert(message: message)
            }
        }
    }

    private var showsDisplaySplit: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        session.hasDeviceHinge
        #endif
    }

    private var splitByDisplayBinding: Binding<Bool> {
        Binding(
            get: { biometricSettings.splitByDisplay },
            set: { newValue in
                withAnimation {
                    updateBiometricSettings { settings in
                        let wasEnabled = settings.splitByDisplay
                        settings.splitByDisplay = newValue
                        if newValue && !wasEnabled && settings.manualInnerSpace == settings.manualSpace {
                            settings.manualInnerSpace = settings.manualSpace == .spaceA ? .spaceB : .spaceA
                        }
                    }
                }
            }
        )
    }

    private var scheduledModeBinding: Binding<Bool> {
        Binding(
            get: { biometricSettings.mode == .scheduled },
            set: { newValue in
                withAnimation {
                    updateBiometricSettings { settings in
                        settings.mode = newValue ? .scheduled : .manual
                        if newValue && settings.scheduleRules.isEmpty {
                            let defaultTarget: VaultSpaceKind = settings.manualSpace == .spaceA ? .spaceB : .spaceA
                            settings.scheduleRules = [
                                BiometricScheduleRule(
                                    weekdays: BiometricWeekday.allDays,
                                    startMinutes: 21 * 60,
                                    endMinutes: 8 * 60,
                                    outerSpace: settings.splitByDisplay ? settings.manualSpace : defaultTarget,
                                    innerSpace: settings.splitByDisplay ? settings.manualSpace : defaultTarget
                                )
                            ]
                        }
                    }
                }
            }
        )
    }

    private var manualSpaceBinding: Binding<VaultSpaceKind> {
        Binding(
            get: { biometricSettings.manualSpace },
            set: { newValue in
                updateBiometricSettings { settings in
                    settings.manualSpace = newValue
                }
            }
        )
    }

    private var manualInnerSpaceBinding: Binding<VaultSpaceKind> {
        Binding(
            get: { biometricSettings.manualInnerSpace },
            set: { newValue in
                updateBiometricSettings { settings in
                    settings.manualInnerSpace = newValue
                }
            }
        )
    }

    private func weekdaysBinding(for ruleID: UUID) -> Binding<Set<BiometricWeekday>> {
        Binding(
            get: {
                biometricSettings.scheduleRules.first(where: { $0.id == ruleID })?.weekdays ?? BiometricWeekday.allDays
            },
            set: { newValue in
                updateScheduleRule(id: ruleID) { rule in
                    rule.weekdays = newValue.isEmpty ? BiometricWeekday.allDays : newValue
                }
            }
        )
    }

    private func startDateBinding(for ruleID: UUID) -> Binding<Date> {
        Binding(
            get: {
                let minutes = biometricSettings.scheduleRules.first(where: { $0.id == ruleID })?.startMinutes ?? 21 * 60
                return dateFromMinutes(minutes)
            },
            set: { newDate in
                updateScheduleRule(id: ruleID) { rule in
                    rule.startMinutes = minutesFromDate(newDate)
                }
            }
        )
    }

    private func endDateBinding(for ruleID: UUID) -> Binding<Date> {
        Binding(
            get: {
                let minutes = biometricSettings.scheduleRules.first(where: { $0.id == ruleID })?.endMinutes ?? 8 * 60
                return dateFromMinutes(minutes)
            },
            set: { newDate in
                updateScheduleRule(id: ruleID) { rule in
                    rule.endMinutes = minutesFromDate(newDate)
                }
            }
        )
    }

    private func ruleOuterSpaceBinding(for ruleID: UUID) -> Binding<VaultSpaceKind> {
        Binding(
            get: {
                biometricSettings.scheduleRules.first(where: { $0.id == ruleID })?.outerSpace ?? .spaceB
            },
            set: { newValue in
                updateScheduleRule(id: ruleID) { rule in
                    rule.outerSpace = newValue
                    if !(showsDisplaySplit && biometricSettings.splitByDisplay) {
                        rule.innerSpace = newValue
                    }
                }
            }
        )
    }

    private func ruleInnerSpaceBinding(for ruleID: UUID) -> Binding<VaultSpaceKind> {
        Binding(
            get: {
                biometricSettings.scheduleRules.first(where: { $0.id == ruleID })?.innerSpace ?? .spaceB
            },
            set: { newValue in
                updateScheduleRule(id: ruleID) { rule in
                    rule.innerSpace = newValue
                }
            }
        )
    }

    private func addScheduleRule() {
        guard biometricSettings.scheduleRules.count < BiometricUnlockSettings.maxScheduleRulesCount else { return }
        withAnimation {
            updateBiometricSettings { settings in
                let defaultWeekdays: Set<BiometricWeekday> = settings.scheduleRules.contains(where: { $0.weekdays == BiometricWeekday.allDays })
                    ? BiometricWeekday.weekdaysOnly
                    : BiometricWeekday.allDays
                let defaultOuter: VaultSpaceKind = settings.splitByDisplay
                    ? settings.manualSpace
                    : (settings.manualSpace == .spaceA ? .spaceB : .spaceA)
                let defaultInner: VaultSpaceKind = settings.splitByDisplay
                    ? settings.manualSpace
                    : defaultOuter
                settings.scheduleRules.append(
                    BiometricScheduleRule(
                        weekdays: defaultWeekdays,
                        startMinutes: 9 * 60,
                        endMinutes: 18 * 60,
                        outerSpace: defaultOuter,
                        innerSpace: defaultInner
                    )
                )
            }
        }
    }

    private func deleteScheduleRule(id: UUID) {
        guard biometricSettings.scheduleRules.count > 1 else { return }
        withAnimation {
            updateBiometricSettings { settings in
                settings.scheduleRules.removeAll { $0.id == id }
            }
        }
    }

    private func updateScheduleRule(id: UUID, _ mutate: (inout BiometricScheduleRule) -> Void) {
        updateBiometricSettings { settings in
            guard let index = settings.scheduleRules.firstIndex(where: { $0.id == id }) else { return }
            mutate(&settings.scheduleRules[index])
        }
    }

    private func updateBiometricSettings(_ mutate: (inout BiometricUnlockSettings) -> Void) {
        var updated = biometricSettings
        mutate(&updated)
        let adjusted = adjustedBiometricSettings(updated)
        biometricSettings = adjusted
        adjusted.save()
    }

    private var nonScheduledDisplaySplitFooterSummary: String? {
        guard biometricSettings.mode == .manual, showsDisplaySplit, biometricSettings.splitByDisplay else {
            return nil
        }
        let outerName = session.displayName(for: biometricSettings.manualSpace)
        let innerName = session.displayName(for: biometricSettings.manualInnerSpace)
        if biometricSettings.manualSpace == biometricSettings.manualInnerSpace {
            return String.localizedStringWithFormat(
                String(localized: "外屏与内屏均进入%@。"),
                outerName
            )
        }
        return String.localizedStringWithFormat(
            String(localized: "合上使用外屏时进入%@，展开使用内屏时进入%@。"),
            outerName,
            innerName
        )
    }

    private var scheduleFooterSummary: String {
        if biometricSettings.scheduleRules.count > 1 {
            return String(localized: "按从上到下的顺序匹配首个符合的时间段，其余时间按平时设置解锁。")
        }

        guard let rule = biometricSettings.scheduleRules.first else {
            return ""
        }

        let weekdaySummary = BiometricWeekday.summary(for: rule.weekdays)
        let timeRange = formattedTimeRange(startMinutes: rule.startMinutes, endMinutes: rule.endMinutes)

        if showsDisplaySplit && biometricSettings.splitByDisplay {
            let ruleOutcome = displayOutcomeDescription(outer: rule.outerSpace, inner: rule.innerSpace)
            let defaultOutcome = displayOutcomeDescription(outer: biometricSettings.manualSpace, inner: biometricSettings.manualInnerSpace)
            return String.localizedStringWithFormat(
                String(localized: "%@ %@ %@；其余时间%@。"),
                weekdaySummary,
                timeRange,
                ruleOutcome,
                defaultOutcome
            )
        }

        return String.localizedStringWithFormat(
            String(localized: "%@ %@ 进入%@，其余时间进入%@。"),
            weekdaySummary,
            timeRange,
            session.displayName(for: rule.outerSpace),
            session.displayName(for: biometricSettings.manualSpace)
        )
    }

    private func displayOutcomeDescription(outer: VaultSpaceKind, inner: VaultSpaceKind) -> String {
        let outerName = session.displayName(for: outer)
        let innerName = session.displayName(for: inner)
        if outer == inner {
            return String.localizedStringWithFormat(
                String(localized: "外屏与内屏均进入%@"),
                outerName
            )
        }
        return String.localizedStringWithFormat(
            String(localized: "外屏进入%@、内屏进入%@"),
            outerName,
            innerName
        )
    }

    private func formattedTimeRange(startMinutes: Int, endMinutes: Int) -> String {
        let startText = formattedMinutes(startMinutes)
        let endText = formattedMinutes(endMinutes)
        if startMinutes > endMinutes {
            return String.localizedStringWithFormat(
                String(localized: "%@ 至次日 %@"),
                startText,
                endText
            )
        }
        return "\(startText)–\(endText)"
    }

    private func formattedMinutes(_ minutes: Int) -> String {
        let clamped = ((minutes % (24 * 60)) + (24 * 60)) % (24 * 60)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    private func reloadSpaceSettingsState() {
        biometricSettings = adjustedBiometricSettings(BiometricUnlockSettings.load())
        primarySpaceName = session.displayName(for: .spaceA)
        secondarySpaceName = session.displayName(for: .spaceB)
        #if !targetEnvironment(macCatalyst)
        controlCenterTargetSpace = QuickEntrySettingsStore.controlCenterTargetSpace()
        #endif
    }

    private func adjustedBiometricSettings(_ settings: BiometricUnlockSettings) -> BiometricUnlockSettings {
        guard availableSpaces.contains(.spaceB) else {
            let resetRules = settings.scheduleRules.map { rule in
                BiometricScheduleRule(
                    id: rule.id,
                    weekdays: rule.weekdays,
                    startMinutes: rule.startMinutes,
                    endMinutes: rule.endMinutes,
                    outerSpace: .spaceA,
                    innerSpace: .spaceA
                )
            }
            return BiometricUnlockSettings(
                mode: .manual,
                manualSpace: .spaceA,
                manualInnerSpace: .spaceA,
                splitByDisplay: false,
                scheduleRules: resetRules
            )
        }
        return settings
    }

    private func dateFromMinutes(_ minutes: Int) -> Date {
        var components = DateComponents()
        components.hour = (minutes / 60) % 24
        components.minute = minutes % 60
        return Calendar.current.date(from: components) ?? .now
    }

    private func minutesFromDate(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

private struct BiometricScheduleWeekdaysView: View {
    @Binding var weekdays: Set<BiometricWeekday>

    var body: some View {
        Group {
            #if targetEnvironment(macCatalyst)
            MacSettingsPageContainer {
                MacSettingsSection {
                    ForEach(Array(BiometricWeekday.allCases.enumerated()), id: \.element.id) { index, day in
                        if index > 0 {
                            Divider()
                        }
                        weekdayRow(day)
                    }
                }
            }
            #else
            List {
                Section {
                    ForEach(BiometricWeekday.allCases) { day in
                        weekdayRow(day)
                    }
                }
            }
            .listStyle(.insetGrouped)
            #endif
        }
        .navigationTitle(String(localized: "重复"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func weekdayRow(_ day: BiometricWeekday) -> some View {
        let isSelected = weekdays.contains(day)
        return Button {
            toggleWeekday(day)
        } label: {
            HStack {
                Text(day.fullTitle)
                    .foregroundStyle(.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleWeekday(_ day: BiometricWeekday) {
        var updated = weekdays
        if updated.contains(day) {
            guard updated.count > 1 else { return }
            updated.remove(day)
        } else {
            updated.insert(day)
        }
        weekdays = updated
    }
}

private struct SettingsCompletionAlert: Identifiable {
    let id = UUID()
    let message: String
}

#if DEBUG
#Preview("密码设置") {
    NavigationStack {
        PasswordSettingsView(session: PreviewSupport.session())
    }
}

#Preview("空间设置") {
    NavigationStack {
        SpaceSettingsView(session: PreviewSupport.session())
    }
}
#endif
