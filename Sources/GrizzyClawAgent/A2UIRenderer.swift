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
            .a2ui-table { width: 100%; border-collapse: collapse; font-size: 12px; }
            .a2ui-table th, .a2ui-table td { border-bottom: 1px solid rgba(120,120,120,0.28); padding: 4px 6px; text-align: left; }
            .a2ui-list { margin: 0; padding-left: 18px; font-size: 13px; }
            .a2ui-metric { display: flex; gap: 12px; flex-wrap: wrap; }
            .a2ui-metric-item { min-width: 80px; }
            .a2ui-metric-value { font-size: 18px; font-weight: 600; }
            .a2ui-chart { display: flex; align-items: flex-end; gap: 4px; height: 80px; }
            .a2ui-bar { background: #0a7aff; min-width: 10px; border-radius: 3px 3px 0 0; }
            .a2ui-actions { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 8px; }
            .a2ui-btn { background: #0a7aff; color: white; border: none; border-radius: 8px; padding: 6px 10px; font-size: 12px; }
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
              if (!item || typeof item !== "object") { card.textContent = String(item); return card; }
              const type = String(item.type || item.kind || "card").toLowerCase();
              const title = ["title", "name", "header", "label"].map((k) => item[k]).find(Boolean);
              const body = ["body", "content", "description", "text"].map((k) => item[k]).find(Boolean);
              if (title) { const el = document.createElement("div"); el.className = "a2ui-title"; el.textContent = title; card.appendChild(el); }
              if (body) { const el = document.createElement("div"); el.className = "a2ui-body"; el.textContent = body; card.appendChild(el); }
              if (type === "table" || item.rows || item.columns) {
                const table = document.createElement("table"); table.className = "a2ui-table";
                const cols = Array.isArray(item.columns) ? item.columns : [];
                if (cols.length) {
                  const thead = document.createElement("thead"); const tr = document.createElement("tr");
                  cols.forEach((c) => { const th = document.createElement("th"); th.textContent = c; tr.appendChild(th); });
                  thead.appendChild(tr); table.appendChild(thead);
                }
                const tbody = document.createElement("tbody");
                (item.rows || []).forEach((row) => {
                  const tr = document.createElement("tr");
                  const cells = Array.isArray(row) ? row : Object.values(row || {});
                  cells.forEach((c) => { const td = document.createElement("td"); td.textContent = c; tr.appendChild(td); });
                  tbody.appendChild(tr);
                });
                table.appendChild(tbody); card.appendChild(table);
              } else if (type === "list" || Array.isArray(item.items)) {
                const ul = document.createElement("ul"); ul.className = "a2ui-list";
                (item.items || []).forEach((it) => { const li = document.createElement("li"); li.textContent = typeof it === "string" ? it : JSON.stringify(it); ul.appendChild(li); });
                card.appendChild(ul);
              } else if (type === "chart" || item.values || item.series) {
                const vals = (item.values || item.series || []).map((v) => Number(v && v.value != null ? v.value : v) || 0);
                const max = Math.max(1, ...vals);
                const chart = document.createElement("div"); chart.className = "a2ui-chart";
                vals.forEach((v) => { const bar = document.createElement("div"); bar.className = "a2ui-bar"; bar.style.height = Math.max(4, (v / max) * 80) + "px"; chart.appendChild(bar); });
                card.appendChild(chart);
              } else if (type === "metric" || item.metrics || item.value) {
                const wrap = document.createElement("div"); wrap.className = "a2ui-metric";
                const metrics = Array.isArray(item.metrics) ? item.metrics : [{ label: title || "Value", value: item.value }];
                metrics.forEach((m) => {
                  const el = document.createElement("div"); el.className = "a2ui-metric-item";
                  const lab = document.createElement("div"); lab.className = "a2ui-body"; lab.textContent = m.label || m.name || "";
                  const val = document.createElement("div"); val.className = "a2ui-metric-value"; val.textContent = m.value != null ? m.value : "";
                  el.appendChild(lab); el.appendChild(val); wrap.appendChild(el);
                });
                card.appendChild(wrap);
              } else if (type === "button" || type === "form" || type === "input" || type === "canvas") {
                const actions = item.actions || item.buttons || (item.prompt ? [{ label: item.label || item.title || "Continue", prompt: item.prompt }] : []);
                if (Array.isArray(item.fields)) {
                  item.fields.forEach((f) => {
                    const lab = document.createElement("div"); lab.className = "a2ui-body";
                    lab.textContent = (f.label || f.name || "") + (f.value ? ": " + f.value : "");
                    card.appendChild(lab);
                  });
                }
                const wrap = document.createElement("div"); wrap.className = "a2ui-actions";
                (actions || []).forEach((a) => {
                  const btn = document.createElement("button"); btn.className = "a2ui-btn";
                  btn.textContent = a.label || a.title || a.prompt || "Action";
                  wrap.appendChild(btn);
                });
                if (wrap.childNodes.length) card.appendChild(wrap);
                if (item.children || item.cards) {
                  const grid = document.createElement("div"); grid.className = "a2ui-grid";
                  (item.children || item.cards || []).forEach((child) => grid.appendChild(render(child)));
                  card.appendChild(grid);
                }
              } else if (type === "grid" || item.children || item.cards) {
                const grid = document.createElement("div"); grid.className = "a2ui-grid";
                (item.children || item.cards || []).forEach((child) => grid.appendChild(render(child)));
                card.appendChild(grid);
              } else if (!title && !body) {
                card.textContent = JSON.stringify(item);
              }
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

