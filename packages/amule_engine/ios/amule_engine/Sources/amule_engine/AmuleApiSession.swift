import Foundation

/// amuleapi's third client on iOS, after Dart's: the one the runner uses to
/// take the engine off the networks and put it back («Ferma», «Avvia», Wi-Fi
/// only), since on iOS the engine cannot be stopped (docs/plans/ios.md, C3).
/// A token of its own, on the loopback; called from the runner's serial queue
/// only, and blocking it, which is what keeps the steps in order.
///
/// After a refused login it gives up until the app restarts: amuleapi's
/// limiter blocks the address after 5 failures in 60 s, and the address is
/// the loopback Dart logs in from too (as `AmuleApiSession.kt` does).
final class AmuleApiSession {
    private let origin: String
    private let password: String
    private var token: String?
    private var refused = false
    private let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    init(host: String, apiPort: Int, password: String) {
        origin = "http://\(host):\(apiPort)"
        self.password = password
    }

    struct Reply {
        let status: Int
        let json: Any?

        var succeeded: Bool { (200..<300).contains(status) }
    }

    /// amuleapi refused the password: nothing more is asked of it in this
    /// launch.
    var loginRefused: Bool { refused }

    /// True once amuleapi answers and reaches amuled, within [timeout].
    func waitUntilReady(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let reply = exchange("GET", "/api/v1/health", body: nil, token: nil),
                (reply.json as? [String: Any])?["ec_connected"] as? Bool == true
            {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// A protected call: one new login on a 401, then nothing.
    @discardableResult
    func call(_ method: String, _ path: String, body: [String: Any]? = nil) -> Reply? {
        guard let used = token ?? login() else { return nil }
        guard let reply = exchange(method, path, body: body, token: used) else { return nil }
        if reply.status != 401 { return reply }
        token = nil
        guard let fresh = login() else { return nil }
        return exchange(method, path, body: body, token: fresh)
    }

    private func login() -> String? {
        if refused { return nil }
        guard
            let reply = exchange(
                "POST", "/api/v1/auth/login?include_token=true", body: ["password": password], token: nil)
        else { return nil }
        if reply.status == 401 || reply.status == 403 {
            refused = true
            engineLog.error("amuleapi refused the plugin's login: no more attempts until the next launch")
            return nil
        }
        token = (reply.json as? [String: Any])?["token"] as? String
        return token
    }

    private func exchange(_ method: String, _ path: String, body: [String: Any]?, token: String?) -> Reply? {
        guard let url = URL(string: origin + path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let done = DispatchSemaphore(value: 0)
        var result: Reply?
        let task = urlSession.dataTask(with: request) { data, response, error in
            if let response = response as? HTTPURLResponse {
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                result = Reply(status: response.statusCode, json: json)
            } else if let error {
                engineLog.debug("amuleapi \(method, privacy: .public) \(path, privacy: .public): \(error.localizedDescription)")
            }
            done.signal()
        }
        task.resume()
        done.wait()
        return result
    }
}
