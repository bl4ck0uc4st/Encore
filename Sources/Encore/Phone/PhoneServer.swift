import Foundation
import Network

/// A very small web server for the phone's page. It reads one request per connection, never touches
/// a file, writes nothing down, and only listens while the person has it switched on.
final class PhoneServer: @unchecked Sendable {
    enum News: Sendable, Equatable {
        case listening(port: UInt16)
        /// There's no network yet. It starts by itself when there is one.
        case waiting
        case failed(isTaken: Bool)
    }

    typealias Answer = @Sendable (PhoneRequest) async -> PhoneResponse

    static let mostVisits = 16
    static let mostPerDevice = 12

    /// One connection, from hello to goodbye.
    private final class Visit: @unchecked Sendable {
        let connection: NWConnection
        let device: String
        var reader = PhoneRequestReader()
        var isAnswered = false

        init(_ connection: NWConnection, device: String) {
            self.connection = connection
            self.device = device
        }
    }

    /// Everything below happens on this queue, one thing at a time.
    private let queue = DispatchQueue(label: "Encore.PhoneServer", qos: .userInitiated)
    private let patience: Double
    private let answer: Answer
    private let news: @Sendable (News) -> Void
    private var listener: NWListener?
    private var door: PhoneDoor
    private var guesses = PhoneGuesses()
    private var visits: [ObjectIdentifier: Visit] = [:]

    /// `patience` is how many seconds a request may take to arrive.
    init(secret: String, names: Set<String>, patience: Double = 10, news: @escaping @Sendable (News) -> Void, answer: @escaping Answer) {
        door = PhoneDoor(secret: secret, names: names, port: 0)
        self.patience = patience
        self.news = news
        self.answer = answer
    }

    deinit { listener?.cancel() }

    // MARK: Listening

    /// Any free port when `port` is nil.
    func start(on port: UInt16?) {
        queue.async { [self] in
            guard listener == nil else { return }
            do {
                let listener = try NWListener(using: Self.parameters, on: port.flatMap(NWEndpoint.Port.init(rawValue:)) ?? .any)
                self.listener = listener
                listener.stateUpdateHandler = { [weak self] state in self?.changed(state) }
                listener.newConnectionHandler = { [weak self] connection in self?.receive(connection) }
                listener.start(queue: queue)
            } catch {
                news(.failed(isTaken: Self.isTaken(error)))
            }
        }
    }

    func stop() {
        queue.async { [self] in
            listener?.stateUpdateHandler = nil
            listener?.newConnectionHandler = nil
            listener?.cancel()
            listener = nil
            Array(visits.values).forEach(end)
        }
    }

    /// Takes effect with the very next request.
    func update(secret: String, names: Set<String>) {
        queue.async { [self] in
            door.secret = secret
            door.names = names
        }
    }

    private static var parameters: NWParameters {
        let parameters = NWParameters.tcp
        // Only the older kind of address, which stays inside a home network. The newer kind can often
        // be reached from the whole internet.
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        // Without this the same port stays blocked for a minute after a restart.
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = false
        return parameters
    }

    private static func isTaken(_ error: Error) -> Bool {
        guard case .posix(let code)? = error as? NWError else { return false }
        return code == .EADDRINUSE || code == .EACCES
    }

    private func changed(_ state: NWListener.State) {
        switch state {
        case .ready:
            guard let port = listener?.port?.rawValue else { return }
            door.port = port
            news(.listening(port: port))
        case .waiting(let error):
            // Some systems report a taken port here and keep waiting for it.
            if Self.isTaken(error) { give(up: error) } else { news(.waiting) }
        case .failed(let error):
            give(up: error)
        default:
            break
        }
    }

    private func give(up error: NWError) {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        news(.failed(isTaken: Self.isTaken(error)))
    }

    // MARK: Visits

    private func receive(_ connection: NWConnection) {
        guard case .hostPort(let host, _) = connection.endpoint, PhoneNetwork.isNearby(host), visits.count < Self.mostVisits else {
            return connection.cancel()
        }
        let device = "\(host)"
        guard visits.values.filter({ $0.device == device }).count < Self.mostPerDevice else { return connection.cancel() }
        let visit = Visit(connection, device: device)
        visits[ObjectIdentifier(visit)] = visit
        connection.stateUpdateHandler = { [weak self, weak visit] state in
            guard let visit else { return }
            switch state {
            case .failed, .cancelled: self?.end(visit)
            default: break
            }
        }
        connection.start(queue: queue)
        read(visit)
        queue.asyncAfter(deadline: .now() + patience) { [weak self, weak visit] in
            if let visit, !visit.isAnswered { self?.end(visit) }
        }
    }

    private func read(_ visit: Visit) {
        visit.connection.receive(minimumIncompleteLength: 1, maximumLength: PhoneRequestReader.largest) { [weak self] data, _, isComplete, error in
            guard let self, !visit.isAnswered else { return }
            switch visit.reader.add(data ?? Data()) {
            case .ready(let request):
                self.serve(request, visit)
            case .malformed:
                self.turnAway(visit)
            case .tooLarge:
                // Only a phone that knows the secret hears why.
                if let head = visit.reader.head, self.door.open(for: head) != nil {
                    self.reply(.json(["message": "That's too much at once."], status: 413), visit)
                } else {
                    self.turnAway(visit)
                }
            case .more:
                if isComplete || error != nil { self.end(visit) } else { self.read(visit) }
            }
        }
    }

    private func serve(_ request: PhoneRequest, _ visit: Visit) {
        guard let path = door.open(for: request) else { return turnAway(visit) }
        guesses.welcomed(visit.device)
        visit.isAnswered = true
        var inner = request
        inner.path = path
        let question = inner, answer = answer
        Task { [weak self] in
            let response = await answer(question)
            self?.queue.async { self?.reply(response, visit) }
        }
        // An answer that never comes must not keep the place forever.
        queue.asyncAfter(deadline: .now() + 30) { [weak self, weak visit] in
            if let visit { self?.end(visit) }
        }
    }

    private func turnAway(_ visit: Visit) {
        visit.isAnswered = true
        let delay = guesses.missed(by: visit.device, at: ProcessInfo.processInfo.systemUptime)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.reply(.nothing, visit) }
    }

    private func reply(_ response: PhoneResponse, _ visit: Visit) {
        visit.isAnswered = true
        guard visits[ObjectIdentifier(visit)] != nil else { return }
        visit.connection.send(content: response.bytes, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self, visit] error in
            guard error == nil else { self?.end(visit); return }
            self?.linger(visit)
            self?.queue.asyncAfter(deadline: .now() + 2) { [weak self, weak visit] in
                if let visit { self?.end(visit) }
            }
        })
    }

    /// Waits for the phone to hang up first. Closing while something is still on its way would throw
    /// away the answer too.
    private func linger(_ visit: Visit) {
        visit.connection.receive(minimumIncompleteLength: 1, maximumLength: PhoneRequestReader.largest) { [weak self] _, _, isComplete, error in
            if isComplete || error != nil { self?.end(visit) } else { self?.linger(visit) }
        }
    }

    private func end(_ visit: Visit) {
        guard visits.removeValue(forKey: ObjectIdentifier(visit)) != nil else { return }
        visit.isAnswered = true
        visit.connection.stateUpdateHandler = nil
        visit.connection.cancel()
    }
}
