import Foundation

enum GeminiClient {
    static func analyzePost(imageData: Data, mimeType: String, key: String, model: String) async throws -> [String: Any] {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw WieszakError("Najpierw dodaj klucz Gemini w Ustawieniach.")
        }
        var models: [String] = []
        let preferred = model.trimmingCharacters(in: .whitespacesAndNewlines)
        models.append(preferred.isEmpty ? "gemini-flash-lite-latest" : preferred)
        for fallback in ["gemini-flash-lite-latest", "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-3.5-flash-lite"] where !models.contains(fallback) {
            models.append(fallback)
        }
        let payload: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": ContentEngine.postPrompt],
                    ["inline_data": ["mime_type": mimeType, "data": imageData.base64EncodedString()]],
                ],
            ]],
            "generationConfig": ["temperature": 0.35, "responseMimeType": "application/json"],
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)

        var lastError = "Gemini nie odpowiedział."
        for modelName in models {
            guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent") else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 100)
            request.httpMethod = "POST"
            request.setValue(trimmedKey, forHTTPHeaderField: "X-Goog-Api-Key")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastError = "Brak odpowiedzi Gemini."
                    continue
                }
                if http.statusCode != 200 {
                    let snippet = String(data: data.prefix(220), encoding: .utf8) ?? ""
                    lastError = "\(modelName) HTTP \(http.statusCode): \(snippet)"
                    continue
                }
                guard let object = try? JSONSerialization.jsonObject(with: data),
                      let json = object as? [String: Any] else {
                    lastError = "\(modelName) zwrócił nieczytelny JSON."
                    continue
                }
                var text = ""
                if let candidates = json["candidates"] as? [[String: Any]] {
                    for candidate in candidates {
                        if let content = candidate["content"] as? [String: Any],
                           let parts = content["parts"] as? [[String: Any]] {
                            for part in parts { text += JSONValue.string(part["text"]) }
                        }
                    }
                }
                var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                cleaned = cleaned.replacingOccurrences(of: "^```(?:json)?\\s*", with: "", options: .regularExpression)
                cleaned = cleaned.replacingOccurrences(of: "\\s*```$", with: "", options: .regularExpression)
                cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
                if let cleanedData = cleaned.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: cleanedData) as? [String: Any] {
                    return parsed
                }
                lastError = "\(modelName) zwrócił tekst zamiast JSON: \(cleaned.prefix(180))"
            } catch {
                throw WieszakError("Błąd sieci Gemini: \(error.localizedDescription)")
            }
        }
        throw WieszakError(lastError)
    }
}
