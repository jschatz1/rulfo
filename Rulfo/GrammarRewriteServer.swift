import Foundation
import Network

/// HTTP server for grammar rewrite requests from Chrome extension
final class GrammarRewriteServer {
    private let engine: LLMEngine
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.rulfo.server", qos: .userInitiated)
    /// Serial queue to ensure only one LLM operation runs at a time (engine is not thread-safe)
    private let llmQueue = DispatchQueue(label: "com.rulfo.llm", qos: .userInitiated)

    init(engine: LLMEngine, port: UInt16 = 7842) throws {
        self.engine = engine
        self.port = port
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true

        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)

        listener?.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                print("Server listening on port \(self?.port ?? 0)")
            case .failed(let error):
                print("Server failed: \(error)")
            default:
                break
            }
        }

        listener?.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener?.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Connection Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)

        // Accumulate data until we have the full request
        var receivedData = Data()

        func receiveMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 131072) { [weak self] data, _, isComplete, error in
                guard let self = self else {
                    connection.cancel()
                    return
                }

                if let data = data {
                    receivedData.append(data)
                }

                if error != nil {
                    connection.cancel()
                    return
                }

                // Check if we have complete headers
                if let request = String(data: receivedData, encoding: .utf8),
                   let headerEnd = request.range(of: "\r\n\r\n") {
                    // Parse Content-Length
                    let headers = String(request[..<headerEnd.lowerBound])
                    var contentLength = 0
                    for line in headers.components(separatedBy: "\r\n") {
                        if line.lowercased().hasPrefix("content-length:") {
                            let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                            contentLength = Int(value) ?? 0
                            break
                        }
                    }

                    // Check if we have the full body
                    let bodyStart = request.index(headerEnd.upperBound, offsetBy: 0)
                    let currentBodyLength = request[bodyStart...].utf8.count

                    if currentBodyLength >= contentLength {
                        // We have the full request
                        self.handleRequest(data: receivedData, connection: connection)
                        return
                    }
                }

                // Need more data
                if !isComplete {
                    receiveMore()
                } else {
                    // Connection closed, process what we have
                    self.handleRequest(data: receivedData, connection: connection)
                }
            }
        }

        receiveMore()
    }

    private func handleRequest(data: Data, connection: NWConnection) {
        guard let request = String(data: data, encoding: .utf8) else {
            sendErrorResponse(connection: connection, status: 400, message: "Invalid request")
            return
        }

        // Parse HTTP request
        let lines = request.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendErrorResponse(connection: connection, status: 400, message: "Empty request")
            return
        }

        let parts = requestLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            sendErrorResponse(connection: connection, status: 400, message: "Malformed request")
            return
        }

        let method = parts[0]
        let path = parts[1]

        // Handle CORS preflight
        if method == "OPTIONS" {
            sendCORSPreflight(connection: connection)
            return
        }

        // Route request
        switch (method, path) {
        case ("GET", "/health"):
            handleHealth(connection: connection)
        case ("GET", "/install"):
            handleInstallPage(connection: connection)
        case ("GET", "/uninstall"):
            handleUninstallPage(connection: connection)
        case ("POST", "/v1/rewrite"):
            handleRewrite(request: request, connection: connection)
        case ("POST", "/v1/lint"):
            handleLint(request: request, connection: connection)
        default:
            sendErrorResponse(connection: connection, status: 404, message: "Not found")
        }
    }

    // MARK: - Endpoints

    private func handleHealth(connection: NWConnection) {
        let response = HealthResponse(status: "ok", modelLoaded: true)
        sendJSONResponse(connection: connection, status: 200, body: response)
    }

    private func handleInstallPage(connection: NWConnection) {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Rulfo Installed</title>
            <style>
                * { margin: 0; padding: 0; box-sizing: border-box; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
                    background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
                    min-height: 100vh;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    padding: 20px;
                }
                .card {
                    background: white;
                    border-radius: 16px;
                    padding: 48px;
                    max-width: 500px;
                    text-align: center;
                    box-shadow: 0 25px 50px -12px rgba(0,0,0,0.25);
                }
                .icon { font-size: 64px; margin-bottom: 24px; }
                h1 { color: #1a1a2e; margin-bottom: 16px; font-size: 28px; }
                p { color: #4a5568; line-height: 1.6; margin-bottom: 24px; }
                .features {
                    text-align: left;
                    background: #f7fafc;
                    border-radius: 12px;
                    padding: 24px;
                    margin-bottom: 24px;
                }
                .features li {
                    color: #2d3748;
                    margin-bottom: 12px;
                    list-style: none;
                    padding-left: 28px;
                    position: relative;
                }
                .features li::before {
                    content: "✓";
                    position: absolute;
                    left: 0;
                    color: #48bb78;
                    font-weight: bold;
                }
                .note {
                    font-size: 14px;
                    color: #718096;
                    background: #edf2f7;
                    padding: 12px 16px;
                    border-radius: 8px;
                }
            </style>
        </head>
        <body>
            <div class="card">
                <div class="icon">🎉</div>
                <h1>Rulfo is Ready!</h1>
                <p>Your local AI writing assistant is now connected to your browser.</p>
                <ul class="features">
                    <li>Grammar and spelling corrections</li>
                    <li>AI-powered style improvements</li>
                    <li>100% private — runs locally on your Mac</li>
                    <li>Works on any text field</li>
                </ul>
                <p class="note">Make sure the Rulfo app is running to enable AI features.</p>
            </div>
        </body>
        </html>
        """
        sendHTMLResponse(connection: connection, html: html)
    }

    private func handleUninstallPage(connection: NWConnection) {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Rulfo Uninstalled</title>
            <style>
                * { margin: 0; padding: 0; box-sizing: border-box; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
                    background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%);
                    min-height: 100vh;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    padding: 20px;
                }
                .card {
                    background: white;
                    border-radius: 16px;
                    padding: 48px;
                    max-width: 500px;
                    text-align: center;
                    box-shadow: 0 25px 50px -12px rgba(0,0,0,0.25);
                }
                .icon { font-size: 64px; margin-bottom: 24px; }
                h1 { color: #1a1a2e; margin-bottom: 16px; font-size: 28px; }
                p { color: #4a5568; line-height: 1.6; margin-bottom: 24px; }
                .note {
                    font-size: 14px;
                    color: #718096;
                    background: #edf2f7;
                    padding: 12px 16px;
                    border-radius: 8px;
                }
            </style>
        </head>
        <body>
            <div class="card">
                <div class="icon">👋</div>
                <h1>Thanks for trying Rulfo</h1>
                <p>The browser extension has been removed. We hope to see you again!</p>
                <p class="note">You can reinstall anytime from the Chrome Web Store.</p>
            </div>
        </body>
        </html>
        """
        sendHTMLResponse(connection: connection, html: html)
    }

    private func handleRewrite(request: String, connection: NWConnection) {
        // Extract JSON body from HTTP request
        guard let bodyStart = request.range(of: "\r\n\r\n") else {
            sendErrorResponse(connection: connection, status: 400, message: "No body")
            return
        }

        let bodyString = String(request[bodyStart.upperBound...])
        guard let bodyData = bodyString.data(using: .utf8) else {
            sendErrorResponse(connection: connection, status: 400, message: "Invalid body encoding")
            return
        }

        // Parse request
        let decoder = JSONDecoder()
        guard let rewriteRequest = try? decoder.decode(RewriteRequest.self, from: bodyData) else {
            sendErrorResponse(connection: connection, status: 400, message: "Invalid JSON")
            return
        }

        // Lint kinds that benefit from stylistic AI rewrites
        let styleLintKinds = Set(["Readability", "Redundancy", "WordChoice", "Style", "Enhancement", "Repetition", "AI"])

        // Process rewrite - serialize LLM access via llmQueue
        let startTime = Date()

        llmQueue.async { [weak self] in
            guard let self = self else {
                connection.cancel()
                return
            }

            do {
                let replacement: String
                let lintKind = rewriteRequest.lintKind ?? ""
                let before = rewriteRequest.before ?? ""
                let after = rewriteRequest.after ?? ""

                // Use before/after context for position-aware rewrites
                if !before.isEmpty || !after.isEmpty {
                    if styleLintKinds.contains(lintKind) {
                        // Use stylistic rewrite for readability/redundancy/etc.
                        replacement = try self.engine.rewriteStyleWithContext(
                            before: before,
                            text: rewriteRequest.text,
                            after: after,
                            lintKind: lintKind,
                            maxTokens: 256,
                            temperature: 0.6
                        )
                    } else {
                        // Use grammar/spelling fix with before/after context
                        replacement = try self.engine.rewriteWithContext(
                            before: before,
                            text: rewriteRequest.text,
                            after: after,
                            lintKind: lintKind,
                            maxTokens: 64,
                            temperature: 0.2
                        )
                    }
                } else {
                    // Fallback to full text rewrite (no context)
                    replacement = try self.engine.rewrite(
                        text: rewriteRequest.text,
                        mode: .grammarFix,
                        audience: nil,
                        maxTokens: 512,
                        temperature: 0.2
                    )
                }

                let duration = Int(Date().timeIntervalSince(startTime) * 1000)

                let response = RewriteResponse(
                    suggestions: [
                        Suggestion(text: replacement, confidence: 0.95)
                    ],
                    generationTimeMs: duration
                )

                DispatchQueue.main.async {
                    ServerStatus.shared.incrementRequestCount()
                }

                self.sendJSONResponse(connection: connection, status: 200, body: response)
            } catch {
                self.sendErrorResponse(connection: connection, status: 500, message: error.localizedDescription)
            }
        }
    }

    private func handleLint(request: String, connection: NWConnection) {
        // Extract JSON body from HTTP request
        guard let bodyStart = request.range(of: "\r\n\r\n") else {
            sendErrorResponse(connection: connection, status: 400, message: "No body")
            return
        }

        let bodyString = String(request[bodyStart.upperBound...])
        guard let bodyData = bodyString.data(using: .utf8) else {
            sendErrorResponse(connection: connection, status: 400, message: "Invalid body encoding")
            return
        }

        // Parse request
        let decoder = JSONDecoder()
        let lintRequest: LintRequest
        do {
            lintRequest = try decoder.decode(LintRequest.self, from: bodyData)
        } catch {
            print("JSON parse error: \(error)")
            print("Body was: \(bodyString.prefix(500))")
            sendErrorResponse(connection: connection, status: 400, message: "Invalid JSON: \(error.localizedDescription)")
            return
        }

        // Skip very short text
        guard lintRequest.text.count >= 20 else {
            sendJSONResponse(connection: connection, status: 200, body: LintResponse(lints: [], generationTimeMs: 0))
            return
        }

        let startTime = Date()

        // Serialize LLM access via llmQueue to prevent concurrent engine access
        llmQueue.async { [weak self] in
            guard let self = self else {
                connection.cancel()
                return
            }

            do {
                // Smaller maxTokens since we're linting paragraphs now, not full documents
                let jsonResult = try self.engine.lint(text: lintRequest.text, maxTokens: 256, temperature: 0.3)

                // Parse the JSON result from LLM
                var lints: [AILint] = []
                if let jsonData = jsonResult.data(using: .utf8) {
                    // Try to parse as JSON array
                    if let parsed = try? JSONDecoder().decode([AILint].self, from: jsonData) {
                        // Filter: must have text field (we use it to find position)
                        lints = parsed.filter { lint in
                            lint.text != nil && !lint.text!.isEmpty
                        }
                    }
                }

                let duration = Int(Date().timeIntervalSince(startTime) * 1000)

                let response = LintResponse(lints: lints, generationTimeMs: duration)
                self.sendJSONResponse(connection: connection, status: 200, body: response)
            } catch {
                self.sendErrorResponse(connection: connection, status: 500, message: error.localizedDescription)
            }
        }
    }

    // MARK: - Response Helpers

    private func sendJSONResponse<T: Encodable>(connection: NWConnection, status: Int, body: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted

        guard let jsonData = try? encoder.encode(body),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            sendErrorResponse(connection: connection, status: 500, message: "JSON encoding failed")
            return
        }

        let statusText = status == 200 ? "OK" : "Error"
        let response = """
        HTTP/1.1 \(status) \(statusText)\r
        Content-Type: application/json\r
        Content-Length: \(jsonData.count)\r
        Access-Control-Allow-Origin: *\r
        Access-Control-Allow-Methods: GET, POST, OPTIONS\r
        Access-Control-Allow-Headers: Content-Type\r
        Connection: close\r
        \r
        \(jsonString)
        """

        sendAndClose(connection: connection, response: response)
    }

    private func sendErrorResponse(connection: NWConnection, status: Int, message: String) {
        let errorBody = ErrorResponse(error: message)
        sendJSONResponse(connection: connection, status: status, body: errorBody)
    }

    private func sendCORSPreflight(connection: NWConnection) {
        let response = """
        HTTP/1.1 204 No Content\r
        Access-Control-Allow-Origin: *\r
        Access-Control-Allow-Methods: GET, POST, OPTIONS\r
        Access-Control-Allow-Headers: Content-Type\r
        Access-Control-Max-Age: 86400\r
        Connection: close\r
        \r

        """

        sendAndClose(connection: connection, response: response)
    }

    private func sendHTMLResponse(connection: NWConnection, html: String) {
        let htmlData = html.data(using: .utf8)!
        let response = """
        HTTP/1.1 200 OK\r
        Content-Type: text/html; charset=utf-8\r
        Content-Length: \(htmlData.count)\r
        Connection: close\r
        \r
        \(html)
        """

        sendAndClose(connection: connection, response: response)
    }

    private func sendAndClose(connection: NWConnection, response: String) {
        let data = response.data(using: .utf8)!
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

// MARK: - Request/Response Types

struct RewriteRequest: Codable {
    let text: String        // The problematic text (e.g., "are")
    let before: String?     // Text before the error (for context)
    let after: String?      // Text after the error (for context)
    let lintKind: String?
}

struct RewriteResponse: Codable {
    let suggestions: [Suggestion]
    let generationTimeMs: Int
}

struct Suggestion: Codable {
    let text: String
    let confidence: Double
}

struct HealthResponse: Codable {
    let status: String
    let modelLoaded: Bool
}

struct ErrorResponse: Codable {
    let error: String
}

// AI Lint types
struct LintRequest: Codable {
    let text: String
    let domain: String?
}

struct LintResponse: Codable {
    let lints: [AILint]
    let generationTimeMs: Int
}

struct AILint: Codable {
    let start: Int?
    let end: Int?
    let message: String
    let kind: String
    let text: String?
    let fix: String?  // The suggested fix to apply
}
