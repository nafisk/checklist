// Compile shared sources once. Each suite still runs in a fresh process.
@main
enum CoreTests {
    @MainActor static func main() async throws {
        switch CommandLine.arguments.dropFirst().first {
        case "store": try StoreTests.run()
        case "repository": try RepositoryTests.run()
        case "setup": try await StorageUITests.run()
        case "proposal": try await ProposalTests.run()
        default: fatalError("Expected store, repository, setup or proposal")
        }
    }
}
