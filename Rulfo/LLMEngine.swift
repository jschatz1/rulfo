import Foundation

/// Thin Swift wrapper around llama.cpp for local LLM inference
final class LLMEngine {
    struct Config {
        let modelPath: String
        var nCtx: UInt32 = 4096
        var nThreads: Int32 = max(1, Int32(ProcessInfo.processInfo.activeProcessorCount) - 1)
        var useMetal: Bool = true
    }

    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private let config: Config

    enum LLMError: LocalizedError {
        case modelLoadFailed(String)
        case contextCreationFailed
        case tokenizationFailed
        case generationFailed(String)

        var errorDescription: String? {
            switch self {
            case .modelLoadFailed(let path):
                return "Failed to load model at: \(path)"
            case .contextCreationFailed:
                return "Failed to create llama context"
            case .tokenizationFailed:
                return "Failed to tokenize input"
            case .generationFailed(let reason):
                return "Generation failed: \(reason)"
            }
        }
    }

    init(config: Config) throws {
        self.config = config

        // Initialize llama backend (once per process, but safe to call multiple times)
        llama_backend_init()

        // Load model
        var modelParams = llama_model_default_params()
        modelParams.use_mmap = true
        modelParams.use_mlock = false

        guard let loadedModel = llama_model_load_from_file(config.modelPath, modelParams) else {
            throw LLMError.modelLoadFailed(config.modelPath)
        }
        self.model = loadedModel
        self.vocab = llama_model_get_vocab(loadedModel)

        // Create context
        var ctxParams = llama_context_default_params()
        ctxParams.n_ctx = config.nCtx
        ctxParams.n_threads = config.nThreads
        ctxParams.n_threads_batch = config.nThreads
        ctxParams.offload_kqv = config.useMetal

        guard let context = llama_init_from_model(loadedModel, ctxParams) else {
            llama_model_free(loadedModel)
            throw LLMError.contextCreationFailed
        }
        self.ctx = context
    }

    deinit {
        if let ctx = ctx {
            llama_free(ctx)
        }
        if let model = model {
            llama_model_free(model)
        }
    }

    // MARK: - Public API

    /// Rewrite text according to the specified mode
    func rewrite(
        text: String,
        mode: RewriteMode,
        audience: String? = nil,
        maxTokens: Int32 = 512,
        temperature: Float = 0.3
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.build(mode: mode, audience: audience, text: text)
        return try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
    }

    /// Fix a specific span error within context, returning ONLY the replacement
    func rewriteSpan(
        context: String,
        errorText: String,
        spanStart: Int,
        spanEnd: Int,
        maxTokens: Int32 = 64,
        temperature: Float = 0.2
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.buildSpanFixPrompt(
            context: context,
            errorText: errorText,
            spanStart: spanStart,
            spanEnd: spanEnd
        )
        return try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
    }

    /// Improve a stylistic issue (wordy sentences, redundancy, etc.), returning the improved text
    func rewriteStyle(
        context: String,
        problemText: String,
        spanStart: Int,
        spanEnd: Int,
        lintKind: String,
        maxTokens: Int32 = 256,
        temperature: Float = 0.4
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.buildStylePrompt(
            context: context,
            problemText: problemText,
            spanStart: spanStart,
            spanEnd: spanEnd,
            lintKind: lintKind
        )
        return try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
    }

    /// Fix grammar/spelling with before/after context
    func rewriteWithContext(
        before: String,
        text: String,
        after: String,
        lintKind: String,
        maxTokens: Int32 = 64,
        temperature: Float = 0.2
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.buildContextPrompt(
            before: before,
            text: text,
            after: after,
            lintKind: lintKind
        )
        return try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
    }

    /// Stylistic rewrite with before/after context
    func rewriteStyleWithContext(
        before: String,
        text: String,
        after: String,
        lintKind: String,
        maxTokens: Int32 = 256,
        temperature: Float = 0.6
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.buildStyleContextPrompt(
            before: before,
            text: text,
            after: after,
            lintKind: lintKind
        )
        return try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
    }

    /// AI-powered linting - find issues that rule-based systems miss
    func lint(
        text: String,
        maxTokens: Int32 = 512,
        temperature: Float = 0.3
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        let prompt = PromptBuilder.buildLintPrompt(text: text)
        let result = try generate(prompt: prompt, maxTokens: maxTokens, temperature: temperature)
        // The prompt starts with "[" so we need to prepend it back
        return "[" + result
    }

    /// Internal generation logic
    private func generate(
        prompt: String,
        maxTokens: Int32,
        temperature: Float
    ) throws -> String {
        guard model != nil, let ctx = ctx, let vocab = vocab else {
            throw LLMError.generationFailed("Engine not initialized")
        }

        // Tokenize the prompt
        let tokens = try tokenize(prompt)

        // Clear memory for fresh generation
        let memory = llama_get_memory(ctx)
        llama_memory_clear(memory, true)

        // Create and evaluate prompt batch
        var batch = llama_batch_init(Int32(tokens.count), 0, 1)
        defer { llama_batch_free(batch) }

        for (i, token) in tokens.enumerated() {
            batch.token[i] = token
            batch.pos[i] = Int32(i)
            batch.n_seq_id[i] = 1
            batch.seq_id[i]![0] = 0
            batch.logits[i] = (i == tokens.count - 1) ? 1 : 0
        }
        batch.n_tokens = Int32(tokens.count)

        if llama_decode(ctx, batch) != 0 {
            throw LLMError.generationFailed("Failed to evaluate prompt")
        }

        // Create sampler chain
        let sparams = llama_sampler_chain_default_params()
        guard let sampler = llama_sampler_chain_init(sparams) else {
            throw LLMError.generationFailed("Failed to create sampler")
        }
        defer { llama_sampler_free(sampler) }

        // Add sampling stages: top_k -> top_p -> temp -> dist
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.95, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))

        // Generate tokens
        var outputTokens: [llama_token] = []
        let eosToken = llama_vocab_eos(vocab)
        var nCur = Int32(tokens.count)

        for _ in 0..<maxTokens {
            // Sample next token using the sampler chain
            let newToken = llama_sampler_sample(sampler, ctx, -1)

            // Check for end of generation
            if newToken == eosToken || llama_vocab_is_eog(vocab, newToken) {
                break
            }

            // Accept the token
            llama_sampler_accept(sampler, newToken)
            outputTokens.append(newToken)

            // Prepare next batch with just the new token
            batch.token[0] = newToken
            batch.pos[0] = nCur
            batch.n_seq_id[0] = 1
            batch.seq_id[0]![0] = 0
            batch.logits[0] = 1
            batch.n_tokens = 1

            nCur += 1

            if llama_decode(ctx, batch) != 0 {
                throw LLMError.generationFailed("Failed during generation")
            }
        }

        // Detokenize output
        let output = detokenize(outputTokens)
        return PostProcess.clean(output)
    }

    // MARK: - Private Helpers

    private func tokenize(_ text: String) throws -> [llama_token] {
        guard let vocab = vocab else {
            throw LLMError.tokenizationFailed
        }

        let maxTokens = Int32(text.utf8.count) + 128
        var tokens = [llama_token](repeating: 0, count: Int(maxTokens))

        let nTokens = llama_tokenize(
            vocab,
            text,
            Int32(text.utf8.count),
            &tokens,
            maxTokens,
            true,  // add_special (BOS)
            true   // parse_special
        )

        guard nTokens > 0 else {
            throw LLMError.tokenizationFailed
        }

        return Array(tokens.prefix(Int(nTokens)))
    }

    private func detokenize(_ tokens: [llama_token]) -> String {
        guard let vocab = vocab else { return "" }

        var result = ""
        var buffer = [CChar](repeating: 0, count: 256)

        for token in tokens {
            let nChars = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
            if nChars > 0 {
                buffer[Int(nChars)] = 0
                if let str = String(cString: buffer, encoding: .utf8) {
                    result += str
                }
            }
        }

        return result
    }
}

// MARK: - Rewrite Modes

enum RewriteMode: String, CaseIterable {
    case concise
    case clearer
    case friendly
    case formal
    case simplify
    case expand
    case grammarFix  // For Harper integration

    var instruction: String {
        switch self {
        case .concise:
            return "Reduce length by ~20% while keeping meaning."
        case .clearer:
            return "Shorter sentences, concrete verbs, neutral tone."
        case .friendly:
            return "Warmer tone with light contractions; no emojis."
        case .formal:
            return "No contractions; neutral, professional tone."
        case .simplify:
            return "Aim for ~8th-grade reading level; keep key terms."
        case .expand:
            return "Improve logical flow; add transitions ONLY, no new facts."
        case .grammarFix:
            return "Fix the grammar or spelling issue. Make minimal changes. Keep the original style."
        }
    }
}

// MARK: - Prompt Builder

enum PromptBuilder {
    private static let systemPrompt = """
        You are a careful copy editor. Improve writing quality WITHOUT changing factual meaning.
        Do NOT invent information. Keep names, numbers, citations, and URLs intact.
        Preserve Markdown and inline code. Prefer precise verbs and plain language.
        """

    private static let grammarSystemPrompt = """
        You are a grammar correction assistant. Fix only the specific grammar or spelling issue.
        Make minimal changes - preserve the author's voice and style.
        Output ONLY the corrected text with no explanations.
        """

    static func build(mode: RewriteMode, audience: String?, text: String) -> String {
        // Use specialized prompt for grammar fixes
        if mode == .grammarFix {
            return buildGrammarPrompt(text: text)
        }

        let aud = audience ?? "general"
        return """
        <|im_start|>system
        \(systemPrompt)<|im_end|>
        <|im_start|>user
        Task: \(mode.rawValue)
        Audience: \(aud)
        Constraints: No new facts. Keep technical terms. Preserve Markdown/links.

        Rewrite the text between <input> tags. Output ONLY the rewritten text.

        <input>
        \(text)
        </input><|im_end|>
        <|im_start|>assistant
        """
    }

    static func buildGrammarPrompt(text: String, issueType: String? = nil) -> String {
        let issueHint = issueType.map { "Issue type: \($0)\n" } ?? ""
        return """
        <|im_start|>system
        \(grammarSystemPrompt)<|im_end|>
        <|im_start|>user
        \(issueHint)Fix this text:
        \(text)<|im_end|>
        <|im_start|>assistant
        """
    }

    /// Build a prompt for fixing a specific error within context
    /// Returns ONLY the replacement for the marked error, not the full text
    static func buildSpanFixPrompt(context: String, errorText: String, spanStart: Int, spanEnd: Int) -> String {
        // Mark the error in context with brackets
        let before = String(context.prefix(spanStart))
        let after = String(context.suffix(context.count - spanEnd))
        let markedText = "\(before)[[\(errorText)]]\(after)"

        return """
        <|im_start|>system
        You are a grammar correction assistant. You will be given text with an error marked in [[double brackets]].
        Output ONLY the corrected word or phrase that should replace the bracketed error.
        Do NOT output the full sentence. Do NOT add punctuation unless the error itself needs it.
        Do NOT include the brackets in your output.<|im_end|>
        <|im_start|>user
        Fix the error marked in [[brackets]]:
        \(markedText)<|im_end|>
        <|im_start|>assistant
        """
    }

    /// Build a prompt for AI-powered linting - finding issues in text
    static func buildLintPrompt(text: String) -> String {
        return """
        <|im_start|>system
        You are an expert editor ensuring perfect, formal English. Find issues and output JSON.
        Look for: run-on sentences, wordiness, redundancy, unclear phrasing.
        Do NOT flag spelling or basic grammar - another system handles those.

        JSON format: {"text":"exact words","fix":"improved","message":"Issue","kind":"Type"}

        CRITICAL RULES:
        - "text" = EXACT problematic phrase from input
        - "fix" = grammatically perfect correction
        - Fixes must be proper written English (no informal starts like "Cause", use "Because")
        - For run-ons: prefer semicolons, or split into proper sentences
        - Never start a sentence with informal conjunctions (cause, plus, so, and, but)
        - If the text is already correct: []

        Examples:
        {"text":"I went to the store I bought milk","fix":"I went to the store; I bought milk","message":"Run-on sentence","kind":"RunOn"}
        {"text":"today cause I","fix":"today because I","message":"Informal conjunction","kind":"Style"}
        {"text":"in order to","fix":"to","message":"Wordy phrase","kind":"Redundancy"}<|im_end|>
        <|im_start|>user
        \(text)<|im_end|>
        <|im_start|>assistant
        [
        """
    }

    /// Build a prompt for stylistic improvements (wordy sentences, redundancy, etc.)
    /// Returns a rewritten version of the marked text
    static func buildStylePrompt(context: String, problemText: String, spanStart: Int, spanEnd: Int, lintKind: String) -> String {
        let before = String(context.prefix(spanStart))
        let after = String(context.suffix(context.count - spanEnd))
        let markedText = "\(before)[[\(problemText)]]\(after)"

        let instruction: String
        switch lintKind {
        case "Readability":
            instruction = "Make it clearer. Use simpler words."
        case "Redundancy":
            instruction = "Remove the redundancy. Be concise."
        case "WordChoice":
            instruction = "Use a better word."
        case "Style":
            instruction = "Improve the style."
        case "Enhancement":
            instruction = "Make it clearer and more effective."
        case "Repetition":
            instruction = "Avoid the repetition."
        case "AI":
            instruction = "Improve this phrase. Make it clearer and more concise."
        default:
            instruction = "Improve it."
        }

        return """
        <|im_start|>system
        You are a text editor. Your task is to REPLACE the text inside [[double brackets]] with an improved version.

        CRITICAL RULES:
        1. Output ONLY the replacement for the bracketed text
        2. Do NOT output the surrounding context
        3. Do NOT include the brackets in your output
        4. Keep roughly the same length - don't expand into a full rewrite

        Examples:
        Input: "I went [[to the store for the purpose of buying]] milk"
        Output: to buy

        Input: "She said [[that she was going to be able to]] help"
        Output: she could<|im_end|>
        <|im_start|>user
        \(instruction)
        Replace ONLY what's in [[brackets]]:
        \(markedText)<|im_end|>
        <|im_start|>assistant
        """
    }

    /// Build a prompt for grammar/spelling fixes using before/after context
    /// The LLM can see where the text is positioned (start of sentence, document, etc.)
    static func buildContextPrompt(before: String, text: String, after: String, lintKind: String) -> String {
        // Indicate if this is at the start of document/sentence
        let positionHint: String
        if before.isEmpty {
            positionHint = " This is at the START of the document."
        } else if before.hasSuffix(". ") || before.hasSuffix(".\n") || before.hasSuffix("! ") || before.hasSuffix("? ") {
            positionHint = " This is at the start of a sentence."
        } else {
            positionHint = ""
        }

        return """
        <|im_start|>system
        Fix the \(lintKind) error in [[brackets]]. Output ONLY the replacement word/phrase.\(positionHint)<|im_end|>
        <|im_start|>user
        \(before)[[\(text)]]\(after)<|im_end|>
        <|im_start|>assistant
        """
    }

    /// Build a prompt for stylistic improvements using before/after context
    static func buildStyleContextPrompt(before: String, text: String, after: String, lintKind: String) -> String {
        let instruction: String
        switch lintKind {
        case "Readability":
            instruction = "Make clearer."
        case "Redundancy":
            instruction = "Remove redundancy."
        case "WordChoice":
            instruction = "Better word."
        case "Repetition":
            instruction = "Avoid repetition."
        default:
            instruction = "Improve."
        }

        // Indicate if this is at the start of document/sentence
        let positionHint: String
        if before.isEmpty {
            positionHint = " Start of document."
        } else if before.hasSuffix(". ") || before.hasSuffix(".\n") || before.hasSuffix("! ") || before.hasSuffix("? ") {
            positionHint = " Start of sentence."
        } else {
            positionHint = ""
        }

        return """
        <|im_start|>system
        \(instruction) Replace [[brackets]] text. Output ONLY replacement.\(positionHint)<|im_end|>
        <|im_start|>user
        \(before)[[\(text)]]\(after)<|im_end|>
        <|im_start|>assistant
        """
    }
}

// MARK: - Post Processing

enum PostProcess {
    static func clean(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove common model artifacts
        let artifacts = ["<|end|>", "<|eot_id|>", "</s>", "<|im_end|>", "<|im_start|>"]
        for artifact in artifacts {
            result = result.replacingOccurrences(of: artifact, with: "")
        }

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
