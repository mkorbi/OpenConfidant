import Foundation

// openconfidant-cli: read-only access to OpenConfidant's meetings, for the
// terminal and for other tools. `mcp` runs a Model Context Protocol server
// on stdin/stdout, so e.g. Claude Code can look up meetings:
//
//     claude mcp add openconfidant -- /Applications/OpenConfidant.app/Contents/MacOS/openconfidant-cli mcp

let usage = """
    openconfidant-cli — read your OpenConfidant meetings

    Usage:
      openconfidant-cli list [--limit N] [--json]         Newest meetings first, numbered
      openconfidant-cli show <meeting> [--transcript]     Summary (and transcript) as Markdown
      openconfidant-cli search <words…> [--json]          Meetings mentioning all the words
      openconfidant-cli mcp                               Run as an MCP server (stdio)

    <meeting> is a number from `list`, `latest`, or (the start of) a meeting ID.
    """

// MARK: Library

struct Library {
    /// `OPENCONFIDANT_MEETINGS_DIR` overrides the location (for testing).
    static let directory = ProcessInfo.processInfo.environment["OPENCONFIDANT_MEETINGS_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenConfidant/Meetings", isDirectory: true)

    let meetings: [Meeting]

    init() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        meetings = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("meeting.json")) else { return nil }
            return (try? decoder.decode(Meeting.self, from: data)) ?? (try? JSONDecoder().decode(Meeting.self, from: data))
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    func folder(_ meeting: Meeting) -> URL { Self.directory.appendingPathComponent(meeting.id.uuidString) }

    func summary(_ meeting: Meeting) -> String? {
        try? String(contentsOf: folder(meeting).appendingPathComponent("summary.md"), encoding: .utf8)
    }

    func transcript(_ meeting: Meeting) -> Transcript? {
        guard let data = try? Data(contentsOf: folder(meeting).appendingPathComponent("transcript.json")) else { return nil }
        return try? JSONDecoder().decode(Transcript.self, from: data)
    }

    func find(_ reference: String) -> Meeting? {
        let ref = reference.trimmingCharacters(in: .whitespaces)
        if ref.lowercased() == "latest" { return meetings.first }
        if let number = Int(ref), number >= 1, number <= meetings.count { return meetings[number - 1] }
        guard ref.count >= 4 else { return nil }
        let matches = meetings.filter { $0.id.uuidString.lowercased().hasPrefix(ref.lowercased()) }
        return matches.count == 1 ? matches[0] : nil
    }

    func search(_ query: String) -> [MeetingSearch.Hit] {
        MeetingSearch.search(query, in: meetings) {
            .init(summary: summary($0) ?? "", transcript: transcript($0) ?? .empty)
        }
    }

    // MARK: Text output

    func listText(limit: Int) -> String {
        guard !meetings.isEmpty else { return "No meetings yet." }
        return meetings.prefix(limit).enumerated().map { index, m in
            let date = m.startedAt.formatted(date: .abbreviated, time: .shortened)
            let extra = summary(m) == nil ? " (\(m.status.rawValue), no summary)" : ""
            return "\(index + 1). \(m.title) — \(date), \(Transcript.timestamp(m.duration))\(extra)  [\(m.id.uuidString.prefix(8))]"
        }.joined(separator: "\n")
    }

    @MainActor
    func meetingText(_ meeting: Meeting, includeTranscript: Bool) -> String {
        var text = MeetingExporter.markdown(meeting: meeting, summary: summary(meeting),
                                            transcript: includeTranscript ? transcript(meeting) : nil)
        if summary(meeting) == nil, !includeTranscript {
            text += "\n_No summary yet. Use the transcript instead._\n"
        }
        return text
    }

    func searchText(_ query: String) -> String {
        let hits = search(query)
        guard !hits.isEmpty else { return "No meetings match “\(query)”." }
        return hits.map { hit in
            let date = hit.meeting.startedAt.formatted(date: .abbreviated, time: .shortened)
            var line = "- \(hit.meeting.title) — \(date)  [\(hit.meeting.id.uuidString.prefix(8))]"
            if let snippet = hit.snippet { line += "\n  \(snippet)" }
            return line
        }.joined(separator: "\n")
    }

    func json(_ meetings: [Meeting], snippets: [UUID: String] = [:]) -> String {
        let items: [[String: Any]] = meetings.map { m in
            var item: [String: Any] = [
                "id": m.id.uuidString, "title": m.title,
                "startedAt": ISO8601DateFormatter().string(from: m.startedAt),
                "durationSeconds": Int(m.duration), "status": m.status.rawValue,
                "hasSummary": summary(m) != nil,
            ]
            if let attendees = m.attendees { item["attendees"] = attendees }
            if let snippet = snippets[m.id] { item["snippet"] = snippet }
            return item
        }
        let data = (try? JSONSerialization.data(withJSONObject: items, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: MCP server

@MainActor
func runMCPServer() {
    let tools: [[String: Any]] = [
        [
            "name": "list_meetings",
            "description": "List the user's recorded meetings (newest first) with number, title, date, duration and ID.",
            "inputSchema": ["type": "object", "properties": [
                "limit": ["type": "integer", "description": "How many to list (default 20)."],
            ]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "get_meeting",
            "description": "Get one meeting's summary as Markdown (decisions, action items, …), optionally with its timestamped transcript. In transcripts, \"Me\" is the user, \"Others\" the other people on the call, and \"Speaker 2\" or a name an individual voice.",
            "inputSchema": ["type": "object", "properties": [
                "meeting": ["type": "string", "description": "A number from list_meetings, \"latest\", or a meeting ID (or its first 8 characters)."],
                "include_transcript": ["type": "boolean", "description": "Also return the full transcript (default false)."],
            ], "required": ["meeting"]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "search_meetings",
            "description": "Find meetings whose title, summary or transcript contains all the given words (case- and accent-insensitive). Returns matching meetings with a snippet.",
            "inputSchema": ["type": "object", "properties": [
                "query": ["type": "string", "description": "Words to search for."],
            ], "required": ["query"]],
            "annotations": ["readOnlyHint": true],
        ],
    ]

    func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }

    while let line = readLine(strippingNewline: true) {
        guard let data = line.data(using: .utf8), !line.isEmpty,
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = message["method"] as? String else { continue }
        let id = message["id"]
        let params = message["params"] as? [String: Any] ?? [:]
        guard let id else { continue } // notifications need no reply

        func reply(_ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }
        func fail(_ code: Int, _ text: String) { send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": text]]) }
        func text(_ string: String, isError: Bool = false) {
            reply(["content": [["type": "text", "text": string]], "isError": isError])
        }

        switch method {
        case "initialize":
            reply([
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "openconfidant", "version": "0.1.0"],
                "instructions": "Read-only access to meetings recorded with OpenConfidant on this Mac: summaries, action items and timestamped transcripts.",
            ])
        case "ping":
            reply([:])
        case "tools/list":
            reply(["tools": tools])
        case "tools/call":
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let library = Library() // re-read: meetings change while the server runs
            switch params["name"] as? String {
            case "list_meetings":
                text(library.listText(limit: arguments["limit"] as? Int ?? 20))
            case "get_meeting":
                let reference = arguments["meeting"] as? String ?? (arguments["meeting"] as? Int).map(String.init) ?? ""
                guard let meeting = library.find(reference) else {
                    text("No meeting “\(reference)”. Use list_meetings to see the numbers and IDs.", isError: true)
                    continue
                }
                text(library.meetingText(meeting, includeTranscript: arguments["include_transcript"] as? Bool ?? false))
            case "search_meetings":
                text(library.searchText(arguments["query"] as? String ?? ""))
            default:
                fail(-32602, "Unknown tool")
            }
        default:
            fail(-32601, "Method not found: \(method)")
        }
    }
}

// MARK: Command line

@MainActor
func main() -> Int32 {
    var args = Array(CommandLine.arguments.dropFirst())
    func flag(_ name: String) -> Bool {
        guard let index = args.firstIndex(of: name) else { return false }
        args.remove(at: index)
        return true
    }
    func option(_ name: String) -> String? {
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        let value = args[index + 1]
        args.removeSubrange(index...(index + 1))
        return value
    }

    guard let command = args.first else { print(usage); return 0 }
    args.removeFirst()
    let json = flag("--json")

    switch command {
    case "list":
        let library = Library()
        let limit = option("--limit").flatMap(Int.init) ?? 20
        print(json ? library.json(Array(library.meetings.prefix(limit))) : library.listText(limit: limit))
    case "show":
        let transcript = flag("--transcript")
        let library = Library()
        guard let reference = args.first, let meeting = library.find(reference) else {
            FileHandle.standardError.write(Data("No such meeting. Use `openconfidant-cli list`.\n".utf8))
            return 1
        }
        print(library.meetingText(meeting, includeTranscript: transcript))
    case "search":
        let library = Library()
        let query = args.joined(separator: " ")
        guard !query.isEmpty else { print(usage); return 1 }
        if json {
            let hits = library.search(query)
            print(library.json(hits.map(\.meeting), snippets: Dictionary(uniqueKeysWithValues: hits.compactMap { hit in hit.snippet.map { (hit.meeting.id, $0) } })))
        } else {
            print(library.searchText(query))
        }
    case "mcp":
        runMCPServer()
    case "help", "--help", "-h":
        print(usage)
    default:
        FileHandle.standardError.write(Data("Unknown command “\(command)”.\n\n\(usage)\n".utf8))
        return 1
    }
    return 0
}

exit(MainActor.assumeIsolated { main() })
