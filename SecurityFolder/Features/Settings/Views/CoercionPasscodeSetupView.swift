import SwiftUI

struct CoercionPasscodeSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: AppSessionViewModel
    @StateObject private var draft = PasscodeDraftController()

    let onSaved: (() -> Void)?
    @State var stage: Stage = .warningOne
    @State private var remainingSeconds: Int = 10
    @State private var progressTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var errorShakeCount = 0

    enum Stage {
        case warningOne
        case warningTwo
        case passcodeEntry
        case passcodeConfirmation
    }

    var body: some View {
        NavigationStack {
            List {
                switch stage {
                case .warningOne:
                    warningSection(
                        title: String(localized: "风险提示"),
                        message: String(localized: "胁迫密码不会解锁您的相册，相反，只要输入正确，应用就会立即清空所有数据并让退出。此过程中会丢失所有的数据，谨记数据无价。"),
                        buttonTitle: String(localized: "我已理解")
                    ) {
                        stage = .warningTwo
                    }
                case .warningTwo:
                    warningSection(
                        title: String(localized: "风险提示"),
                        message: String(localized: "胁迫密码一旦触发，所有本地媒体、空间密码和设置都会被抹除。请定时做好备份工作，被抹除的数据无法恢复。"),
                        buttonTitle: String(localized: "我已完全知晓")
                    ) {
                        stage = .passcodeEntry
                    }
                case .passcodeEntry:
                    passcodeSection(
                        title: String(localized: "设置胁迫密码"),
                        message: String(localized: "胁迫密码类型必须和两个空间保持一致，而且不能和任何一个空间的解锁密码相同。"),
                        text: $draft.primaryValue,
                        kind: resolvedKind
                    )
                    errorSection
                case .passcodeConfirmation:
                    passcodeSection(
                        title: String(localized: "确认胁迫密码"),
                        message: String(localized: "请再次输入胁迫密码。"),
                        text: $draft.confirmationValue,
                        kind: resolvedKind
                    )
                    errorSection
                }
            }
            #if targetEnvironment(macCatalyst)
            .scrollContentBackground(.hidden)
            .background(SettingsAppearance.pageBackground.ignoresSafeArea())
            #endif
            .listStyle(.insetGrouped)
            .navigationTitle(stage == .warningOne || stage == .warningTwo ? String(localized: "风险确认") : String(localized: "设置胁迫密码"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if stage == .warningTwo {
                            stage = .warningOne
                        } else if stage == .passcodeEntry {
                            stage = .warningTwo
                            draft.primaryValue = ""
                            errorMessage = nil
                        } else if stage == .passcodeConfirmation {
                            stage = .passcodeEntry
                            draft.confirmationValue = ""
                            errorMessage = nil
                        } else {
                            dismiss()
                        }
                    } label: {
                        if stage == .warningOne {
                            Image(systemName: "xmark")
                                .fontWeight(.medium)
                        } else {
                            Image(systemName: "chevron.left")
                        }
                    }
                    .accessibilityLabel(stage == .warningOne ? String(localized: "取消") : String(localized: "上一步"))
                }
                if stage == .passcodeEntry || stage == .passcodeConfirmation {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if stage == .passcodeEntry {
                                continueToConfirmation()
                            } else {
                                saveCoercionPasscode()
                            }
                        } label: {
                            Image(systemName: "checkmark")
                        }
                        .disabled(primaryActionDisabled)
                        .tint(.blue)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel(stage == .passcodeEntry ? String(localized: "确认并继续") : String(localized: "保存胁迫密码"))
                    }
                }
            }
            .onAppear {
                startConsentCountdown()
                draft.reset(kind: resolvedKind)
            }
            .onDisappear {
                progressTask?.cancel()
                progressTask = nil
            }
            .onChange(of: stage) { _, _ in
                if stage == .warningOne || stage == .warningTwo {
                    startConsentCountdown()
                } else {
                    progressTask?.cancel()
                }
            }
            .onChange(of: draft.primaryValue) { _, _ in draft.sanitize() }
            .onChange(of: draft.confirmationValue) { _, _ in draft.sanitize() }
        }
    }

    @ViewBuilder
    private var errorSection: some View {
        if let errorMessage {
            Section {
                Text(errorMessage)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func warningSection(
        title: String,
        message: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .foregroundStyle(.secondary)
                Text(
                    remainingSeconds > 0
                    ? String.localizedStringWithFormat(String(localized: "请阅读 %lld 秒"), Int64(remainingSeconds))
                    : String(localized: "已阅读完成")
                )
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())

            Button(action: action) {
                Text(buttonTitle)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .disabled(remainingSeconds > 0)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var resolvedKind: AppPasscodeKind {
        session.configuredPasscodeKind(for: .spaceA) ?? .fourDigits
    }

    private var primaryActionDisabled: Bool {
        switch stage {
        case .warningOne, .warningTwo:
            return false
        case .passcodeEntry:
            return !resolvedKind.isReadyForSubmission(draft.primaryValue)
        case .passcodeConfirmation:
            return !resolvedKind.isReadyForSubmission(draft.confirmationValue)
        }
    }

    private func startConsentCountdown() {
        progressTask?.cancel()
        remainingSeconds = 10

        progressTask = Task {
            for step in (0..<10).reversed() {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                remainingSeconds = step
            }
        }
    }

    private func continueToConfirmation() {
        draft.sanitize()

        guard resolvedKind.isValid(draft.normalizedPrimaryValue) else {
            draft.primaryValue = ""
            presentError(String(localized: "密码格式错误。"))
            return
        }

        errorMessage = nil
        draft.confirmationValue = ""
        stage = .passcodeConfirmation
    }

    private func saveCoercionPasscode() {
        draft.sanitize()

        guard draft.normalizedPrimaryValue == draft.normalizedConfirmationValue else {
            draft.confirmationValue = ""
            presentError(String(localized: "两次输入的密码不一致。"))
            return
        }

        switch session.configureCoercionPasscode(draft.normalizedPrimaryValue, kind: resolvedKind, for: .spaceA) {
        case .success:
            onSaved?()
            dismiss()
        case let .failure(message):
            draft.confirmationValue = ""
            presentError(message)
        }
    }

    @ViewBuilder
    private func passcodeSection(
        title: String,
        message: String,
        text: Binding<String>,
        kind: AppPasscodeKind
    ) -> some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.shield")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 62, height: 62)
                    .foregroundStyle(.red)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title3)
                    .fontWeight(.bold)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                PasscodeInputField(
                    kind: kind,
                    value: text,
                    submitLabel: stage == .passcodeEntry ? .next : .done,
                    shakeTrigger: errorShakeCount,
                    onSubmit: {
                        guard !primaryActionDisabled else { return }
                        if stage == .passcodeEntry {
                            continueToConfirmation()
                        } else {
                            saveCoercionPasscode()
                        }
                    }
                )
                .id(stage)
            }
            .listRowBackground(Color.clear)
        }
    }

    private func presentError(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        errorShakeCount += 1
        errorMessage = message
    }
}

#if DEBUG
#Preview("风险确认1") {
    CoercionPasscodeSetupView(session: PreviewSupport.session(), onSaved: nil, stage: .warningOne)
}

#Preview("风险确认2") {
    CoercionPasscodeSetupView(session: PreviewSupport.session(), onSaved: nil, stage: .warningTwo)
}

#Preview("设置胁迫密码") {
    CoercionPasscodeSetupView(session: PreviewSupport.session(), onSaved: nil, stage: .passcodeEntry)
}
#endif
