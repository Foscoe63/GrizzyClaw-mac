# LLMStreaming protocol extraction

## Problem
`GrizzyClawMLX` depends on `GrizzyClawAgent`, which pulls in all LLM clients, tool gating, and Osaurus builtin tools. This makes MLX hard to exclude or swap.

## Proposal
Define a `LLMStreaming` protocol in `GrizzyClawCore`:

```swift
public protocol LLMStreaming: Sendable {
    func stream(
        for resolved: ResolvedChatParameters,
        conversation: [ChatMessage]
    ) async throws -> AsyncThrowingStream<String, Error>
}
```

## Migration
1. Add `LLMStreaming` to `GrizzyClawCore`
2. Make `OpenAICompatibleStreamClient`, `AnthropicStreamClient`, `LMStudioV1StreamClient`, `MLXStreamClient` conform to it
3. Move `AgentTurnExecutor.stream(for:)` dispatch into a `StreamRouter` that depends on `LLMStreaming`
4. Change `GrizzyClawMLX` target to depend on `GrizzyClawCore` only

## Benefits
- MLX can be added/removed without touching Agent
- Future providers (Groq, Fireworks) only need Core + protocol
- Easier to mock in tests
