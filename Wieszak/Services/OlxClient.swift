import Foundation
import WebKit
import UIKit

/// OLX (Cloudflare) przepuszcza tylko prawdziwą przeglądarkę, więc zapytania do
/// API wykonujemy wewnątrz ukrytego WKWebView załadowanego z `olx.pl` — tak samo,
/// jak robi to frontend OLX (to samo origin, te same ciasteczka i TLS).
///
/// Uwaga: używamy zwykłego `evaluateJavaScript` + `WKScriptMessageHandler` zamiast
/// `callAsyncJavaScript`, żeby nie ciągnąć Swift-overlay WebKit (`libswiftWebKit.dylib`),
/// którego brakuje w symulatorze iOS 18.5 (błąd WebKit 293831).
@MainActor
final class OlxWebFetcher: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = OlxWebFetcher()

    private var webView: WKWebView?
    private var ready = false
    private var isLoading = false
    private var waiters: [(Result<Void, Error>) -> Void] = []
    private var pending: [String: CheckedContinuation<String, Error>] = [:]

    private func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let text = String(data: data, encoding: .utf8), text.count >= 2 else {
            return "\"\""
        }
        return String(text.dropFirst().dropLast())
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.add(self, name: "olxFetch")
        config.userContentController = controller
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        view.navigationDelegate = self
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
           let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
            view.frame = CGRect(x: -3000, y: -3000, width: 390, height: 844)
            view.isHidden = false
            window.addSubview(view)
        }
        return view
    }

    private func ensureReady() async throws {
        if ready, webView != nil { return }
        if webView == nil { webView = makeWebView() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            waiters.append { result in
                switch result {
                case .success: continuation.resume()
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
            if !isLoading {
                isLoading = true
                ready = false
                guard let url = URL(string: "https://www.olx.pl/") else {
                    failAll(WieszakError("OLX: zły adres.", kind: "network"))
                    return
                }
                webView?.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30))
            }
        }
    }

    private func failAll(_ error: Error) {
        isLoading = false
        ready = false
        let queued = waiters
        waiters.removeAll()
        queued.forEach { $0(.failure(error)) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        ready = true
        let queued = waiters
        waiters.removeAll()
        for completion in queued {
            let outcome: Result<Void, Error> = .success(())
            completion(outcome)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        failAll(WieszakError("OLX: błąd wczytywania strony (\(error.localizedDescription)).", kind: "network"))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        failAll(WieszakError("OLX: błąd wczytywania strony (\(error.localizedDescription)).", kind: "network"))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        self.webView?.removeFromSuperview()
        self.webView = nil
        failAll(WieszakError("OLX: proces przeglądarki został zamknięty.", kind: "network"))
    }

    // MARK: - JS bridge

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "olxFetch", let jsonString = message.body as? String,
              let data = jsonString.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let requestId = object["id"] as? String else { return }
        Task { @MainActor [weak self] in
            self?.finishFetch(requestId, result: .success(jsonString))
        }
    }

    private func finishFetch(_ requestId: String, result: Result<String, Error>) {
        guard let continuation = pending.removeValue(forKey: requestId) else { return }
        continuation.resume(with: result)
    }

    private func runFetch(view: WKWebView, targetURL: String, timeout: TimeInterval) async throws -> String {
        let requestId = UUID().uuidString
        let script = """
        (function() {
          const requestId = \(jsString(requestId));
          const url = \(jsString(targetURL));
          const controller = new AbortController();
          const timer = setTimeout(() => controller.abort(), \(Int(timeout * 1000)));
          fetch(url, { method: 'GET', credentials: 'include', headers: { 'Accept': 'application/json, text/plain, */*' }, signal: controller.signal })
            .then(async (response) => {
              const text = await response.text();
              clearTimeout(timer);
              window.webkit.messageHandlers.olxFetch.postMessage(JSON.stringify({ id: requestId, status: response.status, text: text }));
            })
            .catch((error) => {
              clearTimeout(timer);
              window.webkit.messageHandlers.olxFetch.postMessage(JSON.stringify({ id: requestId, status: -1, text: String(error) }));
            });
        })();
        """
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            pending[requestId] = continuation
            view.evaluateJavaScript(script) { [weak self] _, error in
                if let error = error {
                    Task { @MainActor in
                        self?.finishFetch(requestId, result: .failure(WieszakError("OLX: błąd skryptu (\(error.localizedDescription)).", kind: "network")))
                    }
                }
            }
            Task { @MainActor [weak self] in
                let nanoseconds = UInt64((timeout + 6) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
                self?.finishFetch(requestId, result: .failure(WieszakError("OLX nie odpowiedział na czas.", kind: "network")))
            }
        }
    }

    /// Wykonuje `fetch()` w kontekście strony olx.pl i zwraca ciało odpowiedzi.
    func fetchText(_ targetURL: String, timeout: TimeInterval = 25) async throws -> String {
        for attempt in 0..<2 {
            try await ensureReady()
            guard let view = webView else {
                throw WieszakError("OLX: brak WebView.", kind: "network")
            }
            do {
                let jsonString = try await runFetch(view: view, targetURL: targetURL, timeout: timeout)
                guard let data = jsonString.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw WieszakError("OLX nie zwrócił poprawnej odpowiedzi.", kind: "changed")
                }
                let status = (object["status"] as? NSNumber)?.intValue ?? JSONValue.int(object["status"]) ?? -1
                let text = JSONValue.string(object["text"])
                if status == 200 { return text }
                if (status == 403 || status == 429 || status == -1) && attempt == 0 {
                    ready = false
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    continue
                }
                if status == 403 { throw WieszakError("OLX odmawia połączenia (403).", kind: "blocked", status: 403) }
                if status == 429 { throw WieszakError("OLX prosi o wolniejsze sprawdzanie (429).", kind: "rate_limited", status: 429) }
                if status == -1 { throw WieszakError("Błąd sieci OLX: \(text)", kind: "network") }
                throw WieszakError("OLX odpowiedział \(status): \(String(text.prefix(160)))", kind: "error", status: status)
            } catch let error as WieszakError {
                if attempt == 0 && error.kind == "network" {
                    ready = false
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    continue
                }
                throw error
            }
        }
        throw WieszakError("OLX nie odpowiedział.", kind: "network")
    }
}

// MARK: - OLX parsing and fetching

enum OlxItemParser {
    static func parseTime(_ value: Any?) -> Double? {
        let text = JSONValue.string(value)
        if text.isEmpty { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date.timeIntervalSince1970 }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date.timeIntervalSince1970 }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let date = fallback.date(from: String(text.prefix(19))) { return date.timeIntervalSince1970 }
        return nil
    }

    static func normalize(_ ad: [String: Any]) -> Item? {
        guard let rawId = ad["id"], let idInt = JSONValue.int(rawId) else { return nil }
        var price: Double? = nil
        if let params = ad["params"] as? [[String: Any]] {
            for param in params where JSONValue.string(param["key"]) == "price" {
                if let value = param["value"] as? [String: Any] {
                    price = JSONValue.double(value["value"])
                    if price == nil {
                        let label = JSONValue.string(value["label"])
                        let digits = label.replacingOccurrences(of: "[^0-9,]", with: "", options: .regularExpression)
                            .replacingOccurrences(of: ",", with: ".")
                        price = Double(digits)
                    }
                }
                break
            }
        }
        guard let finalPrice = price else { return nil }

        let location = ad["location"] as? [String: Any] ?? [:]
        var place: [String] = []
        for key in ["city", "district", "region"] {
            if let entry = location[key] as? [String: Any] {
                let name = JSONValue.string(entry["name"])
                if !name.isEmpty { place.append(name) }
            }
        }

        var photo = ""
        if let photos = ad["photos"] as? [[String: Any]], let first = photos.first {
            photo = JSONValue.string(first["link"])
                .replacingOccurrences(of: "{width}", with: "600")
                .replacingOccurrences(of: "{height}", with: "750")
        }
        let rawTitle = JSONValue.string(ad["title"])
        let title = rawTitle.isEmpty ? "Bez tytułu" : rawTitle
        let user = ad["user"] as? [String: Any] ?? [:]
        let sellerId = user["id"] != nil ? JSONValue.string(user["id"]) : ""
        let description = JSONValue.string(ad["description"])
        let listed = parseTime(ad["created_time"]) ?? parseTime(ad["last_refresh_time"])
        let itemId = String(idInt)
        return Item(
            id: Item.key("olx", itemId), platform: "olx", itemId: itemId, searchId: "",
            title: title, brand: "", size: "", condition: "", price: finalPrice,
            totalPrice: finalPrice, currency: "PLN", photo: photo,
            photos: photo.isEmpty ? [] : [photo], url: JSONValue.string(ad["url"]),
            sellerLogin: JSONValue.string(user["name"]).trimmingCharacters(in: .whitespacesAndNewlines),
            sellerId: sellerId, sellerCountry: "PL", location: place.joined(separator: ", "),
            description: description, summary: description, listedAt: listed, foundAt: 0,
            isNew: false, seen: false, hidden: false, favourite: false,
            shippingPrice: nil, shippingCurrency: "", shippingChecked: nil
        )
    }
}

struct OlxClient {
    @MainActor
    func fetch(params: [String: Any], url: String) async throws -> [Item] {
        let defaults = OlxParser.parseSearchURL(url)
        var query = JSONValue.string(params["query"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { query = defaults.query }

        var minimum = JSONValue.double(params["min_price"])
        if minimum == nil || minimum == 0 { minimum = defaults.minPrice }
        var maximum = JSONValue.double(params["max_price"])
        if maximum == nil || maximum == 0 { maximum = defaults.maxPrice }

        let required = JSONValue.string(params["required_keyword"]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let excludes: [String]
        if let list = params["exclude_keywords"] as? [String] {
            excludes = list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        } else {
            excludes = []
        }

        guard var components = URLComponents(string: OlxParser.api) else {
            throw WieszakError("Zły adres OLX.", kind: "invalid")
        }
        var queryItems = [
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "sort_by", value: "created_at:desc"),
        ]
        if !query.isEmpty { queryItems.append(URLQueryItem(name: "query", value: query)) }
        components.queryItems = queryItems
        guard let targetURL = components.url else {
            throw WieszakError("Nie udało się zbudować zapytania OLX.", kind: "invalid")
        }

        let text = try await OlxWebFetcher.shared.fetchText(targetURL.absoluteString)
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let payload = object as? [String: Any] else {
            throw WieszakError("OLX nie zwrócił JSON.", kind: "changed")
        }
        let ads = payload["data"] as? [[String: Any]] ?? []
        var items: [Item] = []
        for ad in ads {
            guard var offer = OlxItemParser.normalize(ad) else { continue }
            let price = offer.price ?? 0
            if let minimum = minimum, minimum > 0, price < minimum { continue }
            if let maximum = maximum, maximum > 0, price > maximum { continue }
            let haystack = (offer.title + " " + offer.description).lowercased()
            if !required.isEmpty && !haystack.contains(required) { continue }
            if excludes.contains(where: { haystack.contains($0) }) { continue }
            offer.sellerCountry = "PL"
            items.append(offer)
        }
        return items
    }
}
