import Foundation

#if DEBUG
/// Debug builds only: `--mirror-typing-logs` copies the App Group's `TypingLogs/` day files and
/// the keyboard's probe log into `Library/Caches/TypingLogsMirror/` at launch. `devicectl device
/// copy from --domain-type appGroupDataContainer` may read only the container's `Library`, so
/// this is how a Mac pulls the logs off a development iPhone without the share sheet.
nonisolated enum TypingLogDeviceMirror {
    static let launchArgument = "--mirror-typing-logs"
    static let folderName = "TypingLogsMirror"

    static func applyLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard arguments.contains(launchArgument) else { return }
        mirror()
    }

    @discardableResult
    static func mirror(
        container: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)
    ) -> [URL] {
        guard let container else { return [] }
        let manager = FileManager.default
        let destination = container
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
        try? manager.removeItem(at: destination)
        try? manager.createDirectory(at: destination, withIntermediateDirectories: true)
        var sources: [URL] = []
        let logs = container.appendingPathComponent(TypingLogStore.folderName, isDirectory: true)
        if let names = try? manager.contentsOfDirectory(atPath: logs.path) {
            sources += names.sorted().map { logs.appendingPathComponent($0) }
        }
        sources.append(container.appendingPathComponent(TypingLogStore.diagnosticLogFileName))
        var copied: [URL] = []
        for source in sources where manager.fileExists(atPath: source.path) {
            let target = destination.appendingPathComponent(source.lastPathComponent)
            if (try? manager.copyItem(at: source, to: target)) != nil { copied.append(target) }
        }
        return copied
    }
}
#endif
