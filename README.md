# Rulfo

A local-first grammar checker and writing assistant powered by llama.cpp. Named after [Juan Rulfo](https://en.wikipedia.org/wiki/Juan_Rulfo), the Mexican author.

Rulfo runs entirely on your Mac using Apple Silicon's Metal GPU acceleration. No data leaves your device.

## Based on Harper

This project is built on top of [Harper](https://github.com/elijah-potter/harper), an open-source grammar checker created by Elijah Potter. Harper provides the fast, rule-based grammar checking engine that powers the Chrome extension's instant feedback. Rulfo extends Harper with local AI capabilities for more nuanced suggestions and text rewriting.

## Features

- **Local AI** - All processing happens on-device using llama.cpp with Metal
- **macOS App** - Native SwiftUI app for text rewriting
- **Chrome Extension** - Real-time grammar checking in any text field
- **Privacy First** - No network calls, no telemetry, no cloud

## Components

### Rulfo macOS App (`/Rulfo`)

A SwiftUI app that provides text rewriting capabilities:
- Concise, clearer, friendly, formal, simplify, expand modes
- Powered by Qwen2.5-7B-Instruct (Q4_K_M quantization)

### Chrome Extension (`/harper`)

A browser extension for real-time grammar checking, based on Harper's Chrome plugin:
- Integrates with Harper for rule-based grammar checking
- AI-powered suggestions via the Rulfo backend
- Works in any text field (Gmail, Docs, Twitter, etc.)

## Requirements

- macOS 14+ (Sonoma)
- Apple Silicon (M1/M2/M3)
- ~8GB RAM recommended
- ~5GB disk space for model files

## Setup

### 1. Build llama.cpp

```bash
./scripts/setup-llama.sh
```

### 2. Download the model

Download Qwen2.5-7B-Instruct Q4_K_M and place in `~/Library/Application Support/Rulfo/`:
```
qwen2.5-7b-instruct-q4_k_m-00001-of-00002.gguf
qwen2.5-7b-instruct-q4_k_m-00002-of-00002.gguf
```

### 3. Build the macOS app

```bash
xcodegen generate
xcodebuild -scheme Rulfo -configuration Release build
```

### 4. Build the Chrome extension

```bash
cd harper
pnpm install
pnpm build
```

Then load the extension from `harper/packages/chrome-plugin/build/` in Chrome.

## Architecture

```
┌─────────────────────────────────────────────────────┐
│  Chrome Extension                                   │
│    ↓ WebSocket                                      │
│  Rulfo macOS App                                    │
│    ↓ calls                                          │
│  LLMEngine.rewrite(text:mode:)                      │
│    ↓ tokenize → decode → sample → detokenize        │
│  llama.cpp (libllama.a + Metal)                     │
│    ↓ loads                                          │
│  GGUF model file                                    │
└─────────────────────────────────────────────────────┘
```

## License

Apache 2.0 - See [LICENSE](LICENSE)

Harper is also licensed under Apache 2.0. See [harper/LICENSE](harper/LICENSE) for details.
