import SwiftUI

/// 第二空间初始化流程。密码类型固定跟随主空间。
struct SecondSpaceSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: AppSessionViewModel
    @StateObject private var draft = PasscodeDraftController()

    let onCreated: () -> Void

    @State private var stage: Stage = .introduction
    @State private var errorMessage: String?
    @State private var errorShakeCount = 0

    private enum Stage {
        case introduction
        case passcodeEntry
        case passcodeConfirmation
    }

    var body: some View {
        NavigationStack {
            List {
                switch stage {
                case .introduction:
                    Section {
                        Text(session.displayName(for: .spaceB))
                            .font(.title3)
                            .fontWeight(.bold)
                            .listRowSeparator(.hidden)
                        Text(String(localized: "第二空间适合需要两套媒体库的用户。它会拥有自己的密码以及自己的媒体库。"))
                            .foregroundStyle(.secondary)
                    }
                    .listStyle(.plain)

                    Section {
                        Button(String(localized: "继续")) {
                            draft.reset(kind: resolvedKind)
                            errorMessage = nil
                            stage = .passcodeEntry
                        }
                    }
                case .passcodeEntry:
                    passcodeSection(
                        title: String.localizedStringWithFormat(
                            String(localized: "设置%@密码"),
                            session.displayName(for: .spaceB)
                        ),
                        text: $draft.primaryValue,
                        kind: resolvedKind,
                        prompt: resolvedKind == .custom
                            ? String(localized: "请使用大于 6 位且至少包含 1 个字母的密码。")
                            : String.localizedStringWithFormat(
                                String(localized: "%1$@的密码类型需要和%2$@保持一致。"),
                                session.displayName(for: .spaceB),
                                session.displayName(for: .spaceA)
                            )
                    )
                    errorSection

                case .passcodeConfirmation:
                    passcodeSection(
                        title: String(localized: "确认密码"),
                        text: $draft.confirmationValue,
                        kind: resolvedKind,
                        prompt: resolvedKind == .custom
                            ? String(localized: "请再次输入密码。")
                            : String.localizedStringWithFormat(
                                String(localized: "输入完成后点击右上角创建%@。"),
                                session.displayName(for: .spaceB)
                            )
                    )
                    errorSection
                }
            }
            #if targetEnvironment(macCatalyst)
            .scrollContentBackground(.hidden)
            .background(SettingsAppearance.pageBackground.ignoresSafeArea())
            #endif
            .listStyle(.insetGrouped)
            .navigationTitle(stage == .introduction ? String.localizedStringWithFormat(String(localized: "设置%@"), session.displayName(for: .spaceB)) : String(localized: "设置密码"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if stage == .introduction {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .fontWeight(.medium)
                        }
                        .accessibilityLabel(String(localized: "取消"))
                    } else {
                        Button {
                            goBack()
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel(String(localized: "上一步"))
                    }
                }

                if stage != .introduction {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if stage == .passcodeEntry {
                                continueToConfirmation()
                            } else {
                                create()
                            }
                        } label: {
                            Image(systemName: "checkmark")
                        }
                        .disabled(primaryActionDisabled)
                        .tint(.blue)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel(
                            stage == .passcodeEntry
                                ? String(localized: "确认并继续")
                                : String.localizedStringWithFormat(String(localized: "创建%@"), session.displayName(for: .spaceB))
                        )
                    }
                }
            }
            .onChange(of: draft.primaryValue) { _, _ in draft.sanitize() }
            .onChange(of: draft.confirmationValue) { _, _ in draft.sanitize() }
            .onAppear { draft.reset(kind: resolvedKind) }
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

    private var primaryActionDisabled: Bool {
        switch stage {
        case .introduction:
            return false
        case .passcodeEntry:
            return !resolvedKind.isReadyForSubmission(draft.primaryValue)
        case .passcodeConfirmation:
            return !resolvedKind.isReadyForSubmission(draft.confirmationValue)
        }
    }

    private var resolvedKind: AppPasscodeKind {
        session.configuredPasscodeKind(for: .spaceA) ?? .fourDigits
    }

    private func create() {
        draft.sanitize()

        guard draft.normalizedPrimaryValue == draft.normalizedConfirmationValue else {
            draft.confirmationValue = ""
            presentError(String(localized: "两次输入的密码不一致。"))
            return
        }

        switch session.createSpacePasscode(for: .spaceB, passcode: draft.normalizedPrimaryValue, kind: resolvedKind) {
        case .success:
            onCreated()
            dismiss()
        case let .failure(message):
            draft.confirmationValue = ""
            presentError(message)
        }
    }

    private func continueToConfirmation() {
        draft.sanitize()

        guard resolvedKind.isValid(draft.normalizedPrimaryValue) else {
            draft.primaryValue = ""
            presentError(String(localized: "密码格式不符合要求。"))
            return
        }

        errorMessage = nil
        draft.confirmationValue = ""
        stage = .passcodeConfirmation
    }

    private func presentError(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        errorShakeCount += 1
        errorMessage = message
    }

    private func goBack() {
        errorMessage = nil
        switch stage {
        case .introduction:
            break
        case .passcodeEntry:
            stage = .introduction
        case .passcodeConfirmation:
            stage = .passcodeEntry
        }
    }

    @ViewBuilder
    private func passcodeSection(
        title: String,
        text: Binding<String>,
        kind: AppPasscodeKind,
        prompt: String
    ) -> some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "key.viewfinder")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .foregroundStyle(.tint)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title3)
                    .fontWeight(.bold)

                Text(prompt)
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
                            create()
                        }
                    }
                )
                .id(stage)
            }
            .listRowBackground(Color.clear)
        }
    }
}
