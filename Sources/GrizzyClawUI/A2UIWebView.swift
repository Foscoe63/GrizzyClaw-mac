import Foundation
import GrizzyClawAgent
import SwiftUI
import WebKit

public struct A2UIWebView: NSViewRepresentable {
    public let json: String
    public let themeIsDark: Bool

    public init(json: String, themeIsDark: Bool = false) {
        self.json = json
        self.themeIsDark = themeIsDark
    }

    public func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(A2UIRenderer.html(for: json), baseURL: nil)
        return webView
    }

    public func updateNSView(_ nsView: WKWebView, context: Context) {
        nsView.loadHTMLString(A2UIRenderer.html(for: json), baseURL: nil)
    }
}
