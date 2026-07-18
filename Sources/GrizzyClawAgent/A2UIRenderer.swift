import Foundation
import GrizzyClawCore

public enum A2UIRenderer: Sendable {
    public static func html(for json: String) -> String {
        let escaped = jsStringLiteral(from: json)
        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <style>
            * { box-sizing: border-box; }
            body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
            .a2ui-root { padding: 12px; }
            .a2ui-card {
              background: rgba(120, 120, 120, 0.14);
              border: 1px solid rgba(120, 120, 120, 0.32);
              border-radius: 10px;
              padding: 12px;
              margin-bottom: 10px;
            }
            .a2ui-title { font-weight: 600; font-size: 14px; margin-bottom: 8px; }
            .a2ui-body { font-size: 13px; opacity: 0.92; white-space: pre-wrap; word-break: break-word; }
            .a2ui-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; }
            .fallback { font-family: monospace; font-size: 11px; white-space: pre-wrap; opacity: 0.75; }
          </style>
        </head>
        <body>
          <div id="app" class="a2ui-root"></div>
          <script>
            const app = document.getElementById("app");
            try {
              const data = JSON.parse(\(escaped));
              if (Array.isArray(data)) {
                const grid = document.createElement("div");
                grid.className = "a2ui-grid";
                for (const item of data) { grid.appendChild(render(item)); }
                app.appendChild(grid);
              } else {
                app.appendChild(render(data));
              }
            } catch (e) {
              app.innerHTML = '<pre class="fallback">' + \(escaped).slice(1, -1).replace(/\\\\n/g, '\\n') + '</pre>';
            }
            function render(item) {
              const card = document.createElement("div");
              card.className = "a2ui-card";
              const title = ["title", "name", "header"].map((k) => item[k]).find(Boolean);
              const body = ["body", "content", "description", "text"].map((k) => item[k]).find(Boolean);
              if (title) { const el = document.createElement("div"); el.className = "a2ui-title"; el.textContent = title; card.appendChild(el); }
              if (body) { const el = document.createElement("div"); el.className = "a2ui-body"; el.textContent = body; card.appendChild(el); }
              if (!title && !body) { card.textContent = JSON.stringify(item); }
              return card;
            }
          </script>
        </body>
        </html>
        """
    }

    public static func fallbackHTML(for json: String) -> String {
        let escaped = htmlEscape(json)
        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="utf-8">
          <style>
            body { font-family: monospace; font-size: 12px; margin: 8px; white-space: pre-wrap; opacity: 0.8; }
          </style>
        </head>
        <body>\(escaped)</body>
        </html>
        """
    }
}

private func jsStringLiteral(from value: String) -> String {
    let escaped = value
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "\t", with: "\\t")
    return "\"\(escaped)\""
}

private func htmlEscape(_ text: String) -> String {
    text
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#39;")
}

