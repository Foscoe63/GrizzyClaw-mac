import XCTest
import GrizzyClawCore

final class SwarmRuntimeTests: XCTestCase {
    func testMentionSlugsIgnoresEmailsAndDedupes() {
        let text = "Ask @code_assistant then @research_assistant, and again @code_assistant. Ignore me@example.com."
        XCTAssertEqual(
            SwarmMentionParser.mentionSlugs(in: text),
            ["code_assistant", "research_assistant"]
        )
    }

    func testPromptForMentionPrefersContainingLine() {
        let text = """
        Intro
        @code_assistant please fix the crash in ChatPane.
        Thanks
        """
        let prompt = SwarmMentionParser.promptForMention(slug: "code_assistant", fullText: text)
        XCTAssertTrue(prompt.contains("fix the crash"))
        XCTAssertFalse(prompt.contains("Intro"))
    }

    func testSpawnFailureMessages() {
        XCTAssertTrue(SwarmSpawnFailure.disabled.message.contains("disabled"))
        XCTAssertTrue(SwarmSpawnFailure.maxDepth(limit: 2).message.contains("2"))
    }

    func testConsensusPromptIncludesSpecialists() {
        let prompt = SwarmConsensus.synthesisPrompt(
            userQuery: "Ship the release",
            specialistReplies: [
                (slug: "code_assistant", reply: "Tests pass."),
                (slug: "research_assistant", reply: "Changelog looks good."),
            ]
        )
        XCTAssertTrue(prompt.contains("Ship the release"))
        XCTAssertTrue(prompt.contains("@code_assistant"))
        XCTAssertTrue(prompt.contains("Tests pass."))
        XCTAssertTrue(prompt.contains("@research_assistant"))
    }

    func testTrySpawnRejectsEmptyPromptAndWorkspace() async {
        let emptyPrompt = await GrizzyClawSubagentRegistry.shared.trySpawn(
            workspaceId: "ws-test",
            prompt: "   "
        )
        guard case .failure(.emptyPrompt) = emptyPrompt else {
            XCTFail("expected emptyPrompt, got \(emptyPrompt)")
            return
        }
        let emptyWorkspace = await GrizzyClawSubagentRegistry.shared.trySpawn(
            workspaceId: "  ",
            prompt: "do work"
        )
        guard case .failure(.emptyWorkspace) = emptyWorkspace else {
            XCTFail("expected emptyWorkspace, got \(emptyWorkspace)")
            return
        }
    }
}
