import Foundation

@main
struct StellariumBridgeCLIMain {
    static func main() async {
        let code = await CLIRunner.run(arguments: CommandLine.arguments)
        Foundation.exit(code)
    }
}
