import XCTest
@testable import GrizzyClawCore

final class AllowedDirectoriesPolicyTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        try super.tearDownWithError()
    }

    func testStandardizePath() {
        let path = "  ~/Documents/test/../test/file.txt  "
        let std = AllowedDirectoriesPolicy.standardizePath(path)
        XCTAssertFalse(std.contains(".."))
        XCTAssertFalse(std.hasPrefix("~"))
        XCTAssertTrue(std.hasSuffix("/Documents/test/file.txt"))
    }

    func testIsPathAllowedWithinAllowedDirectory() {
        let allowed = [tempDir.path]
        let fileInAllowed = tempDir.appendingPathComponent("nested/file.txt").path
        XCTAssertTrue(AllowedDirectoriesPolicy.isPathAllowed(fileInAllowed, allowedDirectories: allowed))
        XCTAssertTrue(AllowedDirectoriesPolicy.isPathAllowed(tempDir.path, allowedDirectories: allowed))

        let outside = "/private/var/root/secret.txt"
        XCTAssertFalse(AllowedDirectoriesPolicy.isPathAllowed(outside, allowedDirectories: allowed))
    }

    func testIsPathAllowedPrefixCollisionPrevention() {
        // e.g. /tmp/abc should not allow /tmp/abcdef
        let allowed = ["/tmp/abc"]
        XCTAssertTrue(AllowedDirectoriesPolicy.isPathAllowed("/tmp/abc/sub/file.txt", allowedDirectories: allowed))
        XCTAssertTrue(AllowedDirectoriesPolicy.isPathAllowed("/tmp/abc", allowedDirectories: allowed))
        XCTAssertFalse(AllowedDirectoriesPolicy.isPathAllowed("/tmp/abcdef/file.txt", allowedDirectories: allowed))
    }

    func testValidateAccessThrowsWhenDenied() {
        let allowed = [tempDir.path]
        let outside = "/private/etc/passwd"
        XCTAssertThrowsError(try AllowedDirectoriesPolicy.validateAccess(to: outside, allowedDirectories: allowed)) { error in
            guard let allowedErr = error as? AllowedDirectoriesPolicy.AllowedDirectoryError else {
                XCTFail("Unexpected error type: \(error)")
                return
            }
            if case .accessDenied(let p, _) = allowedErr {
                XCTAssertEqual(p, outside)
            } else {
                XCTFail("Expected accessDenied but got \(allowedErr)")
            }
        }
    }

    func testFileSystemServiceWriteAndRead() {
        let allowed = [tempDir.path]
        let filePath = tempDir.appendingPathComponent("docs/hello.txt").path

        // Write
        let writeRes = AllowedDirectoriesFileSystemService.writeFile(
            path: filePath,
            content: "Hello\nWorld\nFrom GrizzyClaw",
            config: UserConfigSnapshot(
                configPathDisplay: "",
                fileMissing: false,
                appName: "Test",
                debug: false,
                theme: "Light",
                fontFamily: "System",
                fontSize: 13,
                compactMode: false,
                defaultLlmProvider: "ollama",
                defaultModel: "test",
                maxTokens: 100,
                maxSessionMessages: 10,
                maxContextLength: 1000,
                memoryRetrievalLimit: 5,
                ollamaUrl: "",
                ollamaModel: "",
                lmstudioUrl: "",
                lmstudioUrlDefault: "",
                lmstudioV1Url: "",
                lmstudioModel: "",
                omlxUrl: "",
                omlxModel: "",
                vmlxUrl: "",
                vmlxModel: "",
                mlxModel: "",
                mlxRevision: "",
                mlxModelsDirectory: "",
                openaiModel: "",
                anthropicModel: "",
                customProviderName: "",
                customProviderUrl: "",
                customProviderModel: "",
                mcpServersFile: "",
                skillMarketplacePath: "",
                enabledSkills: [],
                allowedDirectories: allowed,
                hasOpenaiApiKey: false,
                hasAnthropicApiKey: false,
                hasOpenrouterApiKey: false,
                sessionPersistence: true,
                scheduledTaskRunTimeoutSeconds: 60,
                autoStartNativeDaemonAtLaunch: false,
                gatewayAuthToken: nil,
                privacyFilterEnabled: true,
                privacyFilterRedactBeforeCloudSend: true,
                privacyFilterFailClosed: true,
                execSafeCommandsSkipApproval: true
            )
        )
        XCTAssertEqual(writeRes["ok"] as? Bool, true)
        XCTAssertEqual(writeRes["saved"] as? Bool, true)

        // Read
        _ = AllowedDirectoriesFileSystemService.readFile(
            path: filePath,
            offset: 2,
            limit: 1,
            config: nil // will use disk/defaults, or let's pass config with allowed
        )
        // With explicit allowed in custom call:
        let configWithAllowed = UserConfigSnapshot(
            configPathDisplay: "",
            fileMissing: false,
            appName: "Test",
            debug: false,
            theme: "Light",
            fontFamily: "System",
            fontSize: 13,
            compactMode: false,
            defaultLlmProvider: "ollama",
            defaultModel: "test",
            maxTokens: 100,
            maxSessionMessages: 10,
            maxContextLength: 1000,
            memoryRetrievalLimit: 5,
            ollamaUrl: "",
            ollamaModel: "",
            lmstudioUrl: "",
            lmstudioUrlDefault: "",
            lmstudioV1Url: "",
            lmstudioModel: "",
            omlxUrl: "",
            omlxModel: "",
            vmlxUrl: "",
            vmlxModel: "",
            mlxModel: "",
            mlxRevision: "",
            mlxModelsDirectory: "",
            openaiModel: "",
            anthropicModel: "",
            customProviderName: "",
            customProviderUrl: "",
            customProviderModel: "",
            mcpServersFile: "",
            skillMarketplacePath: "",
            enabledSkills: [],
            allowedDirectories: allowed,
            hasOpenaiApiKey: false,
            hasAnthropicApiKey: false,
            hasOpenrouterApiKey: false,
            sessionPersistence: true,
            scheduledTaskRunTimeoutSeconds: 60,
            autoStartNativeDaemonAtLaunch: false,
            gatewayAuthToken: nil,
            privacyFilterEnabled: true,
            privacyFilterRedactBeforeCloudSend: true,
            privacyFilterFailClosed: true,
            execSafeCommandsSkipApproval: true
        )

        let readValid = AllowedDirectoriesFileSystemService.readFile(
            path: filePath,
            offset: 2,
            limit: 1,
            config: configWithAllowed
        )
        XCTAssertEqual(readValid["ok"] as? Bool, true)
        XCTAssertEqual(readValid["content"] as? String, "World")
        XCTAssertEqual(readValid["start_line"] as? Int, 2)
        XCTAssertEqual(readValid["lines_returned"] as? Int, 1)

        // Edit
        let editRes = AllowedDirectoriesFileSystemService.editFile(
            path: filePath,
            oldString: "World",
            newString: "Swift",
            config: configWithAllowed
        )
        XCTAssertEqual(editRes["ok"] as? Bool, true)
        XCTAssertEqual(editRes["replacements_made"] as? Int, 1)

        // List
        let listRes = AllowedDirectoriesFileSystemService.listDirectory(
            path: tempDir.appendingPathComponent("docs").path,
            config: configWithAllowed
        )
        XCTAssertEqual(listRes["ok"] as? Bool, true)
        let entries = listRes["entries"] as? [[String: Any]] ?? []
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?["name"] as? String, "hello.txt")

        // Delete
        let deleteRes = AllowedDirectoriesFileSystemService.deleteFile(
            path: filePath,
            config: configWithAllowed
        )
        XCTAssertEqual(deleteRes["ok"] as? Bool, true)
        XCTAssertEqual(deleteRes["deleted"] as? Bool, true)
    }

    func testMergeAllowPathsIntoArgs() {
        let initialArgs = ["-y", "@modelcontextprotocol/server-filesystem", "--allow", "/Users/me/Documents"]
        let newDirs = ["/Users/me/Documents", "/Volumes/Storage/Models"]
        let merged = MCPServerRuntimeStatus.mergeAllowPathsIntoArgs(args: initialArgs, allowedDirectories: newDirs)

        XCTAssertTrue(merged.contains("-y"))
        XCTAssertTrue(merged.contains("@modelcontextprotocol/server-filesystem"))
        XCTAssertEqual(merged.filter { $0 == "--allow" }.count, 2)
        XCTAssertTrue(merged.contains("/Users/me/Documents"))
        XCTAssertTrue(merged.contains("/Volumes/Storage/Models"))
    }
}
