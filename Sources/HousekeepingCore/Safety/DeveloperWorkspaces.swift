import Darwin
import Foundation

extension WorkInProgress {
    static let developerTools: [String: String] = [
        "flutter": "Flutter", "flutter_tools": "Flutter", "flutter_tester": "Flutter",
        "dart": "Dart", "dartaotruntime": "Dart", "dartvm": "Dart",
        "studio": "Android Studio", "android studio": "Android Studio",
        "gradle": "Gradle", "adb": "Android Debug Bridge", "emulator": "Android Emulator",
        "cargo": "Cargo", "rustc": "Rust", "rust-analyzer": "rust-analyzer", "rustup": "Rust",
        "clippy-driver": "Rust", "rustfmt": "Rust",
        "docker": "Docker", "docker-compose": "Docker", "docker-buildx": "Docker",
        "com.docker.backend": "Docker", "com.docker.build": "Docker", "buildkitd": "Docker",
        "podman": "Podman",
        "idea": "IntelliJ IDEA", "intellij idea": "IntelliJ IDEA", "pycharm": "PyCharm",
        "webstorm": "WebStorm", "goland": "GoLand", "clion": "CLion", "phpstorm": "PhpStorm",
        "rider": "Rider", "rubymine": "RubyMine", "rustrover": "RustRover",
        "datagrip": "DataGrip", "dataspell": "DataSpell", "jetbrains": "JetBrains",
        "fsnotifier": "JetBrains", "fsnotifier64": "JetBrains",
    ]

    static func developerTool(_ command: String) -> String? {
        let name = (command as NSString).lastPathComponent.lowercased()
        if let tool = developerTools[name] { return tool }
        for prefix in ["pycharm ", "intellij idea", "webstorm ", "clion ", "rustrover ", "android studio "] {
            if name.hasPrefix(prefix) {
                return developerTools[prefix.trimmingCharacters(in: .whitespaces)]
            }
        }
        return nil
    }

    // MARK: JetBrains and Android Studio

    static let jetBrainsProducts: [(prefix: String, app: String)] = [
        ("intellijidea", "IntelliJ IDEA"), ("ideaiu", "IntelliJ IDEA"), ("ideaic", "IntelliJ IDEA"),
        ("pycharm", "PyCharm"), ("webstorm", "WebStorm"), ("goland", "GoLand"), ("clion", "CLion"),
        ("phpstorm", "PhpStorm"), ("rider", "Rider"), ("rubymine", "RubyMine"), ("appcode", "AppCode"),
        ("rustrover", "RustRover"), ("datagrip", "DataGrip"), ("dataspell", "DataSpell"),
        ("aqua", "Aqua"), ("fleet", "Fleet"), ("androidstudio", "Android Studio"),
    ]

    static func jetBrainsAppName(_ folder: String) -> String? {
        let lowered = folder.lowercased()
        return jetBrainsProducts.first { lowered.hasPrefix($0.prefix) }?.app
    }

    static func jetBrainsWorkplaces(roots: Roots, now: Date, areas: ProjectAreas) -> [(place: WorkSignals.Workplace, used: Date)] {
        let support = roots.home("Library/Application Support")
        func children(_ url: URL) -> [ListedEntry] {
            ((try? DirectoryListing.list(url).get()) ?? []).filter { $0.isDirectory && !$0.isSymlink }
        }
        var folders: [(URL, String)] = []
        for entry in children(support.appendingPathComponent("JetBrains")) {
            folders.append((entry.url, jetBrainsAppName(entry.name) ?? "JetBrains"))
        }
        for entry in children(support.appendingPathComponent("Google"))
        where entry.name.lowercased().hasPrefix("androidstudio") {
            folders.append((entry.url, "Android Studio"))
        }
        for entry in children(support) {
            if let app = jetBrainsAppName(entry.name) { folders.append((entry.url, app)) }
            else if entry.name == "JetBrains" { folders.append((entry.url, "JetBrains")) }
        }

        var found: [(place: WorkSignals.Workplace, used: Date)] = []
        for (folder, app) in folders {
            let recent = folder.appendingPathComponent("options/recentProjects.xml")
            guard let data = DeveloperMetadata.read(recent.path),
                  let fileDate = DeveloperMetadata.modified(recent.path) else { continue }
            let parser = RecentProjectsParser()
            let xml = XMLParser(data: data)
            xml.shouldResolveExternalEntities = false
            xml.delegate = parser
            guard xml.parse() else { continue }
            for project in parser.projects {
                let used = project.used ?? fileDate
                guard now.timeIntervalSince(used) <= recentWindow else { continue }
                var raw = project.path
                if raw == "$USER_HOME$" || raw.hasPrefix("$USER_HOME$/") {
                    raw = roots.home.path + String(raw.dropFirst("$USER_HOME$".count))
                } else if raw.hasPrefix("~/") {
                    raw = roots.home(String(raw.dropFirst(2))).path
                } else if raw.hasPrefix("file://"), let url = URL(string: raw), url.isFileURL {
                    raw = url.path
                }
                guard raw.hasPrefix("/") else { continue }
                let ext = (raw as NSString).pathExtension.lowercased()
                if ext == "ipr" { raw = (raw as NSString).deletingLastPathComponent }
                guard let path = areas.workplacePath(raw) else { continue }
                let reason = project.opened ? "Open in \(app)" : "Opened in \(app) \(ago(used, now: now))"
                found.append((WorkSignals.Workplace(path: path, reason: reason), used))
            }
        }
        return found
    }

    // MARK: Docker

    struct DockerEndpoint: Sendable, Equatable {
        let name: String
        let socket: String
    }

    /// Local Docker engines only. Remote contexts are never contacted during a scan.
    static func dockerEndpoints(roots: Roots) -> [DockerEndpoint] {
        var endpoints: [DockerEndpoint] = []
        var seen: Set<String> = []
        func add(_ name: String, _ socket: String) {
            guard socket.hasPrefix("/") else { return }
            let path = PathUtils.normalize(socket)
            if roots.isOverridden {
                let root = PathUtils.resolvePartially(roots.root.path)
                guard PathUtils.isStrictlyInside(PathUtils.resolvePartially(path), root) else { return }
            }
            var info = stat()
            guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK,
                  seen.insert(path).inserted else { return }
            endpoints.append(DockerEndpoint(name: name, socket: path))
        }

        let contexts = roots.home(".docker/contexts/meta")
        if case .success(let entries) = DirectoryListing.list(contexts) {
            for entry in entries.sorted(by: { $0.name < $1.name }) where entry.isDirectory && !entry.isSymlink {
                guard let meta = DeveloperMetadata.json(entry.url.appendingPathComponent("meta.json")),
                      let name = meta["Name"] as? String,
                      let all = meta["Endpoints"] as? [String: Any],
                      let docker = all["docker"] as? [String: Any],
                      let host = docker["Host"] as? String, host.hasPrefix("unix://") else { continue }
                add(name, String(host.dropFirst("unix://".count)))
            }
        }
        add("default", roots.home(".docker/run/docker.sock").path)
        add("default", roots.home(".docker/desktop/docker.sock").path)
        add("default", roots.path("/var/run/docker.sock").path)
        add("OrbStack", roots.home(".orbstack/run/docker.sock").path)
        add("Colima", roots.home(".colima/default/docker.sock").path)
        add("Rancher Desktop", roots.home(".rd/docker.sock").path)
        return Array(endpoints.prefix(8))
    }

    static func dockerWorkplaces(roots: Roots, timeout: Duration) async -> [WorkSignals.Workplace] {
        let result: [WorkSignals.Workplace]? = await withTimeout(timeout) {
            await runBlocking {
                let areas = ProjectAreas(roots: roots)
                var places: [WorkSignals.Workplace] = []
                let deadline = Date().addingTimeInterval(1.5)
                for endpoint in dockerEndpoints(roots: roots) {
                    guard Date() < deadline else { break }
                    guard let data = DockerSocket.containers(socket: endpoint.socket, deadline: deadline) else { continue }
                    places += dockerWorkplaces(from: data, context: endpoint.name, areas: areas)
                }
                return places
            }
        }
        return result ?? []
    }

    /// Docker Engine's container list: Compose working folders, dev containers and bind mounts.
    static func dockerWorkplaces(from data: Data, context: String, areas: ProjectAreas) -> [WorkSignals.Workplace] {
        guard let containers = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var places: [WorkSignals.Workplace] = []
        var seen: Set<String> = []
        for container in containers {
            if let state = container["State"] as? String,
               !["running", "paused", "restarting"].contains(state.lowercased()) { continue }
            let labels = container["Labels"] as? [String: String] ?? [:]
            var paths: [String] = []
            for key in ["com.docker.compose.project.working_dir", "devcontainer.local_folder"] {
                if let path = labels[key] { paths.append(path) }
            }
            if let configs = labels["com.docker.compose.project.config_files"] {
                for config in configs.split(separator: ",") where config.hasPrefix("/") {
                    paths.append((String(config) as NSString).deletingLastPathComponent)
                }
            }
            for mount in container["Mounts"] as? [[String: Any]] ?? [] {
                guard (mount["Type"] as? String) == "bind", let source = mount["Source"] as? String,
                      source.hasPrefix("/") else { continue }
                // A mounted file protects the project folder that holds it.
                var info = stat()
                if lstat(source, &info) == 0, (info.st_mode & S_IFMT) != S_IFDIR {
                    paths.append((source as NSString).deletingLastPathComponent)
                } else {
                    paths.append(source)
                }
            }
            for raw in paths {
                guard let path = areas.workplacePath(raw), seen.insert(path.lowercased()).inserted else { continue }
                places.append(.init(path: path, reason: "Used by a running Docker container (\(context))"))
            }
        }
        return places
    }
}

private final class RecentProjectsParser: NSObject, XMLParserDelegate {
    struct Project {
        var path: String
        var used: Date?
        var opened = false
    }

    var projects: [Project] = []
    private var current: Project?
    private var depth = 0
    private var entryDepth = 0
    private var collectingRecentPath = false
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        depth += 1
        if elementName == "entry", current == nil, let key = attributes["key"] {
            current = Project(path: key)
            entryDepth = depth
        } else if current != nil {
            if elementName == "RecentProjectMetaInfo", attributes["opened"] == "true" {
                current?.opened = true
            }
            if elementName == "option", let name = attributes["name"], let value = attributes["value"] {
                if ["activationTimestamp", "buildTimestamp"].contains(name),
                   let millis = Double(value), millis > 0, millis.isFinite {
                    let date = Date(timeIntervalSince1970: millis / 1000)
                    let previous = current?.used ?? .distantPast
                    current?.used = max(previous, date)
                }
            }
        } else if elementName == "option", attributes["name"] == "recentPaths" {
            collectingRecentPath = true
        } else if collectingRecentPath, elementName == "option" {
            text = ""
            if let value = attributes["value"] { projects.append(Project(path: value)) }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if collectingRecentPath { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "entry", depth == entryDepth, let project = current {
            projects.append(project)
            current = nil
            entryDepth = 0
        } else if collectingRecentPath, elementName == "option" {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("/") || value.hasPrefix("$USER_HOME$") || value.hasPrefix("~/") {
                projects.append(Project(path: value))
            }
            text = ""
        }
        depth -= 1
    }
}

/// A read-only request to a local Docker Engine socket.
enum DockerSocket {
    static func containers(socket path: String, deadline: Date) -> Data? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in bytes.enumerated() { buffer[index] = byte }
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        func wait(_ events: Int32) -> Bool {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return false }
            var p = pollfd(fd: fd, events: Int16(events), revents: 0)
            return poll(&p, 1, Int32(min(remaining * 1000, 1500).rounded(.up))) > 0
        }
        if connected != 0 {
            guard errno == EINPROGRESS || errno == EAGAIN, wait(POLLOUT) else { return nil }
            var error: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 else { return nil }
        }

        let request = Array("GET /containers/json HTTP/1.0\r\nHost: localhost\r\nConnection: close\r\n\r\n".utf8)
        var sent = 0
        while sent < request.count {
            guard wait(POLLOUT) else { return nil }
            let count = request.withUnsafeBytes { buffer in
                Darwin.write(fd, buffer.baseAddress!.advanced(by: sent), buffer.count - sent)
            }
            if count > 0 { sent += count }
            else if count < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            else { return nil }
        }

        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while response.count <= 8 << 20 {
            guard wait(POLLIN) else { return nil }
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                response.append(contentsOf: buffer.prefix(count))
                if let body = body(of: response, complete: false) { return body }
            } else if count == 0 {
                return body(of: response, complete: true)
            } else if errno == EAGAIN || errno == EINTR {
                continue
            } else {
                return nil
            }
        }
        return nil
    }

    static func body(of response: Data, complete: Bool) -> Data? {
        guard let separator = response.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: response[..<separator.lowerBound], as: UTF8.self)
        let lines = header.components(separatedBy: "\r\n")
        guard let status = lines.first?.split(separator: " "), status.count >= 2, status[1] == "200" else { return nil }
        let payload = Data(response[separator.upperBound...])
        var chunked = false
        var length: Int?
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "transfer-encoding", value.contains("chunked") { chunked = true }
            if key == "content-length" {
                guard let parsed = Int(value), parsed >= 0 else { return nil }
                if let previous = length, previous != parsed { return nil }
                length = parsed
            }
        }
        if chunked {
            var result = Data()
            var index = payload.startIndex
            while let end = payload.range(of: Data("\r\n".utf8), in: index..<payload.endIndex) {
                let line = String(decoding: payload[index..<end.lowerBound], as: UTF8.self)
                guard let size = Int(line.split(separator: ";").first ?? "", radix: 16), size >= 0 else { return nil }
                if size == 0 { return result }
                let start = end.upperBound
                guard payload.endIndex - start >= size + 2 else { return nil }
                result.append(payload[start..<(start + size)])
                index = start + size + 2
            }
            return nil
        }
        if let length { return payload.count >= length ? Data(payload.prefix(length)) : nil }
        return complete ? payload : nil
    }
}
