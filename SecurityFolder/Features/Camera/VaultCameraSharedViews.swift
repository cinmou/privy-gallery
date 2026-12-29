#if !targetEnvironment(macCatalyst)
import AVFoundation
import SwiftUI
import UIKit

enum VaultCameraDurationFormatter {
    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

struct VaultCameraRecordingBadge: View {
    let durationSeconds: TimeInterval

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)
            Text(VaultCameraDurationFormatter.format(durationSeconds))
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.red.opacity(0.85), in: Capsule())
    }
}

struct VaultCameraFlashButton: View {
    let flashMode: VaultCameraFlashMode
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: flashMode.systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(flashMode == .on ? Color.yellow : .white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.45), in: Circle())
        }
        .accessibilityLabel(flashMode.accessibilityLabel)
    }
}

struct VaultCameraSwitchButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.triangle.2.circlepath.camera")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel(String(localized: "切换摄像头"))
    }
}

struct VaultCameraStatusBanners: View {
    let showMicrophoneMutedBanner: Bool
    let transientErrorBanner: String?

    var body: some View {
        VStack(spacing: 8) {
            if showMicrophoneMutedBanner {
                Label(String(localized: "未开启麦克风，将录制无声视频"), systemImage: "mic.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.55), in: Capsule())
            }

            if let transientErrorBanner {
                Text(transientErrorBanner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.red.opacity(0.85), in: Capsule())
            }
        }
    }
}

struct VaultCameraZoomPresetBar: View {
    let presets: [VaultCameraZoomPreset]
    let activePresetID: String?
    let onSelect: (VaultCameraZoomPreset) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(presets) { preset in
                let isSelected = preset.id == activePresetID
                Button {
                    onSelect(preset)
                } label: {
                    Text(isSelected ? "\(preset.displayLabel)×" : preset.displayLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.yellow : .white)
                        .frame(minWidth: 36, minHeight: 36)
                        .background(
                            Circle()
                                .fill(isSelected ? .black.opacity(0.65) : .black.opacity(0.35))
                        )
                }
                .accessibilityLabel(
                    String.localizedStringWithFormat(
                        String(localized: "%@ 倍变焦"),
                        preset.displayLabel
                    )
                )
            }
        }
    }
}

struct VaultCameraModeSwitcherBar: View {
    let selectedMode: VaultCameraCaptureMode
    let onSelect: (VaultCameraCaptureMode) -> Void

    var body: some View {
        HStack(spacing: 24) {
            ForEach(VaultCameraCaptureMode.allCases) { mode in
                let isSelected = selectedMode == mode
                Button {
                    onSelect(mode)
                } label: {
                    Text(mode.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.yellow : .white.opacity(0.72))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
            }
        }
    }
}

struct VaultCameraShutterButton: View {
    let mode: VaultCameraCaptureMode
    let isRecording: Bool
    let isEnabled: Bool
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(.white, lineWidth: 4)
                    .frame(width: 74, height: 74)

                switch mode {
                case .photo:
                    Circle()
                        .fill(.white)
                        .frame(width: 60, height: 60)
                case .video:
                    if isRecording {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.red)
                            .frame(width: 30, height: 30)
                    } else {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 60, height: 60)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isRecording)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: mode)
        }
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityLabelText: String {
        switch mode {
        case .photo:
            return String(localized: "拍照")
        case .video:
            return isRecording ? String(localized: "停止录像") : String(localized: "开始录像")
        }
    }
}

struct VaultCameraInterruptedOverlay: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.metering.unknown")
                .font(.title2)
            Text(String(localized: "相机暂时不可用"))
                .font(.headline)
            Text(String(localized: "多任务分屏或系统占用结束后会自动恢复。"))
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(24)
    }
}

struct VaultCameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    let onAttachLayer: (AVCaptureVideoPreviewLayer) -> Void
    let onTapFocus: (CGPoint) -> Void
    let onPinchBegan: () -> Void
    let onPinchChanged: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTapFocus: onTapFocus,
            onPinchBegan: onPinchBegan,
            onPinchChanged: onPinchChanged
        )
    }

    func makeUIView(context: Context) -> CameraPreviewContainerView {
        let view = CameraPreviewContainerView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        onAttachLayer(view.previewLayer)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ uiView: CameraPreviewContainerView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
            onAttachLayer(uiView.previewLayer)
        }
        context.coordinator.onTapFocus = onTapFocus
        context.coordinator.onPinchBegan = onPinchBegan
        context.coordinator.onPinchChanged = onPinchChanged
    }

    final class Coordinator: NSObject {
        var onTapFocus: (CGPoint) -> Void
        var onPinchBegan: () -> Void
        var onPinchChanged: (CGFloat) -> Void

        init(
            onTapFocus: @escaping (CGPoint) -> Void,
            onPinchBegan: @escaping () -> Void,
            onPinchChanged: @escaping (CGFloat) -> Void
        ) {
            self.onTapFocus = onTapFocus
            self.onPinchBegan = onPinchBegan
            self.onPinchChanged = onPinchChanged
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view as? CameraPreviewContainerView else { return }
            onTapFocus(recognizer.location(in: view))
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                onPinchBegan()
            case .changed:
                onPinchChanged(recognizer.scale)
            default:
                break
            }
        }
    }
}

final class CameraPreviewContainerView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}
#endif
