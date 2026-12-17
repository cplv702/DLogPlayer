import SwiftUI

struct TransportControlsView: View {
    @ObservedObject var controller: VideoPlayerController

    var body: some View {
        VStack(spacing: 8) {
            // Scrub Timeline
            HStack(spacing: 10) {
                Text(formatTime(controller.currentTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { controller.currentTime },
                        set: { controller.scrub(to: $0) }
                    ),
                    in: 0...max(0.1, controller.duration),
                    onEditingChanged: { editing in
                        if editing {
                            controller.beginScrubbing()
                        } else {
                            controller.endScrubbing(at: controller.currentTime)
                        }
                    }
                )
                .tint(.orange)
                .disabled(controller.assetInfo == nil)

                Text(formatTime(controller.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }

            // Playback + Comparison Action Row
            HStack(spacing: 10) {
                Button {
                    controller.stepFrame(forward: false)
                } label: {
                    Image(systemName: "backward.frame.fill")
                        .font(.callout)
                }
                .disabled(controller.assetInfo == nil)

                Button {
                    controller.togglePlayPause()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.orange)
                }
                .disabled(controller.assetInfo == nil)

                Button {
                    controller.stepFrame(forward: true)
                } label: {
                    Image(systemName: "forward.frame.fill")
                        .font(.callout)
                }
                .disabled(controller.assetInfo == nil)

                Button {
                    controller.toggleLoop()
                } label: {
                    Image(systemName: "repeat")
                        .font(.callout)
                        .foregroundStyle(controller.isLooping ? .orange : .secondary)
                }

                Spacer()

                // Split-screen wipe toggle
                Button {
                    controller.settings.isSplitScreenEnabled.toggle()
                    if controller.settings.isSplitScreenEnabled {
                        controller.settings.isBypassed = false
                    }
                } label: {
                    Label("Split", systemImage: "rectangle.split.2x1")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            controller.settings.isSplitScreenEnabled ? Color.orange.opacity(0.24) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundStyle(controller.settings.isSplitScreenEnabled ? .orange : .primary)
                }
                .buttonStyle(.plain)

                // Bypass toggle
                Button {
                    controller.settings.isBypassed.toggle()
                } label: {
                    Text(controller.settings.isBypassed ? "Original" : "Bypass")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            controller.settings.isBypassed ? Color.red.opacity(0.28) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundStyle(controller.settings.isBypassed ? .red : .primary)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(white: 0.06))
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
