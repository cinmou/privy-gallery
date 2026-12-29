#if !targetEnvironment(macCatalyst)
import AVFoundation
import SwiftUI
import UIKit

struct VaultCameraSheetView: View {
    @ObservedObject var viewModel: MediaLibraryViewModel
    let targetAlbumID: UUID?
    let initialMode: VaultCameraCaptureMode
    let onDismiss: () -> Void
    let onOpenMembership: () -> Void

    @StateObject private var controller: VaultCameraController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @State private var autoLockToken = UUID()
    @State private var savedCount = 0
    @State private var pendingSaveCount = 0
    @State private var hasReservedVideoQuota = false
    @State private var showingShutterFlash = false
    @State private var focusIndicatorPoint: CGPoint?
    @State private var focusIndicatorToken = UUID()
    @State private var showingQuotaAlert = false
    @State private var transientErrorBanner: String?

    init(
        viewModel: MediaLibraryViewModel,
        targetAlbumID: UUID?,
        initialMode: VaultCameraCaptureMode,
        onDismiss: @escaping () -> Void,
        onOpenMembership: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.targetAlbumID = targetAlbumID
        self.initialMode = initialMode
        self.onDismiss = onDismiss
        self.onOpenMembership = onOpenMembership
        _controller = StateObject(wrappedValue: VaultCameraController(initialMode: initialMode))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch controller.authorizationState {
            case .authorized, .undetermined:
                cameraWorkspace
            case .denied:
                permissionDeniedView
            case .unavailable:
                cameraUnavailableView
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            configureCaptureCallbacks()
            setAutoLockSuspended(true)
            await controller.start()
        }
        .onDisappear {
            if hasReservedVideoQuota {
                hasReservedVideoQuota = false
                viewModel.releaseReservedCaptureQuotaSlot()
            }
            controller.stop(discardActiveRecording: false)
            setAutoLockSuspended(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            if hasReservedVideoQuota {
                hasReservedVideoQuota = false
                viewModel.releaseReservedCaptureQuotaSlot()
            }
            controller.stop(discardActiveRecording: true)
            setAutoLockSuspended(false)
            VaultCameraCaptureSupport.cleanupAllTemporaryDirectories()
            onDismiss()
        }
        .onChange(of: controller.errorMessage) { _, message in
            guard let message, !message.isEmpty else { return }
            showErrorBanner(message)
            controller.errorMessage = nil
        }
        .alert(String(localized: "已达导入上限"), isPresented: $showingQuotaAlert) {
            Button(String(localized: "查看会员")) {
                controller.stop(discardActiveRecording: false)
                onDismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    onOpenMembership()
                }
            }
            Button(String(localized: "知道了"), role: .cancel) {}
        } message: {
            if savedCount > 0 {
                Text(
                    String.localizedStringWithFormat(
                        String(localized: "普通用户最多保存 %lld 个照片和视频。刚才已拍摄的项目已安全保存到当前空间。"),
                        Int64(SharedImportConstants.freeMediaLimit)
                    )
                )
            } else {
                Text(
                    String.localizedStringWithFormat(
                        String(localized: "普通用户最多保存 %lld 个照片和视频，开通完整版后可无限制拍摄和导入。"),
                        Int64(SharedImportConstants.freeMediaLimit)
                    )
                )
            }
        }
    }

    private var cameraWorkspace: some View {
        ZStack {
            ZStack {
                VaultCameraPreviewView(
                    session: controller.captureSession,
                    onAttachLayer: { layer in
                        controller.attachPreviewLayer(layer)
                    },
                    onTapFocus: { point in
                        controller.focus(at: point)
                        showFocusIndicator(at: point)
                    },
                    onPinchBegan: {
                        controller.beginPinchZoom()
                    },
                    onPinchChanged: { scale in
                        controller.updatePinchZoom(scale: scale)
                    }
                )

                if let point = focusIndicatorPoint {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.yellow, lineWidth: 1.5)
                        .frame(width: 72, height: 72)
                        .position(point)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea()

            if showingShutterFlash {
                Color.black
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if controller.isInterrupted {
                VaultCameraInterruptedOverlay()
            }

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                VaultCameraStatusBanners(
                    showMicrophoneMutedBanner: controller.mode == .video && controller.isMicrophoneMutedByPermission,
                    transientErrorBanner: transientErrorBanner
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                bottomControls
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
        }
    }

    private var topBar: some View {
        ZStack {
            // Center status: recording timer or target album indicator.
            if controller.mode == .video, controller.isRecording {
                VaultCameraRecordingBadge(durationSeconds: controller.recordingDurationSeconds)
            } else if let targetBadge = targetAlbumBadge {
                Label(targetBadge.title, systemImage: targetBadge.systemImage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.45), in: Capsule())
                    .frame(maxWidth: 200)
            }

            HStack {
                if !controller.isRecording {
                    if savedCount > 0 || pendingSaveCount > 0 {
                        Button {
                            onDismiss()
                        } label: {
                            Text(String(localized: "完成"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Color.yellow, in: Capsule())
                        }
                    } else {
                        Button {
                            onDismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .accessibilityLabel(String(localized: "关闭"))
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }

                Spacer()

                if controller.isFlashControlAvailable && !controller.isRecording {
                    VaultCameraFlashButton(flashMode: controller.flashMode) {
                        controller.cycleFlashMode()
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 16) {
            if !controller.zoomPresets.isEmpty {
                VaultCameraZoomPresetBar(
                    presets: controller.zoomPresets,
                    activePresetID: controller.activeZoomPresetID(),
                    onSelect: { controller.selectZoomPreset($0) }
                )
            }

            if !controller.isRecording {
                VaultCameraModeSwitcherBar(selectedMode: controller.mode) {
                    controller.selectMode($0)
                }
            }

            HStack {
                savedCounterSlot
                    .frame(width: 84, alignment: .leading)

                Spacer()

                VaultCameraShutterButton(
                    mode: controller.mode,
                    isRecording: controller.isRecording,
                    isEnabled: controller.isSessionRunning,
                    reduceMotion: reduceMotion,
                    action: handleShutterTap
                )

                Spacer()

                HStack {
                    Spacer()
                    if controller.canSwitchCamera && !controller.isRecording {
                        VaultCameraSwitchButton {
                            controller.toggleCameraPosition()
                        }
                    }
                }
                .frame(width: 84, alignment: .trailing)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.black.opacity(0.45))
        )
    }

    @ViewBuilder
    private var savedCounterSlot: some View {
        if savedCount > 0 || pendingSaveCount > 0 {
            HStack(spacing: 6) {
                if pendingSaveCount > 0 {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.75)
                } else {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.yellow)
                }
                Text("\(savedCount)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(.white.opacity(0.18), in: Capsule())
            .accessibilityLabel(
                String.localizedStringWithFormat(
                    String(localized: "本次已加密保存 %lld 项"),
                    Int64(savedCount)
                )
            )
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.slash")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(String(localized: "需要相机权限"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text(String(localized: "允许访问相机后，拍摄的照片和视频会直接加密保存到当前空间，不经过系统图库。"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            HStack(spacing: 12) {
                Button(String(localized: "关闭")) {
                    onDismiss()
                }
                .buttonStyle(.bordered)

                Button(String(localized: "前往设置")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .padding()
    }

    private var cameraUnavailableView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.slash")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(String(localized: "当前设备不支持拍照"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Button(String(localized: "关闭")) {
                onDismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var targetAlbumBadge: (title: String, systemImage: String)? {
        guard let targetAlbumID, let album = viewModel.album(for: targetAlbumID) else { return nil }
        switch album.kind {
        case .secureLibrary, .secureCustom:
            return (album.displayName, "lock.shield.fill")
        case .custom:
            return (album.displayName, "rectangle.stack")
        default:
            return nil
        }
    }

    // MARK: - Actions & Callbacks

    private func handleShutterTap() {
        switch controller.mode {
        case .photo:
            guard viewModel.reserveCaptureQuotaSlot() else {
                showingQuotaAlert = true
                return
            }
            pendingSaveCount += 1
            triggerShutterFeedback()
            controller.capturePhoto()

        case .video:
            if controller.isRecording {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                controller.toggleVideoRecording()
            } else {
                guard !hasReservedVideoQuota else { return }
                guard viewModel.reserveCaptureQuotaSlot() else {
                    showingQuotaAlert = true
                    return
                }
                hasReservedVideoQuota = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                controller.toggleVideoRecording()
            }
        }
    }

    private func configureCaptureCallbacks() {
        controller.onPhotoCaptureResult = { result in
            switch result {
            case let .success((data, fileExtension, capturedAt)):
                Task {
                    let success = await viewModel.importCapturedPhoto(
                        data: data,
                        fileExtension: fileExtension,
                        capturedAt: capturedAt,
                        directlyInto: targetAlbumID,
                        consumingReservedQuota: true
                    )
                    pendingSaveCount = max(0, pendingSaveCount - 1)
                    if success {
                        savedCount += 1
                    } else if let error = viewModel.lastErrorMessage {
                        showErrorBanner(error)
                        viewModel.dismissError()
                    }
                }
            case .failure:
                pendingSaveCount = max(0, pendingSaveCount - 1)
                viewModel.releaseReservedCaptureQuotaSlot()
            }
        }

        controller.onVideoCaptureResult = { result in
            let consumedQuota = hasReservedVideoQuota
            hasReservedVideoQuota = false

            switch result {
            case let .success((videoURL, capturedAt)):
                pendingSaveCount += 1
                Task {
                    let success = await viewModel.importCapturedVideo(
                        at: videoURL,
                        capturedAt: capturedAt,
                        directlyInto: targetAlbumID,
                        consumingReservedQuota: consumedQuota
                    )
                    pendingSaveCount = max(0, pendingSaveCount - 1)
                    if success {
                        savedCount += 1
                    } else if let error = viewModel.lastErrorMessage {
                        showErrorBanner(error)
                        viewModel.dismissError()
                    }
                }
            case .failure:
                if consumedQuota {
                    viewModel.releaseReservedCaptureQuotaSlot()
                }
            }
        }
    }

    private func triggerShutterFeedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard !reduceMotion else { return }
        showingShutterFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            showingShutterFlash = false
        }
    }

    private func showFocusIndicator(at point: CGPoint) {
        let token = UUID()
        focusIndicatorToken = token
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
            focusIndicatorPoint = point
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            guard focusIndicatorToken == token else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                focusIndicatorPoint = nil
            }
        }
    }

    private func showErrorBanner(_ message: String) {
        transientErrorBanner = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if transientErrorBanner == message {
                transientErrorBanner = nil
            }
        }
    }

    private func setAutoLockSuspended(_ suspended: Bool) {
        NotificationCenter.default.post(
            name: .vaultAutoLockSuspensionDidChange,
            object: nil,
            userInfo: [
                "token": autoLockToken,
                "suspended": suspended
            ]
        )
    }
}
#endif
