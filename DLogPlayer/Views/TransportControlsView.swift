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
                .tint(.blue)
                .disabled(controller.assetInfo == nil)

                Text(formatTime(controller.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }

            // Playback + Comparison & Monitor Action Row
            HStack(spacing: 8) {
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
                        .font(.system(size: 28))
                        .foregroundStyle(.blue)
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
                        .font(.subheadline)
                        .foregroundStyle(controller.isLooping ? .blue : .secondary)
                }

                Button {
                    controller.toggleMute()
                } label: {
                    Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.subheadline)
                        .foregroundStyle(controller.isMuted ? .red : .secondary)
                }

                Spacer(minLength: 4)

                // Live Histogram toggle
                Button {
                    controller.toggleHistogram()
                } label: {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            controller.isHistogramVisible ? Color.blue.opacity(0.24) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundStyle(controller.isHistogramVisible ? .blue : .primary)
                }
                .buttonStyle(.plain)

                // Clipping Zebras toggle
                Button {
                    controller.toggleZebras()
                } label: {
                    Text("Z")
                        .font(.caption.weight(.heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            controller.isZebraEnabled ? Color.red.opacity(0.28) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundStyle(controller.isZebraEnabled ? .red : .primary)
                }
                .buttonStyle(.plain)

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
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            controller.settings.isSplitScreenEnabled ? Color.blue.opacity(0.24) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundStyle(controller.settings.isSplitScreenEnabled ? .blue : .primary)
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
                        .padding(.horizontal, 9)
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
