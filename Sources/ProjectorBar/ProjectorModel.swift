import Combine
import Foundation
import PJLink

@MainActor
final class ProjectorModel: ObservableObject {
    @Published private(set) var status: ProjectorStatus?
    @Published private(set) var inputs: [ProjectorInput] = []
    @Published private(set) var message: String?
    @Published private(set) var isSending = false
    @Published private(set) var host: String

    private var password: String
    private var pending: PendingPower?
    private var pollTask: Task<Void, Never>?
    /// One conversation with the projector at a time.
    private let queue = DispatchQueue(label: "projector")

    init() {
        host = UserDefaults.standard.string(forKey: "host") ?? ""
        password = Keychain.password()
        startPolling()
    }

    var savedPassword: String { password }

    var statusText: String {
        switch status?.power {
        case .on: return status?.blanked == true ? "On, screen blanked" : "On"
        case .off: return "Off"
        case .warming: return "Warming up…"
        case .cooling: return "Cooling down…"
        case nil: return message == nil ? "Connecting…" : "Not connected"
        }
    }

    var icon: String {
        switch status?.power {
        case .on: return "videoprojector.fill"
        case .off, .warming, .cooling: return "videoprojector"
        case nil: return "exclamationmark.triangle"
        }
    }

    func setPower(_ on: Bool) {
        send { try $0.setPower(on) } onSuccess: {
            self.pending = PendingPower(on: on)
        }
    }

    func setBlanked(_ blanked: Bool) { send { try $0.setBlanked(blanked) } }

    func setInput(_ id: String) { send { try $0.setInput(id) } }

    func saveSettings(host: String, password: String) {
        self.host = host.trimmingCharacters(in: .whitespaces)
        self.password = password
        UserDefaults.standard.set(self.host, forKey: "host")
        Keychain.setPassword(password)
        status = nil
        inputs = []
        message = nil
        pending = nil
        startPolling()
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let changing = self.status?.power == .warming || self.status?.power == .cooling
                try? await Task.sleep(for: .seconds(changing ? 2 : 10))
            }
        }
    }

    private func refresh() async {
        let target = host
        do {
            var latest = try await run { try $0.status() }
            guard target == host else { return }
            if let pending { latest.power = pending.apply(to: latest.power) }
            status = latest
            message = nil
            if latest.power == .on, inputs.isEmpty {
                inputs = (try? await run { try $0.inputs() }) ?? []
            }
        } catch {
            guard target == host else { return }
            status = nil
            message = Self.describe(error)
        }
    }

    private func send(
        _ command: @escaping @Sendable (Projector) throws -> Void,
        onSuccess: @escaping @MainActor () -> Void = {}
    ) {
        guard !isSending else { return }
        isSending = true
        Task {
            do {
                try await run(command)
                onSuccess()
                isSending = false
                startPolling()
            } catch {
                isSending = false
                message = Self.describe(error)
            }
        }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable (Projector) throws -> T) async throws -> T {
        let projector = Projector(host: host, password: password)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work(projector) })
            }
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error as? PJLinkError {
        case .invalidAddress: return "Enter the projector's IP address in Settings."
        case .unreachable, .timedOut:
            return "Can't reach the projector. Check that this Mac is on the right network, and that ProjectorBar is allowed in System Settings > Privacy & Security > Local Network."
        case .notAProjector: return "That address didn't answer like a projector."
        case .wrongPassword: return "The projector didn't accept the password. Check it in Settings."
        case .unsupported: return "This projector doesn't support that."
        case .busy: return "The projector is busy. Try again in a moment."
        case .projectorFailure: return "The projector reported a fault."
        case nil: return error.localizedDescription
        }
    }
}
