import Foundation
import GroveCore
import GroveReader

@main enum CLI {
    static func emit<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(value))
        print()
    }
    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            switch args.first {
            case "sample": try emit(["folder": Sample.create().path])
            case "doctor": try emit(["binary": CommandLine.arguments[0], "os": ProcessInfo.processInfo.operatingSystemVersionString])
            case "scan", "apply", "history", "undo":
                guard args.count >= 2 else { throw GroveError("Supply a folder path. See --help.") }
                let root = URL(fileURLWithPath: args[1])
                switch args[0] {
                case "scan":
                    let model: LocalModel
                    switch Array(args.dropFirst(2)) {
                    case [], ["--dry-run"]: model = .builtin
                    case ["--kev"]: model = .kev
                    case ["--qwen"]: model = .ollama
                    default: throw GroveError("Unknown scan option.")
                    }
                    try emit(await Reader.scan(root, model: model))
                case "apply":
                    guard args.count == 3 else { throw GroveError("Supply the reviewed JSON plan as a file.") }
                    let files = try JSONDecoder().decode([Proposal].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
                    try Library.apply(files.filter { $0.shelf != .review }, in: root)
                    try emit(Library.history(root))
                default:
                    guard args.count == 2 else { throw GroveError("Unexpected argument. See --help.") }
                    if args[0] == "undo" { try Library.undo(root) }
                    try emit(Library.history(root))
                }
            case nil, "--help", "-h":
                print("""
                grove sample | doctor
                grove scan FOLDER [--dry-run|--kev|--qwen] > /tmp/plan.json
                grove apply FOLDER /tmp/plan.json
                grove history FOLDER
                grove undo FOLDER
                Scan previews changes. Edit the plan before applying. Needs review entries are skipped.
                """)
            default: throw GroveError("Unknown command. See --help.")
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
