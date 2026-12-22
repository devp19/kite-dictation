import Foundation

@main enum Copy {
    @MainActor static func main() throws {
        _ = try Home.move(URL(filePath: CommandLine.arguments[1]), into: URL(filePath: CommandLine.arguments[2]))
    }
}
