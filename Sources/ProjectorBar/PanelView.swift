import AppKit
import Combine
import PJLink
import ServiceManagement
import SwiftUI

// View state lives in ObservableObjects rather than @State: in recent SDKs @State
// is a macro whose plugin comes only with full Xcode, not the command line tools.
@MainActor
private final class PanelState: ObservableObject {
    @Published var confirmingOff = false
    @Published var showingSettings = false
}

struct PanelView: View {
    @ObservedObject var model: ProjectorModel
    @StateObject private var state = PanelState()

    private var power: Power? { model.status?.power }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let message = model.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            powerButtons
            if power == .on { quickSettings }
            if let problems = model.status?.problems, !problems.isEmpty {
                Label(problems.joined(separator: ", "), systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            Divider()
            if state.showingSettings {
                SettingsView(model: model) { state.showingSettings = false }
                Divider()
            }
            footer
        }
        .padding(14)
        .frame(width: 280)
        .onAppear { if model.host.isEmpty { state.showingSettings = true } }
    }

    private var header: some View {
        HStack {
            Text("Projector").font(.headline)
            Spacer()
            if power == .warming || power == .cooling || model.isSending {
                ProgressView().controlSize(.small)
            }
            Text(model.statusText).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var powerButtons: some View {
        if state.confirmingOff && power == .on {
            VStack(alignment: .leading, spacing: 8) {
                Text("Turn off the projector?")
                HStack {
                    Button { state.confirmingOff = false } label: {
                        Text("Cancel").frame(maxWidth: .infinity)
                    }
                    Button(role: .destructive) {
                        state.confirmingOff = false
                        model.setPower(false)
                    } label: {
                        Text("Turn Off").frame(maxWidth: .infinity)
                    }
                }
                .controlSize(.large)
            }
        } else {
            HStack {
                Button { model.setPower(true) } label: {
                    Text("Turn On").frame(maxWidth: .infinity)
                }
                .disabled(power != .off || model.isSending)
                Button { state.confirmingOff = true } label: {
                    Text("Turn Off").frame(maxWidth: .infinity)
                }
                .disabled(power != .on || model.isSending)
            }
            .controlSize(.large)
        }
    }

    @ViewBuilder private var quickSettings: some View {
        if let blanked = model.status?.blanked {
            Toggle("Blank screen", isOn: Binding(get: { blanked }, set: { model.setBlanked($0) }))
                .toggleStyle(.switch)
                .disabled(model.isSending)
        }
        if !model.inputs.isEmpty {
            Picker("Input", selection: Binding(
                get: { model.status?.input ?? "" },
                set: { model.setInput($0) }
            )) {
                if !model.inputs.contains(where: { $0.id == model.status?.input }) {
                    Text("Unknown").tag(model.status?.input ?? "")
                }
                ForEach(model.inputs) { Text($0.name).tag($0.id) }
            }
            .disabled(model.isSending)
        }
    }

    private var footer: some View {
        HStack {
            Button(state.showingSettings ? "Hide Settings" : "Settings") { state.showingSettings.toggle() }
            Spacer()
            if let hours = model.status?.lampHours {
                Text("Lamp \(hours) h").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .buttonStyle(.borderless)
    }
}

@MainActor
private final class SettingsForm: ObservableObject {
    @Published var host: String
    @Published var password: String
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var loginError: String?

    init(host: String, password: String) {
        self.host = host
        self.password = password
    }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct SettingsView: View {
    let model: ProjectorModel
    let done: () -> Void
    @StateObject private var form: SettingsForm

    init(model: ProjectorModel, done: @escaping () -> Void) {
        self.model = model
        self.done = done
        _form = StateObject(wrappedValue: SettingsForm(host: model.host, password: model.savedPassword))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("IP address", text: $form.host)
            SecureField("PJLink password (if it has one)", text: $form.password)
            Toggle("Open at login", isOn: Binding(
                get: { form.opensAtLogin },
                set: { form.setOpensAtLogin($0) }
            ))
            if let loginError = form.loginError {
                Text(loginError).font(.caption).foregroundStyle(.secondary)
            }
            Button("Save") {
                model.saveSettings(host: form.host, password: form.password)
                done()
            }
            .keyboardShortcut(.defaultAction)
        }
        .textFieldStyle(.roundedBorder)
    }
}
