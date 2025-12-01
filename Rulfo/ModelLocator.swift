import Foundation

/// Handles locating and setting up the GGUF model file
enum ModelLocator {
    /// Model base name and parts (Q4_K_M is split into 2 files)
    static let modelBaseName = "qwen2.5-7b-instruct-q4_k_m"
    static let modelParts = [
        "qwen2.5-7b-instruct-q4_k_m-00001-of-00002.gguf",
        "qwen2.5-7b-instruct-q4_k_m-00002-of-00002.gguf"
    ]
    /// llama.cpp loads from the first part
    static let primaryModelFile = "qwen2.5-7b-instruct-q4_k_m-00001-of-00002.gguf"

    /// Returns the URL to the model file, copying from bundle if needed
    /// For split GGUF files, returns path to first part (llama.cpp finds the rest)
    static func modelURL() -> URL {
        let appSupport = applicationSupportDirectory()
        let destinationURL = appSupport.appendingPathComponent(primaryModelFile)

        // If model already exists in app support, use it
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            return destinationURL
        }

        // Try to copy all parts from bundle
        copyModelPartsFromBundle(to: appSupport)

        // Check if bundled model exists (fallback to bundle path)
        if let bundledURL = Bundle.main.url(
            forResource: "qwen2.5-7b-instruct-q4_k_m-00001-of-00002",
            withExtension: "gguf"
        ) {
            return bundledURL
        }

        // Return expected location (will fail gracefully in LLMEngine if missing)
        return destinationURL
    }

    /// Copy all model parts from bundle to Application Support
    private static func copyModelPartsFromBundle(to directory: URL) {
        let fm = FileManager.default

        for part in modelParts {
            let fileName = (part as NSString).deletingPathExtension
            let destination = directory.appendingPathComponent(part)

            guard !fm.fileExists(atPath: destination.path) else { continue }

            if let bundledURL = Bundle.main.url(forResource: fileName, withExtension: "gguf") {
                try? fm.copyItem(at: bundledURL, to: destination)
            }
        }
    }

    /// Returns the Application Support directory for the app
    static func applicationSupportDirectory() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appFolder = appSupport.appendingPathComponent("Rulfo", isDirectory: true)

        if !fm.fileExists(atPath: appFolder.path) {
            try? fm.createDirectory(at: appFolder, withIntermediateDirectories: true)
        }

        return appFolder
    }

    /// Check if all model parts are available
    static func isModelAvailable() -> Bool {
        let appSupport = applicationSupportDirectory()
        let fm = FileManager.default

        // Check app support directory
        let allPartsInAppSupport = modelParts.allSatisfy { part in
            fm.fileExists(atPath: appSupport.appendingPathComponent(part).path)
        }
        if allPartsInAppSupport { return true }

        // Check bundle
        let allPartsInBundle = modelParts.allSatisfy { part in
            let fileName = (part as NSString).deletingPathExtension
            return Bundle.main.url(forResource: fileName, withExtension: "gguf") != nil
        }
        return allPartsInBundle
    }

    /// Returns the expected total size of all model parts in bytes
    static var expectedModelSize: Int64 {
        // Q4_K_M 7B: 3.99 GB + 690 MB ≈ 4.68 GB
        return 4_680_000_000
    }
}
