import Darwin
import Foundation

/// Child-process ABI for user `.dylib` plugins (never `dlopen`'d in the GUI process).
///
/// Expected C exports:
/// `const char* grizzyclaw_plugin_invoke(const char* tool, const char* arguments_json);`
/// optional `void grizzyclaw_plugin_free(char* ptr);`
public enum PluginDylibHost {
    public enum HostError: Error, LocalizedError, Equatable {
        case hostNotFound
        case dylibMissing(String)
        case symbolMissing(String)
        case invokeFailed(String)
        case invalidJSON

        public var errorDescription: String? {
            switch self {
            case .hostNotFound:
                return "Plugin host not found. The app should embed GrizzyClawCLI in Contents/Helpers; or set GRIZZY_PLUGIN_HOST."
            case .dylibMissing(let p):
                return "Plugin dylib not found: \(p)"
            case .symbolMissing(let s):
                return "Plugin is missing C export \(s)."
            case .invokeFailed(let m):
                return m
            case .invalidJSON:
                return "Plugin arguments must be JSON."
            }
        }
    }

    public static func pluginHostExecutable() -> URL? {
        if let env = ProcessInfo.processInfo.environment["GRIZZY_PLUGIN_HOST"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty,
           FileManager.default.isExecutableFile(atPath: env)
        {
            return URL(fileURLWithPath: env)
        }
        var dirs: [URL] = []
        let bundle = Bundle.main.bundleURL
        dirs.append(bundle.appendingPathComponent("Contents/Helpers", isDirectory: true))
        dirs.append(bundle.appendingPathComponent("Contents/MacOS", isDirectory: true))
        dirs.append(bundle.appendingPathComponent("Contents/Resources", isDirectory: true))
        dirs.append(GrizzyClawPaths.userDataDirectory.appendingPathComponent("Helpers", isDirectory: true))
        if let exe = Bundle.main.executableURL {
            dirs.append(exe.deletingLastPathComponent())
            dirs.append(exe.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("MacOS"))
        }
        if let arg0 = CommandLine.arguments.first {
            dirs.append(URL(fileURLWithPath: arg0).deletingLastPathComponent())
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        dirs.append(cwd.appendingPathComponent(".build/debug"))
        dirs.append(cwd.appendingPathComponent(".build/release"))
        dirs.append(cwd.appendingPathComponent("Build/Products/Debug"))
        dirs.append(cwd.appendingPathComponent("Build/Products/Release"))
        let names = ["GrizzyClawCLI", "grizzyclaw"]
        for dir in dirs {
            for name in names {
                let url = dir.appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: url.path) {
                    return url
                }
            }
        }
        return nil
    }

    /// `dlopen` in the **current** process — only for `GrizzyClawCLI plugin-host`.
    public static func invokeInProcess(dylibPath: String, tool: String, argumentsJSON: String) throws -> String {
        guard FileManager.default.fileExists(atPath: dylibPath) else {
            throw HostError.dylibMissing(dylibPath)
        }
        guard let handle = dlopen(dylibPath, RTLD_NOW | RTLD_LOCAL) else {
            let err = String(cString: dlerror())
            throw HostError.invokeFailed(err.isEmpty ? "dlopen failed" : err)
        }
        defer { dlclose(handle) }

        typealias Invoke = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafePointer<CChar>?
        typealias FreeFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

        let invokeSym = dlsym(handle, "grizzyclaw_plugin_invoke") ?? dlsym(handle, "plugin_invoke")
        guard let invokeSym else {
            throw HostError.symbolMissing("grizzyclaw_plugin_invoke")
        }
        let invoke = unsafeBitCast(invokeSym, to: Invoke.self)
        let freeSym = dlsym(handle, "grizzyclaw_plugin_free")
        let freeFn: FreeFn? = freeSym.map { unsafeBitCast($0, to: FreeFn.self) }

        let resultPtr = tool.withCString { toolPtr in
            argumentsJSON.withCString { jsonPtr in
                invoke(toolPtr, jsonPtr)
            }
        }
        guard let resultPtr else {
            throw HostError.invokeFailed("Plugin returned null.")
        }
        let text = String(cString: resultPtr)
        if let freeFn, let mutable = UnsafeMutablePointer(mutating: resultPtr) {
            freeFn(mutable)
        }
        return text
    }

    public static func invokeViaHost(
        dylib: URL,
        tool: String,
        argumentsJSON: String,
        timeoutSeconds: TimeInterval = 20,
        host: URL? = nil
    ) throws -> PluginSandboxResult {
        guard let host = host ?? pluginHostExecutable() else {
            throw HostError.hostNotFound
        }
        return try PluginSandbox.runCLI(
            executable: host,
            arguments: ["plugin-host", dylib.path, tool],
            stdin: argumentsJSON,
            timeoutSeconds: timeoutSeconds
        )
    }
}
