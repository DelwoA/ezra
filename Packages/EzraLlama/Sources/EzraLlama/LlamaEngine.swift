import EzraInference
import Foundation

#if canImport(llama)
    internal import llama
    import os

    /// Runs a language model with llama.cpp. Nothing here may use the network or log what the model reads or writes.
    ///
    /// Loading and calculating block a thread for seconds. The actor has a queue of its own, so that it is never the
    /// main thread, and never one of the few that all other tasks share.
    public actor LlamaEngine: LanguageModelEngine {
        /// Tokens for prompt and answer together. Two minutes of speech fit about twice.
        private static let contextSize = 1_024

        private let queue = DispatchSerialQueue(label: "language-model", qos: .userInitiated)
        public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

        /// Shows the three steps in Instruments. Never attach text to them.
        private let signposter = OSSignposter(
            subsystem: Bundle.main.bundleIdentifier ?? "", category: "LanguageModel")
        private var model: Model?
        private var context: Context?

        /// Does nothing else, because the app makes an engine at each launch, on the main thread.
        public init() {}

        /// Once for the process. Compiles the Metal code, also if only the processor is used later.
        private static let library: Void = {
            // llama.cpp prints its log to the console otherwise.
            llama_log_set({ _, _, _ in }, nil)
            // Otherwise a thread that keeps Metal's memory ready wakes up 150 times a second until the app closes.
            setenv("GGML_METAL_NO_RESIDENCY", "1", 1)
            llama_backend_init()
        }()

        public func start() { _ = Self.library }

        public func load(_ file: URL, on unit: ComputeUnit) throws {
            start()
            // First, so that two models are never in memory together.
            unload()
            try Task.checkCancellation()
            model = try signposter.withIntervalSignpost("Load model") { try Model(file: file, unit: unit) }
        }

        public func prepare(threads: Int) throws {
            guard let model else { throw LanguageModelError.notPrepared }
            context = nil
            context = try Context(model: model, size: Self.contextSize, threads: threads)
        }

        public func unload() {
            context = nil
            model = nil
        }

        public func complete(_ prompt: LanguageModelPrompt) throws -> Completion {
            guard let model, let context else { throw LanguageModelError.notPrepared }
            let clock = ContinuousClock()
            let start = clock.now
            let tokens = prompt.pieces.flatMap(model.tokens(for:))
            let limit = LanguageModelPrompt.outputLimit(
                transcriptTokens: model.tokens(for: .plain(prompt.transcript)).count)
            guard tokens.count + limit <= Self.contextSize else { throw LanguageModelError.textTooLong }

            context.forget()
            var next = try signposter.withIntervalSignpost("Read prompt") {
                try context.process(tokens, at: 0)
                return context.mostLikelyToken()
            }
            let timeToFirstToken = clock.now - start

            var output: [UInt8] = []
            var count = 0
            try signposter.withIntervalSignpost("Generate") {
                while !model.isEnd(next), count < limit {
                    try Task.checkCancellation()
                    output += model.bytes(of: next)
                    try context.process([next], at: tokens.count + count)
                    count += 1
                    next = context.mostLikelyToken()
                }
            }
            return Completion(
                // Only now, because one letter can be spread over several tokens.
                text: String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                isCutOff: !model.isEnd(next), promptTokens: tokens.count, generatedTokens: count,
                timeToFirstToken: timeToFirstToken, totalTime: clock.now - start)
        }

        /// For the tests: true if the model could read a part of this text as a command.
        func containsCommand(_ piece: LanguageModelPrompt.Piece) -> Bool {
            guard let model else { return false }
            return model.tokens(for: piece).contains(where: model.isCommand)
        }
    }

    /// Owns a loaded model file, and frees it with the last reference.
    private final class Model {
        let pointer: OpaquePointer
        private let vocabulary: OpaquePointer

        init(file: URL, unit: ComputeUnit) throws {
            var parameters = llama_model_default_params()
            // The list ends with nil. An empty list keeps the graphics chip out. Without a list, llama.cpp still
            // uses it for large steps, also when no layer is meant to run there.
            var devices: [ggml_backend_dev_t?] = [nil]
            switch unit {
            case .processor:
                parameters.n_gpu_layers = 0
            case .metal:
                guard let metal = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU) else {
                    throw LanguageModelError.noMetal
                }
                devices.insert(metal, at: 0)
                // All of them.
                parameters.n_gpu_layers = -1
            }
            let loaded = devices.withUnsafeMutableBufferPointer {
                parameters.devices = $0.baseAddress
                return llama_model_load_from_file(file.path, parameters)
            }
            guard let loaded else { throw LanguageModelError.cannotLoad }
            pointer = loaded
            vocabulary = llama_model_get_vocab(loaded)
        }

        deinit { llama_model_free(pointer) }

        func tokens(for piece: LanguageModelPrompt.Piece) -> [llama_token] {
            switch piece {
            case .format(let text): tokens(for: text, readsCommands: true)
            case .plain(let text):
                // llama.cpp leaves commands such as <|im_end|> alone if it is told to, but still finds some that
                // the model file marks in another way, such as <think>. All of them start with "<", so a cut
                // after each one leaves nothing to find.
                text.split(after: "<").flatMap { tokens(for: $0, readsCommands: false) }
            }
        }

        private func tokens(for text: String, readsCommands: Bool) -> [llama_token] {
            // No token is shorter than one byte.
            var tokens = [llama_token](repeating: 0, count: text.utf8.count)
            let count = llama_tokenize(
                vocabulary, text, Int32(text.utf8.count), &tokens, Int32(tokens.count), false, readsCommands)
            return Array(tokens.prefix(Int(max(count, 0))))
        }

        func isCommand(_ token: llama_token) -> Bool {
            let marks = LLAMA_TOKEN_ATTR_CONTROL.rawValue | LLAMA_TOKEN_ATTR_USER_DEFINED.rawValue
            return llama_vocab_get_attr(vocabulary, token).rawValue & marks != 0
        }

        /// True for the token with which the model ends its answer.
        func isEnd(_ token: llama_token) -> Bool { llama_vocab_is_eog(vocabulary, token) }

        func bytes(of token: llama_token) -> [UInt8] {
            var bytes = [CChar](repeating: 0, count: 256)
            let count = llama_token_to_piece(vocabulary, token, &bytes, Int32(bytes.count), 0, false)
            return bytes.prefix(Int(max(count, 0))).map(UInt8.init(bitPattern:))
        }
    }

    /// Owns the engine's buffers, and what the model has read so far.
    private final class Context {
        /// Has to outlive the context.
        private let model: Model
        private let pointer: OpaquePointer
        private let batch: OpaquePointer
        /// Always the most likely token: the same words give the same answer each time.
        private let sampler: UnsafeMutablePointer<llama_sampler>

        init(model: Model, size: Int, threads: Int) throws {
            var parameters = llama_context_default_params()
            parameters.n_ctx = UInt32(size)
            // A prompt goes in as one.
            parameters.n_batch = UInt32(size)
            parameters.n_threads = Int32(threads)
            parameters.n_threads_batch = Int32(threads)
            guard let context = llama_init_from_model(model.pointer, parameters) else {
                throw LanguageModelError.cannotPrepare
            }
            self.model = model
            pointer = context
            batch = llama_batch_ext_init(context)
            sampler = llama_sampler_init_greedy()
        }

        deinit {
            llama_sampler_free(sampler)
            llama_batch_ext_free(batch)
            llama_free(pointer)
        }

        func forget() { llama_memory_clear(llama_get_memory(pointer), true) }

        func process(_ tokens: [llama_token], at start: Int) throws {
            llama_batch_ext_clear(batch)
            for (offset, token) in tokens.enumerated() {
                let index = llama_batch_ext_add_token(batch, 0, token)
                guard index >= 0 else { throw LanguageModelError.failed(code: Int(index)) }
                var position = llama_pos(start + offset)
                llama_batch_ext_set_pos(batch, index, &position)
                if offset == tokens.count - 1 { llama_batch_ext_set_output_logits(batch, index, true) }
            }
            let status = llama_process(pointer, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard status == 0 else {
                // iOS refuses Metal once the app has left the screen, which also stops the test.
                try Task.checkCancellation()
                throw LanguageModelError.failed(code: Int(status))
            }
        }

        func mostLikelyToken() -> llama_token { llama_sampler_sample(sampler, pointer, -1) }
    }

    extension String {
        /// Not by characters, because Swift joins some marks with the "<" after them.
        func split(after separator: Unicode.Scalar) -> [String] {
            var pieces = [""]
            for scalar in unicodeScalars {
                pieces[pieces.count - 1].unicodeScalars.append(scalar)
                if scalar == separator { pieces.append("") }
            }
            return pieces.filter { !$0.isEmpty }
        }
    }
#else
    /// In the Simulator, for which the framework has no code. See Package.swift.
    public actor LlamaEngine: LanguageModelEngine {
        public init() {}
        public func start() {}
        public func load(_ file: URL, on unit: ComputeUnit) throws { throw LanguageModelError.noEngine }
        public func prepare(threads: Int) throws { throw LanguageModelError.noEngine }
        public func complete(_ prompt: LanguageModelPrompt) throws -> Completion {
            throw LanguageModelError.noEngine
        }
        public func unload() {}
    }
#endif
