# App Store review checklist (GrizzyClaw Mac)

Use this before submitting `com.grizzyclaw.macos` to App Review.

## Packaging

- [ ] Archive with **App Store Connect** distribution (not Developer ID).
- [ ] Entitlements: `GrizzyClawMac.entitlements` (App Sandbox on). Debug / Direct / Sparkle builds use `GrizzyClawMac-Direct.entitlements` (no `com.apple.developer.*` keys).
- [ ] Account Holder has accepted the current Program License Agreement for team `5XKHL47YG3` (otherwise Automatic signing fails with “PLA Update available”).
- [ ] Hardened Runtime enabled (`ENABLE_HARDENED_RUNTIME`).
- [ ] Thin the binary: `scripts/appstore-thin.sh path/to/GrizzyClawMac.app`.
- [ ] Embed plugin host: Xcode run script `scripts/embed-plugin-host.sh` copies `GrizzyClawCLI` into `Contents/Helpers`.
- [ ] C++17 Metal flags via `Config/GrizzyClawMac.xcconfig` (`MTL_COMPILER_FLAGS=-std=c++17`). Archive with the `GrizzyClawMac` scheme so the pre-action can guard mlx-swift Steel-attention shaders (SwiftPM does not inherit those flags).

## Privacy nutrition + usage strings

Already in the target Info.plist keys:

- Local Network — LLM / MCP on LAN
- Microphone + Speech Recognition — voice input
- Calendars + Contacts — optional agent tools

No tracking, no third-party ads, no IDFA.

## Sandbox notes for Review

- User data lives in **Application Support/GrizzyClaw** (container), not `~/.grizzyclaw`.
- Network client + server: local gateway (`127.0.0.1`) and cloud LLM APIs.
- User-selected files for work folders / MLX models.
- Plugin `.dylib` files run in the embedded `GrizzyClawCLI` helper, not `dlopen` in the GUI.

## Demo account / review notes (paste into App Review)

GrizzyClaw is a local AI assistant. It does not require a GrizzyClaw account.

1. On first launch, complete the setup wizard (Ollama, LM Studio, or a cloud key).
2. Chat works without signing into Apple Intelligence.
3. Optional: Amazon Bedrock uses IAM keys or a Bedrock API key in Settings → LLM Providers.
4. Optional: Skill marketplace token is only needed to publish remote ratings.

If no local LLM is installed, set any OpenAI-compatible key in Settings to exercise chat.

## Rejected-in-the-past risks

- Do not mention competing Python apps in user-facing copy.
- Do not require unsigned helper tools outside the bundle for core chat.
- Keep microphone / contacts / calendar behind explicit user action (tools), not launch-time prompts.
