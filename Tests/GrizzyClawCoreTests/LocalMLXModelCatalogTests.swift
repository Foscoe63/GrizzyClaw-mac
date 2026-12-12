import XCTest
@testable import GrizzyClawCore

final class LocalMLXModelCatalogTests: XCTestCase {
    func testCuratedModelsListNotEmpty() {
        let models = LocalMLXModelCatalog.curatedModels
        XCTAssertFalse(models.isEmpty)
        XCTAssertTrue(models.contains(where: { $0.id.contains("Ornith") }))
        XCTAssertTrue(models.contains(where: { $0.id.contains("Qwen") }))
        XCTAssertTrue(models.contains(where: { $0.id.contains("gemma") }))
    }

    func testHardwareCompatibilityCalculation() {
        // High RAM Mac (e.g. 64GB)
        let fit1 = LocalMLXModelCatalog.assessCompatibility(requiredRAMGB: 10.0, totalRAMGB: 64.0)
        XCTAssertEqual(fit1, .runsWell)

        // Moderate model on 16GB Mac (10GB required vs 12GB budget)
        let fit2 = LocalMLXModelCatalog.assessCompatibility(requiredRAMGB: 10.0, totalRAMGB: 16.0)
        XCTAssertEqual(fit2, .runsWell)

        // Large model on 16GB Mac (14GB required vs 12GB budget, < 15.2GB)
        let fit3 = LocalMLXModelCatalog.assessCompatibility(requiredRAMGB: 14.0, totalRAMGB: 16.0)
        XCTAssertEqual(fit3, .tight)

        // 70B model on 16GB Mac (40GB required)
        let fit4 = LocalMLXModelCatalog.assessCompatibility(requiredRAMGB: 40.0, totalRAMGB: 16.0)
        XCTAssertEqual(fit4, .notRecommended)
    }

    func testModelPropertiesFormatting() {
        let model = LocalMLXModel(
            id: "mlx-community/Qwen2.5-Coder-7B-Instruct-4bit",
            name: "Qwen 2.5 Coder 7B",
            description: "Coding assistant",
            sizeBytes: 4_400_000_000,
            parameterCount: "7B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            isDownloaded: true,
            estimatedRAMGB: 5.5
        )

        XCTAssertEqual(model.familyName, "Qwen")
        XCTAssertEqual(model.formattedSize, "4.1 GB")
        XCTAssertEqual(model.formattedRAM, "5.5 GB RAM")
    }

    func testOpenAIListModelsResponse() {
        let response = GrizzyClawMLXServerEngine.handleListModels()
        XCTAssertEqual(response.status, 200)
        XCTAssertTrue(response.body.contains("\"object\":\"list\""))
        XCTAssertTrue(response.body.contains("Ornith") || response.body.contains("mlx-community"))
    }

    func testOpenAIGetSingleModelResponse() {
        let response = GrizzyClawMLXServerEngine.handleGetModel(id: "mlx-community/Ornith-1.5-35B-A3B-8bit")
        XCTAssertEqual(response.status, 200)
        XCTAssertTrue(response.body.contains("Ornith"))
    }

    func testOllamaTagsAndVersionResponse() {
        let tagsResponse = GrizzyClawMLXServerEngine.handleOllamaTags()
        XCTAssertEqual(tagsResponse.status, 200)
        XCTAssertTrue(tagsResponse.body.contains("\"models\""))

        let versionResponse = GrizzyClawMLXServerEngine.handleOllamaVersion()
        XCTAssertEqual(versionResponse.status, 200)
        XCTAssertTrue(versionResponse.body.contains("\"version\""))
    }

    func testControlAPIRoutesOpenAIAndOllama() {
        let modelsReq = ControlHTTPRequest(method: "GET", path: "/v1/models")
        let modelsResp = GrizzyClawControlAPI.handle(modelsReq)
        XCTAssertEqual(modelsResp.status, 200)

        let tagsReq = ControlHTTPRequest(method: "GET", path: "/api/tags")
        let tagsResp = GrizzyClawControlAPI.handle(tagsReq)
        XCTAssertEqual(tagsResp.status, 200)

        let verReq = ControlHTTPRequest(method: "GET", path: "/api/version")
        let verResp = GrizzyClawControlAPI.handle(verReq)
        XCTAssertEqual(verResp.status, 200)
    }
}
