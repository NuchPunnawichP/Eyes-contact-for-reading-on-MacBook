import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color.accentColor.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    permissionCard
                    trackingCard
                    statusCard
                    controls
                }
                .padding(28)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.applicationDidBecomeActive()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Reading Guide", systemImage: "eye.circle.fill")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Follow your reading across Preview and Chrome. Processing stays on this Mac.")
                .foregroundStyle(.secondary)
        }
    }

    private var permissionCard: some View {
        GroupBox("Required permissions") {
            VStack(spacing: 12) {
                permissionRow(
                    title: "Accessibility",
                    detail: "Reads text positions from Preview and Chrome",
                    granted: model.accessibilityGranted,
                    action: model.requestAccessibility
                )
                Divider()
                permissionRow(
                    title: "Camera",
                    detail: "Estimates gaze while you read",
                    granted: model.cameraGranted,
                    action: model.requestCamera
                )
                Divider()
                permissionRow(
                    title: "Screen Recording",
                    detail: "Used only when an app does not expose readable text",
                    granted: model.screenRecordingGranted,
                    action: model.requestScreenRecording
                )
            }
            .padding(.top, 6)
        }
    }

    private var trackingCard: some View {
        GroupBox("Tracking") {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Input", selection: $model.trackingMode) {
                    ForEach(TrackingMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if model.trackingMode == .eyes {
                    HStack {
                        Label(model.eyeTracker.status.label, systemImage: model.eyeTracker.status == .tracking ? "eye.fill" : "eye.slash")
                        Spacer()
                        Button(model.isCalibrating ? "Calibrating…" : "Calibrate with glasses on") {
                            model.beginCalibration()
                        }
                        .disabled(!model.cameraGranted || model.eyeTracker.status == .starting || model.isCalibrating)
                    }
                } else {
                    Text("Mouse preview treats the pointer as your gaze. Use it to test highlighting before camera calibration.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Reading dwell time")
                    Slider(value: $model.dwellDuration, in: 0.25...1.2, step: 0.05)
                    Text("\(model.dwellDuration, specifier: "%.2f") s")
                        .monospacedDigit()
                        .frame(width: 52)
                }
            }
            .padding(.top, 6)
        }
    }

    private var statusCard: some View {
        GroupBox("Live status") {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                statusRow("Source", model.snapshot.sourceName)
                statusRow("Text detection", model.textDetectionMode.rawValue)
                statusRow("Visible words", "\(model.snapshot.words.count)")
                statusRow("Words highlighted", "\(model.progress.readWordIDs.count)")
                statusRow("Message", model.statusMessage)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        }
    }

    private var controls: some View {
        HStack {
            Button {
                model.toggleTracking()
            } label: {
                Label(model.isRunning ? "Stop tracking" : "Start tracking", systemImage: model.isRunning ? "stop.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button("Reset progress") {
                model.progress.reset(for: model.snapshot.sourceID)
            }
            .controlSize(.large)
        }
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(granted ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Allow", action: action)
            }
        }
    }

    private func statusRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).lineLimit(2)
        }
    }
}
