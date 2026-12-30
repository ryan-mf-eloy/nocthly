import Foundation
import NocthlyCore

/// What the web view needs to show a view safely: its policy, its page, and the script that stands in for the
/// frame's parent.
public enum MCPAppPage {
    /// The name of the script message handler. Each message is one JSON string for `MCPAppBridge.receive(_:)`.
    public static let messageHandlerName = "nocthlyApp"

    // MARK: Policy

    /// The `Content-Security-Policy` header for the page. Without declared domains there is no network at all.
    public static func contentSecurityPolicy(for resource: AppResource) -> String {
        let connect = origins(resource.connectDomains, schemes: ["https", "wss"])
        let assets = origins(resource.resourceDomains, schemes: ["https"])
        let extra = assets.map { " " + $0 }.joined()
        return [
            "default-src 'none'",
            "script-src 'self' 'unsafe-inline'\(extra)",
            "style-src 'self' 'unsafe-inline'\(extra)",
            "img-src 'self' data:\(extra)",
            "font-src 'self' data:\(extra)",
            "media-src 'self' data:\(extra)",
            "connect-src \(connect.isEmpty ? "'none'" : connect.joined(separator: " "))",
            "frame-src 'none'",
            "object-src 'none'",
            "base-uri 'none'",
            "form-action 'none'",
        ].joined(separator: "; ")
    }

    /// Only plain origins, so that nothing a server declares can add a directive or open the policy to everyone.
    /// `*.example.com` stands; `*` and `*.com` do not.
    static func origins(_ domains: [String], schemes: [String]) -> [String] {
        var seen: Set<String> = []
        return domains.prefix(50).compactMap { domain -> String? in
            let text = domain.trimmingCharacters(in: .whitespaces).lowercased()
            let full = text.contains("://") ? text : "https://" + text
            guard let match = full.wholeMatch(
                of: /([a-z]+):\/\/((?:\*\.)?(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)(:\d{1,5})?(?:\/[^\s;,'"]*)?/
            ), schemes.contains(String(match.1)) else { return nil }
            if match.2.hasPrefix("*."), match.2.dropFirst(2).split(separator: ".").count < 2 { return nil }
            let origin = "\(match.1)://\(match.2)\(match.3 ?? "")"
            return seen.insert(origin).inserted ? origin : nil
        }
    }

    /// The page, with its policy inside too, in case the header does not reach the web view.
    public static func html(for resource: AppResource) -> String {
        // The origins are the only variable part, and have no quotes.
        "<!DOCTYPE html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\""
            + contentSecurityPolicy(for: resource) + "\">" + resource.html
    }

    // MARK: Messages

    /// Inject at document start, in the main frame only and in the page's own world.
    ///
    /// Views talk to `window.parent` and check that answers come from it. Here the page is the main frame, whose
    /// parent is itself, so it gets a parent that posts to the app.
    public static let bootstrapScript = """
        (() => {
          const handler = window.webkit?.messageHandlers?.\(messageHandlerName);
          if (!handler) return;
          const post = handler.postMessage.bind(handler);
          const { stringify, parse } = JSON;
          const define = Object.defineProperty;
          const Message = window.MessageEvent;
          const dispatch = window.dispatchEvent.bind(window);
          const host = Object.freeze({ postMessage(message) { post(stringify(message)); } });
          define(window, "parent", { value: host });
          define(window, "\(deliveryFunction)", {
            value(text) {
              const event = new Message("message", { data: parse(text) });
              define(event, "source", { value: host });
              dispatch(event);
            }
          });
        })();
        """

    private static let deliveryFunction = "__nocthlyDeliver"

    /// The JavaScript that hands `message` to the view. Evaluate it in the page's own world.
    public static func deliveryScript(for message: JSONValue) -> String {
        "window.\(deliveryFunction)?.(\(literal(message.jsonString)));"
    }

    /// `text` as a JavaScript string. No character of it can end the string or a script element.
    static func literal(_ text: String) -> String {
        var literal = "\""
        for unit in text.utf16 {
            switch unit {
            case 0x20...0x7E where unit != 0x22 && unit != 0x5C && unit != 0x3C && unit != 0x3E && unit != 0x26:
                literal.unicodeScalars.append(Unicode.Scalar(UInt8(unit)))
            default:
                let digits = String(unit, radix: 16)
                literal += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
            }
        }
        return literal + "\""
    }
}
