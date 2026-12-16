import Foundation
#if canImport(AppKit)
import AppKit
#endif
import CelestialCoordinates
import StellariumURI
import StellariumClient

public enum CLIExitCode: Int32 {
    case success = 0
    case usageError = 2
    case invalidCoordinate = 3
    case ambiguousCoordinate = 4
    case unsupportedFrame = 5
    case connectionError = 6
    case objectNotFound = 7
    case launchError = 8
}

struct CLIConfig {
    var host: String
    var port: Int
    var defaultFrame: ReferenceFrame = .fk5J2000
    var raUnitPolicy: UnlabeledDecimalRAPolicy = .ambiguous
    var movementMode: MovementMode = .smoothFocus
    var fovDegrees: Double?
    var label: String?
    var scheme: StellariumURIScheme = .stellarium
    var objectMode: ObjectSelectionMode = .center
    var jsonOutput: Bool = false
    var useStdin: Bool = false
    var dryRun: Bool = false
    var verifyPointing: Bool = false
    var waitForReady: Bool = false
    var passwordStdin: Bool = false
    var appPath: String = "/Applications/Stellarium.app"
    var positional: [String] = []
}

enum CLIRunner {
    static let version = "0.1.0"

    static func run(arguments: [String]) async -> Int32 {
        let args = Array(arguments.dropFirst())
        guard let subcommand = args.first else {
            printHelp()
            return CLIExitCode.usageError.rawValue
        }
        if subcommand == "--help" || subcommand == "-h" || subcommand == "help" {
            printHelp()
            return CLIExitCode.success.rawValue
        }
        if subcommand == "--version" || subcommand == "-v" || subcommand == "version" {
            print("stellarium-bridge \(version)")
            return CLIExitCode.success.rawValue
        }

        let rest = Array(args.dropFirst())
        let parsed: CLIConfig
        do {
            parsed = try parseFlags(rest)
        } catch let err as CLIUsageError {
            emitError(code: "usage_error", message: err.message, json: rest.contains("--json"))
            return CLIExitCode.usageError.rawValue
        } catch {
            emitError(code: "usage_error", message: error.localizedDescription, json: rest.contains("--json"))
            return CLIExitCode.usageError.rawValue
        }

        switch subcommand {
        case "parse":
            return runParse(config: parsed)
        case "uri":
            return runURI(config: parsed)
        case "goto":
            return await runGoto(config: parsed)
        case "object":
            return await runObject(config: parsed)
        case "status":
            return await runStatus(config: parsed)
        case "launch":
            return await runLaunch(config: parsed)
        default:
            emitError(code: "usage_error", message: "Unknown subcommand '\(subcommand)'. Run with --help.", json: parsed.jsonOutput)
            return CLIExitCode.usageError.rawValue
        }
    }

    // MARK: - Subcommands

    private static func runParse(config: CLIConfig) -> Int32 {
        guard let input = readInput(config: config) else {
            emitError(code: "usage_error", message: "Provide coordinate text as an argument or pass --stdin.", json: config.jsonOutput)
            return CLIExitCode.usageError.rawValue
        }
        let parser = CoordinateParser()
        let options = ParseOptions(
            defaultFrame: config.defaultFrame,
            unlabeledDecimalRAPolicy: config.raUnitPolicy
        )
        do {
            let outcome = try parser.parse(input, options: options)
            switch outcome {
            case let .resolved(cand):
                if config.jsonOutput {
                    let payload: [String: Any] = [
                        "status": "resolved",
                        "format": cand.format.rawValue,
                        "raDegrees": cand.coordinate.raDegrees,
                        "decDegrees": cand.coordinate.decDegrees,
                        "raHMS": cand.coordinate.formattedHMS(),
                        "decDMS": cand.coordinate.formattedDMS(),
                        "frame": cand.coordinate.frame.rawValue,
                        "frameAssumed": cand.coordinate.frameIsAssumed,
                        "raUnit": cand.raUnit.rawValue,
                        "raUnitAssumed": cand.raSourceUnitAssumed,
                        "frameEvidence": cand.frameEvidence.rawValue,
                        "warnings": cand.warnings,
                        "assumptions": cand.assumptions,
                        "uri": StellariumURISerializer().serializeGoto(coordinate: cand.coordinate, fovDegrees: config.fovDegrees, label: config.label, scheme: config.scheme)
                    ]
                    printJSON(payload)
                } else {
                    print("Format:      \(cand.format.rawValue)")
                    print("RA:          \(cand.coordinate.formattedRADecimalDegrees(fractionDigits: 8))° (\(cand.coordinate.formattedHMS()))")
                    print("Dec:         \(cand.coordinate.formattedDecDecimalDegrees(fractionDigits: 8))° (\(cand.coordinate.formattedDMS()))")
                    print("Frame:       \(cand.coordinate.frame.displayName)\(cand.coordinate.frameIsAssumed ? " (assumed)" : "")")
                    if !cand.warnings.isEmpty {
                        print("Warnings:    \(cand.warnings.joined(separator: "; "))")
                    }
                    if !cand.assumptions.isEmpty {
                        print("Assumptions: \(cand.assumptions.joined(separator: "; "))")
                    }
                }
                return CLIExitCode.success.rawValue

            case let .ambiguous(reason, candidates, diagnostics):
                if config.jsonOutput {
                    let candPayloads = candidates.map { c -> [String: Any] in
                        [
                            "label": c.label,
                            "raDegrees": c.coordinate.raDegrees,
                            "decDegrees": c.coordinate.decDegrees,
                            "raUnit": c.raUnit.rawValue,
                            "frame": c.coordinate.frame.rawValue
                        ]
                    }
                    printJSON([
                        "status": "ambiguous",
                        "reason": reason.rawValue,
                        "diagnostics": diagnostics,
                        "candidates": candPayloads
                    ])
                } else {
                    fputs("Ambiguous input (\(reason.rawValue)):\n", stderr)
                    for (idx, c) in candidates.enumerated() {
                        fputs("  [\(idx + 1)] \(c.label) -> RA \(c.coordinate.formattedRADecimalDegrees())°, Dec \(c.coordinate.formattedDecDecimalDegrees())°\n", stderr)
                    }
                }
                return CLIExitCode.ambiguousCoordinate.rawValue
            }
        } catch let err as CoordinateError {
            return handleCoordinateError(err, json: config.jsonOutput)
        } catch {
            emitError(code: "parse_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.invalidCoordinate.rawValue
        }
    }

    private static func runURI(config: CLIConfig) -> Int32 {
        guard let input = readInput(config: config) else {
            emitError(code: "usage_error", message: "Provide coordinate text as an argument or pass --stdin.", json: config.jsonOutput)
            return CLIExitCode.usageError.rawValue
        }
        let parser = CoordinateParser()
        let options = ParseOptions(
            defaultFrame: config.defaultFrame,
            unlabeledDecimalRAPolicy: config.raUnitPolicy
        )
        do {
            let outcome = try parser.parse(input, options: options)
            switch outcome {
            case let .resolved(cand):
                let transformer = FrameTransformer()
                let targetCoord: EquatorialCoordinate
                if cand.coordinate.frame == .icrs || cand.coordinate.frame == .fk5J2000 {
                    targetCoord = cand.coordinate
                } else {
                    targetCoord = try transformer.transform(cand.coordinate, to: .fk5J2000)
                }
                let uri = StellariumURISerializer().serializeGoto(
                    coordinate: targetCoord,
                    fovDegrees: config.fovDegrees,
                    label: config.label,
                    scheme: config.scheme
                )
                if config.jsonOutput {
                    printJSON(["status": "ok", "uri": uri])
                } else {
                    print(uri)
                }
                return CLIExitCode.success.rawValue
            case let .ambiguous(reason, _, diagnostics):
                emitError(code: "ambiguous_\(reason.rawValue)", message: diagnostics.joined(separator: " "), json: config.jsonOutput)
                return CLIExitCode.ambiguousCoordinate.rawValue
            }
        } catch let err as CoordinateError {
            return handleCoordinateError(err, json: config.jsonOutput)
        } catch {
            emitError(code: "uri_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.invalidCoordinate.rawValue
        }
    }

    private static func runGoto(config: CLIConfig) async -> Int32 {
        guard let input = readInput(config: config) else {
            emitError(code: "usage_error", message: "Provide coordinate text or a stellarium:// URI.", json: config.jsonOutput)
            return CLIExitCode.usageError.rawValue
        }

        let targetCoord: EquatorialCoordinate
        var targetFOV = config.fovDegrees

        if input.lowercased().hasPrefix("stellarium://") || input.lowercased().hasPrefix("stellarium-bridge://") {
            do {
                let cmd = try StellariumURIParser().parse(input)
                switch cmd {
                case let .goto(g):
                    targetCoord = g.coordinate
                    if targetFOV == nil { targetFOV = g.fovDegrees }
                default:
                    emitError(code: "usage_error", message: "URI command '\(cmd.commandName)' is not a 'goto' command.", json: config.jsonOutput)
                    return CLIExitCode.usageError.rawValue
                }
            } catch let err as StellariumURIError {
                emitError(code: err.errorCode, message: err.localizedDescription, json: config.jsonOutput)
                return CLIExitCode.invalidCoordinate.rawValue
            } catch {
                emitError(code: "uri_error", message: error.localizedDescription, json: config.jsonOutput)
                return CLIExitCode.invalidCoordinate.rawValue
            }
        } else {
            let parser = CoordinateParser()
            let options = ParseOptions(
                defaultFrame: config.defaultFrame,
                unlabeledDecimalRAPolicy: config.raUnitPolicy
            )
            do {
                switch try parser.parse(input, options: options) {
                case let .resolved(c):
                    targetCoord = c.coordinate
                case let .ambiguous(reason, _, diagnostics):
                    emitError(code: "ambiguous_\(reason.rawValue)", message: diagnostics.joined(separator: " "), json: config.jsonOutput)
                    return CLIExitCode.ambiguousCoordinate.rawValue
                }
            } catch let err as CoordinateError {
                return handleCoordinateError(err, json: config.jsonOutput)
            } catch {
                emitError(code: "parse_error", message: error.localizedDescription, json: config.jsonOutput)
                return CLIExitCode.invalidCoordinate.rawValue
            }
        }

        let j2000Coord: EquatorialCoordinate
        do {
            j2000Coord = try FrameTransformer().transform(targetCoord, to: .fk5J2000)
        } catch let err as CoordinateError {
            return handleCoordinateError(err, json: config.jsonOutput)
        } catch {
            emitError(code: "frame_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.unsupportedFrame.rawValue
        }

        if config.dryRun {
            let vec = j2000Coord.unitVector.toJSONArrayString(precision: 12)
            if config.jsonOutput {
                printJSON([
                    "status": "dry_run",
                    "endpoint": "http://\(config.host):\(config.port)",
                    "raDegrees": j2000Coord.raDegrees,
                    "decDegrees": j2000Coord.decDegrees,
                    "j2000Vector": vec,
                    "mode": config.movementMode.rawValue,
                    "fovDegrees": targetFOV as Any
                ])
            } else {
                print("[dry-run] Would navigate \(config.host):\(config.port) to J2000 RA \(j2000Coord.formattedRADecimalDegrees())°, Dec \(j2000Coord.formattedDecDecimalDegrees())° (vec=\(vec))")
            }
            return CLIExitCode.success.rawValue
        }

        do {
            let client = try makeClient(config: config)
            let navigator = StellariumNavigator(client: client)
            let res = try await navigator.navigate(
                to: j2000Coord,
                mode: config.movementMode,
                fovDegrees: targetFOV,
                verifyPointing: config.verifyPointing
            )
            if config.jsonOutput {
                printJSON([
                    "status": res.fullySucceeded ? "ok" : "partial_success",
                    "raDegrees": res.requestedJ2000.raDegrees,
                    "decDegrees": res.requestedJ2000.decDegrees,
                    "fovApplied": res.fovApplied,
                    "angularErrorArcseconds": res.angularErrorArcseconds as Any,
                    "partialError": res.partialError?.localizedDescription as Any
                ])
            } else {
                print("Centered Stellarium at J2000 \(res.requestedJ2000.formattedSexagesimalPair())")
                if let errArcsec = res.angularErrorArcseconds {
                    print(String(format: "Verified pointing error: %.3f arcsec", errArcsec))
                }
                if let partial = res.partialError {
                    fputs("Warning (partial completion): \(partial.localizedDescription)\n", stderr)
                }
            }
            return res.fullySucceeded ? CLIExitCode.success.rawValue : CLIExitCode.connectionError.rawValue
        } catch let err as StellariumClientError {
            emitError(code: "client_error", message: err.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.connectionError.rawValue
        } catch {
            emitError(code: "client_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.connectionError.rawValue
        }
    }

    private static func runObject(config: CLIConfig) async -> Int32 {
        guard let name = readInput(config: config) else {
            emitError(code: "usage_error", message: "Provide an object name.", json: config.jsonOutput)
            return CLIExitCode.usageError.rawValue
        }
        if config.dryRun {
            if config.jsonOutput {
                printJSON(["status": "dry_run", "object": name, "mode": config.objectMode.rawValue])
            } else {
                print("[dry-run] Would focus object '\(name)' (mode=\(config.objectMode.rawValue)) on \(config.host):\(config.port)")
            }
            return CLIExitCode.success.rawValue
        }
        do {
            let client = try makeClient(config: config)
            try await client.focusObject(name: name, mode: config.objectMode)
            if let fov = config.fovDegrees {
                try await client.setFOV(degrees: fov)
            }
            if config.jsonOutput {
                printJSON(["status": "ok", "object": name, "mode": config.objectMode.rawValue])
            } else {
                print("Focused object '\(name)' (\(config.objectMode.rawValue)).")
            }
            return CLIExitCode.success.rawValue
        } catch let err as StellariumClientError {
            if case .objectNotFound = err {
                emitError(code: "object_not_found", message: err.localizedDescription, json: config.jsonOutput)
                return CLIExitCode.objectNotFound.rawValue
            }
            emitError(code: "client_error", message: err.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.connectionError.rawValue
        } catch {
            emitError(code: "client_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.connectionError.rawValue
        }
    }

    private static func runStatus(config: CLIConfig) async -> Int32 {
        do {
            let client = try makeClient(config: config)
            let status = try await client.getStatus()
            let view = try await client.getView(coord: "j2000")
            let j2000Coord = view.j2000?.toEquatorialCoordinate(frame: .fk5J2000, frameIsAssumed: false)
            if config.jsonOutput {
                printJSON([
                    "status": "connected",
                    "host": config.host,
                    "port": config.port,
                    "fov": status.view?.fov as Any,
                    "utc": status.time?.utc as Any,
                    "location": status.location?.name as Any,
                    "j2000RADegrees": j2000Coord?.raDegrees as Any,
                    "j2000DecDegrees": j2000Coord?.decDegrees as Any
                ])
            } else {
                print("Connected to Stellarium at \(config.host):\(config.port)")
                if let fov = status.view?.fov {
                    print(String(format: "FOV:      %.4f°", fov))
                }
                if let coord = j2000Coord {
                    print("Pointing: \(coord.formattedSexagesimalPair()) (\(coord.formattedDecimalDegrees(fractionDigits: 6)))")
                }
                if let utc = status.time?.utc {
                    print("UTC:      \(utc)")
                }
                if let loc = status.location?.name {
                    print("Location: \(loc)")
                }
            }
            return CLIExitCode.success.rawValue
        } catch {
            emitError(code: "connection_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.connectionError.rawValue
        }
    }

    private static func runLaunch(config: CLIConfig) async -> Int32 {
        #if os(macOS)
        let appURL = URL(fileURLWithPath: config.appPath)
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            emitError(code: "launch_error", message: "Stellarium not found at '\(appURL.path)'.", json: config.jsonOutput)
            return CLIExitCode.launchError.rawValue
        }
        if config.dryRun {
            print("[dry-run] Would launch \(appURL.path)")
            return CLIExitCode.success.rawValue
        }
        do {
            let openConfig = NSWorkspace.OpenConfiguration()
            openConfig.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig)
            if config.waitForReady {
                let client = try makeClient(config: config)
                _ = try await StellariumNavigator(client: client).waitUntilReady(timeoutSeconds: 20.0)
            }
            if config.jsonOutput {
                printJSON(["status": "launched", "appPath": appURL.path])
            } else {
                print("Launched \(appURL.path)")
            }
            return CLIExitCode.success.rawValue
        } catch {
            emitError(code: "launch_error", message: error.localizedDescription, json: config.jsonOutput)
            return CLIExitCode.launchError.rawValue
        }
        #else
        emitError(code: "launch_error", message: "'launch' is only supported on macOS.", json: config.jsonOutput)
        return CLIExitCode.launchError.rawValue
        #endif
    }

    // MARK: - Helpers & Flag Parsing

    private struct CLIUsageError: Error { let message: String }

    private static func parseFlags(_ args: [String]) throws -> CLIConfig {
        let env = ProcessInfo.processInfo.environment
        let envHost = env["STELLARIUM_BRIDGE_HOST"] ?? "127.0.0.1"
        let envPort = env["STELLARIUM_BRIDGE_PORT"].flatMap(Int.init) ?? 8090
        var config = CLIConfig(host: envHost, port: envPort)

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--json":
                config.jsonOutput = true
            case "--stdin":
                config.useStdin = true
            case "--dry-run":
                config.dryRun = true
            case "--verify":
                config.verifyPointing = true
            case "--wait":
                config.waitForReady = true
            case "--password-stdin":
                config.passwordStdin = true
            case "--password":
                throw CLIUsageError(message: "--password is disabled for security (CLI flags appear in process listings). Use STELLARIUM_BRIDGE_PASSWORD or --password-stdin.")
            case "--host":
                i += 1; guard i < args.count else { throw CLIUsageError(message: "--host requires a value.") }
                config.host = args[i]
            case "--port":
                i += 1; guard i < args.count, let p = Int(args[i]) else { throw CLIUsageError(message: "--port requires an integer.") }
                config.port = p
            case "--frame":
                i += 1; guard i < args.count, let f = ReferenceFrame.parseIdentifier(args[i]) else { throw CLIUsageError(message: "Invalid --frame value.") }
                config.defaultFrame = f
            case "--fov":
                i += 1; guard i < args.count, let f = Double(args[i]) else { throw CLIUsageError(message: "--fov requires a number.") }
                config.fovDegrees = f
            case "--ra-unit":
                i += 1; guard i < args.count else { throw CLIUsageError(message: "--ra-unit requires deg|hours|ambiguous.") }
                switch args[i].lowercased() {
                case "deg", "degrees": config.raUnitPolicy = .preferDegrees
                case "hr", "hrs", "hour", "hours": config.raUnitPolicy = .preferHours
                case "ambiguous": config.raUnitPolicy = .ambiguous
                default: throw CLIUsageError(message: "Invalid --ra-unit '\(args[i])'.")
                }
            case "--mode":
                i += 1; guard i < args.count else { throw CLIUsageError(message: "--mode requires an argument.") }
                if let m = MovementMode(rawValue: args[i]) {
                    config.movementMode = m
                } else if let om = ObjectSelectionMode(rawValue: args[i].lowercased()) {
                    config.objectMode = om
                } else if args[i].lowercased() == "instant" {
                    config.movementMode = .instantView
                } else if args[i].lowercased() == "smooth" {
                    config.movementMode = .smoothFocus
                } else {
                    throw CLIUsageError(message: "Invalid --mode '\(args[i])'.")
                }
            case "--name":
                i += 1; guard i < args.count else { throw CLIUsageError(message: "--name requires a value.") }
                config.label = args[i]
            case "--scheme":
                i += 1; guard i < args.count, let s = StellariumURIScheme(rawValue: args[i].lowercased()) else { throw CLIUsageError(message: "--scheme must be 'stellarium' or 'stellarium-bridge'.") }
                config.scheme = s
            case "--app-path":
                i += 1; guard i < args.count else { throw CLIUsageError(message: "--app-path requires a path.") }
                config.appPath = args[i]
            default:
                if arg.hasPrefix("-") {
                    throw CLIUsageError(message: "Unknown flag '\(arg)'.")
                }
                config.positional.append(arg)
            }
            i += 1
        }
        return config
    }

    private static func readInput(config: CLIConfig) -> String? {
        if config.useStdin {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !config.positional.isEmpty {
            return config.positional.joined(separator: " ")
        }
        return nil
    }

    private static func makeClient(config: CLIConfig) throws -> StellariumClient {
        let endpoint = try StellariumEndpointConfig(host: config.host, port: config.port)
        let envPass = ProcessInfo.processInfo.environment["STELLARIUM_BRIDGE_PASSWORD"]
        var stdinPass: String?
        if config.passwordStdin && !config.useStdin {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            stdinPass = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let resolvedPassword = stdinPass ?? envPass
        return StellariumClient(config: endpoint) { resolvedPassword }
    }

    private static func handleCoordinateError(_ err: CoordinateError, json: Bool) -> Int32 {
        emitError(code: err.errorCode, message: err.localizedDescription, json: json)
        switch err {
        case .unsupportedCoordinateSystem, .unsupportedFrame, .unsupportedFrameTransformation:
            return CLIExitCode.unsupportedFrame.rawValue
        default:
            return CLIExitCode.invalidCoordinate.rawValue
        }
    }

    private static func emitError(code: String, message: String, json: Bool) {
        if json {
            printJSON(["status": "error", "errorCode": code, "message": message])
        } else {
            fputs("Error [\(code)]: \(message)\n", stderr)
        }
    }

    private static func printJSON(_ object: [String: Any]) {
        let clean = object.compactMapValues { val -> Any? in
            if case Optional<Any>.none = val { return nil }
            return val
        }
        if let data = try? JSONSerialization.data(withJSONObject: clean, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }

    private static func printHelp() {
        let help = """
        stellarium-bridge \(version) — Coordinate parser, stellarium:// URI tool, and Remote Control CLI

        USAGE:
          stellarium-bridge <subcommand> [arguments] [options]

        SUBCOMMANDS:
          parse <coords>      Parse and normalize coordinates (never navigates)
          uri <coords>        Build canonical stellarium://goto URI (never navigates)
          goto <coords|uri>   Center Stellarium on coordinates or a stellarium://goto URI
          object <name>       Select and center Stellarium on a catalog object
          status              Probe Stellarium Remote Control connection and pointing
          launch              Launch Stellarium Desktop (macOS)

        OPTIONS:
          --stdin             Read coordinate input from standard input
          --json              Emit machine-readable JSON output
          --host <host>       Remote Control host (env: STELLARIUM_BRIDGE_HOST, default: 127.0.0.1)
          --port <port>       Remote Control port (env: STELLARIUM_BRIDGE_PORT, default: 8090)
          --frame <frame>     Default frame when omitted (j2000 | icrs)
          --fov <degrees>     Field of view in degrees
          --ra-unit <policy>  Unlabeled decimal RA policy (ambiguous | deg | hours)
          --mode <mode>       smooth | instant (goto) or center | zoom | mark (object)
          --name <label>      Optional display label for generated URI
          --scheme <scheme>   stellarium | stellarium-bridge
          --verify            Verify pointing after centering
          --dry-run           Validate and print action without contacting Stellarium
          --wait              Wait for Remote Control readiness after launch
          --password-stdin    Read Remote Control password from stdin (env: STELLARIUM_BRIDGE_PASSWORD)
          --app-path <path>   Custom Stellarium.app path for launch
          --help, --version   Show help or version

        EXIT CODES:
          0 success, 2 usage, 3 invalid coordinate/URI, 4 ambiguous, 5 unsupported frame,
          6 connection/HTTP error, 7 object not found, 8 launch error

        URI PROTOCOL & EXAMPLES:
          stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2
          stellarium://goto?coords=23%3A20%3A48.3%20%2B61%3A12%3A06
          stellarium://object/NGC7635?mode=zoom
          stellarium://object/C%2F2023%20A3
          stellarium://launch
        """
        print(help)
    }
}
