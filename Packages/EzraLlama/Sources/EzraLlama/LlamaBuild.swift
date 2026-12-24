#if canImport(llama)
    internal import llama
#endif

/// Facts about the llama.cpp framework in this build of the app, for the test report.
public enum LlamaBuild {
    /// The release that Package.swift pins.
    public static let name = "b13368"

    #if canImport(llama)
        /// The commit that the framework itself says it was built from. If it changes, `name` has to change too.
        static var commit: String { String(cString: ggml_commit()) }
    #endif

    /// False in the Simulator, for which the framework has no code.
    public static var isAvailable: Bool {
        #if canImport(llama)
            true
        #else
            false
        #endif
    }

    /// The faster processor instructions that the framework was compiled with. A phone that has more of them gains
    /// nothing if the framework does not use them.
    public static var processorFeatures: [String] {
        #if canImport(llama)
            [
                ("NEON", ggml_cpu_has_neon()), ("FP16", ggml_cpu_has_fp16_va()),
                ("DotProd", ggml_cpu_has_dotprod()), ("I8MM", ggml_cpu_has_matmul_int8()),
                ("SME", ggml_cpu_has_sme()),
            ].filter { $0.1 != 0 }.map(\.0)
        #else
            []
        #endif
    }
}
