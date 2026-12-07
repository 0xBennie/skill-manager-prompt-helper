import AppKit
import SwiftUI
import Carbon

// MARK: - User External Config (~/.config/skill-prompt-helper/)

struct UserAppConfig: Codable {
    var sync_repos: [String]?
    var extra_skill_roots: [String]?
    var openai_env_file: String?
    var deep_polish_model: String?
}

struct PromptSceneTemplate: Codable {
    var default_skills: [String]
    var constraints: [String]
}

struct UserPromptProfile: Codable {
    var voice_corrections: [[String]]?
    var oral_expansions: [[String]]?
    var scene_templates: [String: PromptSceneTemplate]?
    var extra_system_prompt: String?
}

final class LocalConfigManager {
    static let shared = LocalConfigManager()
    let configDir: String
    let mascotDir: String
    let appConfig: UserAppConfig
    let promptProfile: UserPromptProfile

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let envDir = ProcessInfo.processInfo.environment["SKILL_HELPER_CONFIG_DIR"]
        let resolvedDir = (envDir?.isEmpty == false) ? envDir! : "\(home)/.config/skill-prompt-helper"
        self.configDir = resolvedDir
        self.mascotDir = "\(resolvedDir)/mascot"

        func decodeJSON<T: Decodable>(_ filename: String, as type: T.Type) -> T? {
            let path = "\(resolvedDir)/\(filename)"
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }

        self.appConfig = decodeJSON("config.json", as: UserAppConfig.self) ?? UserAppConfig()
        self.promptProfile = decodeJSON("prompt-profile.json", as: UserPromptProfile.self) ?? UserPromptProfile()
    }

    func resolveOpenAIKey() -> String? {
        if let envKey = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !envKey.isEmpty {
            return envKey
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let custom = appConfig.openai_env_file, !custom.isEmpty {
            candidates.append((custom as NSString).expandingTildeInPath)
        }
        candidates.append("\(configDir)/openai.env")
        candidates.append("\(home)/.env")

        for path in candidates {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.components(separatedBy: .newlines) {
                if line.hasPrefix("OPENAI_API_KEY=") {
                    let key = String(line.dropFirst("OPENAI_API_KEY=".count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    if !key.isEmpty { return key }
                }
            }
        }
        return nil
    }
}

// MARK: - Models & Preferences

enum TriggerFormat: String, CaseIterable, Identifiable {
    case slash = "slash"
    case dollar = "dollar"
    case prompt = "prompt"
    case plain = "plain"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .slash: return "/skill"
        case .dollar: return "$skill"
        case .prompt: return "中文"
        case .plain: return "纯名"
        }
    }

    var next: TriggerFormat {
        let all = TriggerFormat.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }

    func format(skills: [String]) -> String {
        guard !skills.isEmpty else { return "" }
        switch self {
        case .slash:
            return skills.map { "/\($0)" }.joined(separator: " ") + " "
        case .dollar:
            return skills.map { "$\($0)" }.joined(separator: " ") + " "
        case .prompt:
            if skills.count == 1 {
                return "请按 [\(skills[0])] 技能执行："
            } else {
                return "请组合使用 [\(skills.joined(separator: ", "))] 技能执行："
            }
        case .plain:
            return skills.joined(separator: ", ")
        }
    }
}

enum SkillCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case favorites = "常用"
    case videoAI = "视频"
    case motion = "动效"
    case audio = "声音"
    case dev = "工程"

    var id: String { rawValue }
}

enum PanelMode: String {
    case local
    case optimizer
    case online
}

enum PromptScene: String, CaseIterable, Identifiable {
    case auto = "自动"
    case launch = "发布片"
    case aigc = "AIGC"
    case revise = "改片"
    case audio = "声音"
    case image = "出图"
    case code = "代码"

    var id: String { rawValue }

    var profileKey: String {
        switch self {
        case .auto: return "auto"
        case .launch: return "launch"
        case .aigc: return "aigc"
        case .revise: return "revise"
        case .audio: return "audio"
        case .image: return "image"
        case .code: return "code"
        }
    }
}

enum PromptModifierChip: String, CaseIterable, Identifiable {
    case keepLocal = "只改局部"
    case true3D = "真3D"
    case englishUI = "全英文"
    case keyframeFirst = "先看首帧"
    case confirmCard = "先对齐卡"

    var id: String { rawValue }
}

enum PetScalePreset: String, CaseIterable, Identifiable {
    case compact = "compact"
    case standard = "standard"
    case large = "large"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "小巧 (88pt)"
        case .standard: return "精致 (108pt)"
        case .large: return "大号 (136pt)"
        }
    }

    var spriteHeight: CGFloat {
        switch self {
        case .compact: return 88
        case .standard: return 108
        case .large: return 136
        }
    }

    var windowSize: NSSize {
        let h = spriteHeight
        return NSSize(width: h + 68, height: h + 68)
    }
}

enum HotkeyPreset: String, CaseIterable, Identifiable {
    case optSpace = "opt_space"
    case optShiftS = "opt_shift_s"
    case ctrlOptS = "ctrl_opt_s"

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .optSpace: return "⌥Space"
        case .optShiftS: return "⌥⇧S"
        case .ctrlOptS: return "⌃⌥S"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optSpace: return UInt32(kVK_Space)
        case .optShiftS, .ctrlOptS: return UInt32(kVK_ANSI_S)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optSpace: return UInt32(optionKey)
        case .optShiftS: return UInt32(optionKey | shiftKey)
        case .ctrlOptS: return UInt32(controlKey | optionKey)
        }
    }
}

struct SkillItem: Identifiable, Hashable {
    let id: String
    let displayTitle: String
    let summary: String
    let category: SkillCategory
    let harnesses: [String]
    let filePath: String
    let isSystemBuiltin: Bool
    let searchBlob: String
}

struct GitHubRepoResult: Identifiable, Hashable {
    let id: Int
    let fullName: String
    let description: String
    let stars: Int
    let htmlURL: String
    let cloneURL: String
    let language: String
    let updatedShort: String
}

// MARK: - Skill Scanner (100% Read-Only, Cross-Harness)

final class SkillScanner {
    static let hiddenInternalSlugs: Set<String> = [
        "swarm_monitor", "swarm_narrator", "swarm_pane", "hatch-pet"
    ]

    static func makeFriendlyTitle(slug: String, summary: String) -> String {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCJK = trimmed.unicodeScalars.prefix(12).contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        if hasCJK {
            let delimiters = CharacterSet(charactersIn: "（(：:。，,；;—")
            if let range = trimmed.rangeOfCharacter(from: delimiters) {
                let head = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                if head.count >= 3 && head.count <= 16 { return head }
            }
            if trimmed.count <= 16 { return trimmed }
        }
        return slug
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .map { word in
                let lower = word.lowercased()
                if ["ai", "ui", "api", "cli", "sdk", "mcp", "seo", "ci", "lcp", "id", "3d"].contains(lower) {
                    return lower.uppercased()
                }
                return word.prefix(1).uppercased() + word.dropFirst()
            }
            .joined(separator: " ")
    }

    static func scanAll() -> [SkillItem] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path

        struct SourceRoot {
            let tag: String
            let baseDir: String
            let isPluginRoot: Bool
            let isBuiltin: Bool
        }

        var roots: [SourceRoot] = [
            SourceRoot(tag: "Shared", baseDir: "\(home)/.agents/skills", isPluginRoot: false, isBuiltin: false),
            SourceRoot(tag: "Claude", baseDir: "\(home)/.claude/skills", isPluginRoot: false, isBuiltin: false),
            SourceRoot(tag: "Codex", baseDir: "\(home)/.codex/skills", isPluginRoot: false, isBuiltin: false),
            SourceRoot(tag: "Codex", baseDir: "\(home)/.codex/skills/.system", isPluginRoot: false, isBuiltin: true),
            SourceRoot(tag: "AGY", baseDir: "\(home)/.gemini/config/plugins", isPluginRoot: true, isBuiltin: false),
            SourceRoot(tag: "AGY", baseDir: "\(home)/.gemini/antigravity/builtin/skills", isPluginRoot: false, isBuiltin: true),
            SourceRoot(tag: "Cursor", baseDir: "\(home)/.cursor/skills", isPluginRoot: false, isBuiltin: false),
        ]

        if let extras = LocalConfigManager.shared.appConfig.extra_skill_roots {
            for rawPath in extras {
                let expanded = (rawPath as NSString).expandingTildeInPath
                roots.append(SourceRoot(tag: "Workspace", baseDir: expanded, isPluginRoot: false, isBuiltin: false))
            }
        }

        struct PartialSkill {
            var slug: String
            var realPath: String
            var tags: Set<String>
            var isBuiltinOnly: Bool
        }

        var bucket: [String: PartialSkill] = [:]

        func record(slug: String, mdPath: String, tag: String, isBuiltin: Bool) {
            guard !slug.hasPrefix(".") && !slug.hasPrefix("_") else { return }
            let resolved = URL(fileURLWithPath: mdPath).resolvingSymlinksInPath().path
            if var existing = bucket[slug] {
                existing.tags.insert(tag)
                if !isBuiltin {
                    existing.isBuiltinOnly = false
                    existing.realPath = resolved
                }
                bucket[slug] = existing
            } else {
                bucket[slug] = PartialSkill(slug: slug, realPath: resolved, tags: [tag], isBuiltinOnly: isBuiltin)
            }
        }

        for root in roots {
            guard fm.fileExists(atPath: root.baseDir) else { continue }
            if root.isPluginRoot {
                guard let plugins = try? fm.contentsOfDirectory(atPath: root.baseDir) else { continue }
                for plugin in plugins where !plugin.hasPrefix(".") {
                    let skillsDir = "\(root.baseDir)/\(plugin)/skills"
                    guard let skillDirs = try? fm.contentsOfDirectory(atPath: skillsDir) else { continue }
                    for slug in skillDirs where !slug.hasPrefix(".") {
                        let md = "\(skillsDir)/\(slug)/SKILL.md"
                        if fm.fileExists(atPath: md) {
                            record(slug: slug, mdPath: md, tag: root.tag, isBuiltin: root.isBuiltin)
                        }
                    }
                }
            } else {
                guard let skillDirs = try? fm.contentsOfDirectory(atPath: root.baseDir) else { continue }
                for slug in skillDirs where !slug.hasPrefix(".") {
                    let md = "\(root.baseDir)/\(slug)/SKILL.md"
                    if fm.fileExists(atPath: md) {
                        record(slug: slug, mdPath: md, tag: root.tag, isBuiltin: root.isBuiltin)
                    }
                }
            }
        }

        var items: [SkillItem] = []
        for (_, entry) in bucket {
            if hiddenInternalSlugs.contains(entry.slug) { continue }
            let (_, parsedDesc) = parseFrontmatter(at: entry.realPath, fallbackSlug: entry.slug)
            let friendly = makeFriendlyTitle(slug: entry.slug, summary: parsedDesc)
            let category = classify(slug: entry.slug, realPath: entry.realPath)
            let orderedTags = ["Claude", "Codex", "AGY", "Cursor", "Shared", "Workspace"].filter { entry.tags.contains($0) }
            let blob = "\(entry.slug) \(friendly) \(parsedDesc) \(category.rawValue) \(orderedTags.joined(separator: " "))".lowercased()
            items.append(
                SkillItem(
                    id: entry.slug,
                    displayTitle: friendly,
                    summary: parsedDesc,
                    category: category,
                    harnesses: orderedTags,
                    filePath: entry.realPath,
                    isSystemBuiltin: entry.isBuiltinOnly,
                    searchBlob: blob
                )
            )
        }

        return items.sorted { $0.id.localizedCaseInsensitiveCompare($1.id) == .orderedAscending }
    }

    private static func parseFrontmatter(at path: String, fallbackSlug: String) -> (String, String) {
        guard let handle = FileHandle(forReadingAtPath: path),
              let data = try? handle.read(upToCount: 16384),
              !data.isEmpty else {
            return (fallbackSlug, "")
        }
        try? handle.close()
        let text = String(decoding: data, as: UTF8.self)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("---") else {
            return (fallbackSlug, trimmed.components(separatedBy: .newlines).first ?? "")
        }
        let lines = trimmed.components(separatedBy: .newlines)
        var fmLines: [String] = []
        for i in 1..<lines.count {
            if lines[i].trimmingCharacters(in: .whitespaces) == "---" { break }
            fmLines.append(lines[i])
        }
        var name = fallbackSlug
        var desc = ""
        var i = 0
        while i < fmLines.count {
            let line = fmLines[i]
            if line.hasPrefix("name:") {
                let cleaned = stripQuotes(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                if !cleaned.isEmpty { name = cleaned }
                i += 1
            } else if line.hasPrefix("description:") {
                let raw = String(line.dropFirst(12)).trimmingCharacters(in: .whitespaces)
                if raw == ">-" || raw == ">" || raw == "|" || raw == "|-" || raw.isEmpty {
                    var blockParts: [String] = []
                    i += 1
                    while i < fmLines.count {
                        let nextLine = fmLines[i]
                        if nextLine.hasPrefix(" ") || nextLine.hasPrefix("\t") {
                            let part = nextLine.trimmingCharacters(in: .whitespaces)
                            if !part.isEmpty { blockParts.append(part) }
                            i += 1
                        } else if nextLine.trimmingCharacters(in: .whitespaces).isEmpty {
                            i += 1
                        } else {
                            break
                        }
                    }
                    desc = blockParts.joined(separator: " ")
                } else {
                    desc = stripQuotes(raw)
                    i += 1
                }
            } else {
                i += 1
            }
        }
        return (name, desc)
    }

    private static func stripQuotes(_ s: String) -> String {
        guard s.count >= 2 else { return s }
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            return String(s.dropFirst().dropLast())
        }
        return s
    }

    private static func classify(slug: String, realPath: String) -> SkillCategory {
        let s = slug.lowercased()
        let p = realPath

        if s.contains("audio") || s.contains("video-editing") || s.contains("color-grading") ||
            s.contains("storyboard") || s.contains("interview-clip") || s == "space" ||
            s.contains("marketcap-video") || s.contains("sound-design") {
            return .audio
        }
        if s.contains("launch") || s.contains("motion") || s.contains("apple-product-video") ||
            s.contains("stageshow") || s.contains("openfilm") || s.contains("reanimate") ||
            s.contains("shotcraft") || s.contains("cinematic-shot") || s.contains("disney-animation") ||
            s.contains("transitions-dev") || s.contains("founder-archival") {
            return .motion
        }
        if p.contains("/AIGC") ||
            s.contains("aigc") || s.contains("higgsfield") || s.contains("heygen") ||
            s.contains("baimo") || s.contains("omni-flash") || s.contains("genie-4") ||
            s.contains("imagegen") || s.contains("apple-product-image") || s.contains("dialogue") ||
            s.contains("key-moments") || s.contains("hypit") || s.contains("video-prompt") {
            return .videoAI
        }
        return .dev
    }
}

// MARK: - GitHub Online Search & Safe Git Sync Service

final class GitHubService {
    static let shared = GitHubService()

    private lazy var ghToken: String? = {
        for ghPath in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"] {
            if FileManager.default.isExecutableFile(atPath: ghPath) {
                let out = runProcess(ghPath, args: ["auth", "token"])
                let trimmed = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if out.code == 0 && !trimmed.isEmpty { return trimmed }
            }
        }
        return ProcessInfo.processInfo.environment["GITHUB_TOKEN"]
    }()

    private func runProcess(_ launchPath: String, args: [String], cwd: String? = nil) -> (code: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        if let cwd = cwd { proc.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
            return (
                proc.terminationStatus,
                String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }

    func searchSkillsOnGitHub(query: String, completion: @escaping (Result<[GitHubRepoResult], Error>) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let qRaw = trimmed.isEmpty
            ? "SKILL.md \"claude code\" OR \"agent skills\""
            : "\(trimmed) (SKILL.md OR \"agent skills\" OR \"claude code\" OR codex)"

        var comps = URLComponents(string: "https://api.github.com/search/repositories")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: qRaw),
            URLQueryItem(name: "sort", value: "stars"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "16")
        ]
        guard let url = comps.url else { return }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SkillManagerPromptHelper/1.0", forHTTPHeaderField: "User-Agent")
        if let token = ghToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        URLSession.shared.dataTask(with: req) { data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data else {
                DispatchQueue.main.async { completion(.success([])) }
                return
            }
            do {
                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let items = root["items"] as? [[String: Any]] else {
                    let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String ?? "GitHub API 返回异常"
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "GitHub", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])))
                    }
                    return
                }
                let results: [GitHubRepoResult] = items.compactMap { item in
                    guard let id = item["id"] as? Int,
                          let fullName = item["full_name"] as? String,
                          let htmlURL = item["html_url"] as? String,
                          let cloneURL = item["clone_url"] as? String else { return nil }
                    return GitHubRepoResult(
                        id: id,
                        fullName: fullName,
                        description: (item["description"] as? String) ?? "No description",
                        stars: (item["stargazers_count"] as? Int) ?? 0,
                        htmlURL: htmlURL,
                        cloneURL: cloneURL,
                        language: (item["language"] as? String) ?? "",
                        updatedShort: String(((item["pushed_at"] as? String) ?? "").prefix(10))
                    )
                }
                DispatchQueue.main.async { completion(.success(results)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }.resume()
    }

    /// Safely fast-forwards configured local git repos and pulled ~/.agents/skills/_github repos (never overwrites dirty trees)
    func syncLocalGitRepos(completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser.path
            var repoPaths: [String] = (LocalConfigManager.shared.appConfig.sync_repos ?? [])
                .map { ($0 as NSString).expandingTildeInPath }

            let githubCacheDir = "\(home)/.agents/skills/_github"
            if let subRepos = try? fm.contentsOfDirectory(atPath: githubCacheDir) {
                for sub in subRepos where !sub.hasPrefix(".") {
                    repoPaths.append("\(githubCacheDir)/\(sub)")
                }
            }

            var updatedCount = 0
            var upToDateCount = 0
            var dirtySkipped = 0
            var failedCount = 0

            for repo in repoPaths {
                guard fm.fileExists(atPath: "\(repo)/.git") else { continue }
                let fetchRes = self.runProcess("/usr/bin/git", args: ["-C", repo, "fetch", "--quiet"])
                if fetchRes.code != 0 { failedCount += 1; continue }
                let statusRes = self.runProcess("/usr/bin/git", args: ["-C", repo, "status", "--porcelain"])
                let isDirty = !statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                let lrRes = self.runProcess("/usr/bin/git", args: ["-C", repo, "rev-list", "--left-right", "--count", "HEAD...@{u}"])
                let parts = lrRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0.isWhitespace })
                let ahead = parts.count >= 1 ? (Int(parts[0]) ?? 0) : 0
                let behind = parts.count >= 2 ? (Int(parts[1]) ?? 0) : 0

                if behind == 0 {
                    upToDateCount += 1
                } else if isDirty || ahead > 0 {
                    dirtySkipped += 1
                } else {
                    let mergeRes = self.runProcess("/usr/bin/git", args: ["-C", repo, "merge", "--ff-only", "@{u}"])
                    if mergeRes.code == 0 { updatedCount += 1 } else { failedCount += 1 }
                }
            }

            var summaryParts: [String] = []
            if updatedCount > 0 { summaryParts.append("已拉取 \(updatedCount) 库更新") }
            if upToDateCount > 0 { summaryParts.append("\(upToDateCount) 库最新") }
            if dirtySkipped > 0 { summaryParts.append("\(dirtySkipped) 库本地改动已保护") }
            if failedCount > 0 { summaryParts.append("\(failedCount) 库网络异常") }
            let msg = summaryParts.isEmpty ? "本地技能已刷新" : summaryParts.joined(separator: " · ")

            DispatchQueue.main.async { completion(msg) }
        }
    }

    func pullGitHubRepo(_ repo: GitHubRepoResult, completion: @escaping (Result<Int, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser.path
            let baseDir = "\(home)/.agents/skills/_github"
            try? fm.createDirectory(atPath: baseDir, withIntermediateDirectories: true)

            let safeName = repo.fullName.replacingOccurrences(of: "/", with: "__")
            let targetDir = "\(baseDir)/\(safeName)"

            if fm.fileExists(atPath: "\(targetDir)/.git") {
                let res = self.runProcess("/usr/bin/git", args: ["-C", targetDir, "pull", "--ff-only"])
                if res.code != 0 {
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "Git", code: Int(res.code), userInfo: [NSLocalizedDescriptionKey: "拉取更新失败"])))
                    }
                    return
                }
            } else {
                let res = self.runProcess("/usr/bin/git", args: ["clone", "--depth", "1", repo.cloneURL, targetDir])
                if res.code != 0 {
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "Git", code: Int(res.code), userInfo: [NSLocalizedDescriptionKey: "克隆仓库失败"])))
                    }
                    return
                }
            }

            var linked = 0
            if let enumerator = fm.enumerator(atPath: targetDir) {
                while let rel = enumerator.nextObject() as? String {
                    if rel.hasPrefix(".git") { continue }
                    if rel == "SKILL.md" || rel.hasSuffix("/SKILL.md") {
                        let skillDir = (targetDir as NSString).appendingPathComponent((rel as NSString).deletingLastPathComponent)
                        var slug = (skillDir as NSString).lastPathComponent
                        if slug == safeName {
                            slug = repo.fullName.split(separator: "/").last.map(String.init) ?? safeName
                        }
                        let linkDest = "\(home)/.agents/skills/\(slug)"
                        if !fm.fileExists(atPath: linkDest) {
                            try? fm.createSymbolicLink(atPath: linkDest, withDestinationPath: skillDir)
                            linked += 1
                        }
                    }
                }
            }
            DispatchQueue.main.async { completion(.success(linked)) }
        }
    }
}

// MARK: - Spoken-to-Pro Prompt Optimizer Engine (Customizable via ~/.config/skill-prompt-helper/prompt-profile.json)

final class PromptOptimizerService {
    static let shared = PromptOptimizerService()

    private static let defaultVoiceCorrections: [(String, String)] = [
        ("色宿", "配色/色值"),
        ("节凑", "节奏"),
        ("叫上效果", "加上效果"),
        ("很清亮", "极简轻量、苹果通透浅色风格")
    ]

    private static let defaultOralExpansions: [(String, String)] = [
        ("太丑", "请按 Apple 第一性原理极简克制设计，砍掉厚重卡片边框、发光药丸和多余装饰，拉开留白与字体层次"),
        ("太ai", "严禁发光状态圆点药丸、彩色文字外发光、赛博斜杠编号与廉价暗黑 HUD 模板，独立大字标题末尾严禁句号"),
        ("硅谷风", "采用克制编辑感（Editorial Tech）：干净浅色/白底优先、几何无衬线字体、大留白与极细分割线"),
        ("高级感", "依靠克制的排版比例、光学留白、真实产品微距或物理光影建立质感，拒绝廉价渐变与特效堆砌"),
        ("丝滑", "采用 60fps 动静极差物理阻尼（expo.out 入 / power3.in 出，零廉价弹簧回弹）")
    ]

    func normalizeAndExpand(_ raw: String) -> (cleaned: String, expandedHints: [String]) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        var corrections = Self.defaultVoiceCorrections
        if let customCorr = LocalConfigManager.shared.promptProfile.voice_corrections {
            for pair in customCorr where pair.count == 2 {
                corrections.insert((pair[0], pair[1]), at: 0)
            }
        }
        for (wrong, fixed) in corrections {
            text = text.replacingOccurrences(of: wrong, with: fixed, options: .caseInsensitive)
        }

        var expansions: [(String, String)] = []
        if let customExp = LocalConfigManager.shared.promptProfile.oral_expansions, !customExp.isEmpty {
            expansions = customExp.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
        } else {
            expansions = Self.defaultOralExpansions
        }

        let lower = text.lowercased()
        var hints: [String] = []
        for (trigger, spec) in expansions {
            if lower.contains(trigger.lowercased()) && !hints.contains(spec) {
                hints.append(spec)
            }
        }
        return (text, hints)
    }

    func detectScene(for text: String) -> PromptScene {
        let lower = text.lowercased()
        if lower.contains("改一下") || lower.contains("太丑") || lower.contains("改片") ||
            lower.contains("局部") || lower.contains("返修") || lower.contains("重做这") ||
            lower.contains("换掉") || lower.contains("删掉") || lower.contains("微调") {
            return .revise
        }
        if lower.contains("配音") || lower.contains("配乐") || lower.contains("音效") ||
            lower.contains("bgm") || lower.contains("sfx") || lower.contains("声音") ||
            lower.contains("音乐") || lower.contains("字幕") || lower.contains("seed audio") {
            return .audio
        }
        if lower.contains("launch") || lower.contains("发布片") || lower.contains("宣传片") ||
            lower.contains("产品视频") || lower.contains("动效") || lower.contains("hyperframes") ||
            lower.contains("fomo") || lower.contains("plasma") {
            return .launch
        }
        if lower.contains("magi") || lower.contains("图生视频") || lower.contains("首帧") ||
            lower.contains("尾帧") || lower.contains("短剧") || lower.contains("分镜") ||
            lower.contains("白模") || lower.contains("镜头") || lower.contains("实拍") {
            return .aigc
        }
        if lower.contains("海报") || lower.contains("封面") || lower.contains("主图") ||
            lower.contains("信息图") || lower.contains("汇总图") || lower.contains("全景图") ||
            lower.contains("静帧") || lower.contains("生图") {
            return .image
        }
        if lower.contains("代码") || lower.contains("插件") || lower.contains("界面") ||
            lower.contains("ui") || lower.contains("前端") || lower.contains("bug") ||
            lower.contains("报错") || lower.contains("重构") || lower.contains("github") ||
            lower.contains("swift") || lower.contains("react") {
            return .code
        }
        return .launch
    }

    func buildLocalOptimizedPrompt(
        rawInput: String,
        selectedScene: PromptScene,
        chips: Set<PromptModifierChip>,
        format: TriggerFormat,
        availableSkillIDs: Set<String>
    ) -> (resolvedScene: PromptScene, prompt: String) {
        let (cleaned, expandedHints) = normalizeAndExpand(rawInput)
        let scene = (selectedScene == .auto) ? detectScene(for: cleaned) : selectedScene
        let lower = cleaned.lowercased()

        // Load user custom scene template if present in ~/.config/skill-prompt-helper/prompt-profile.json
        let customTemplate = LocalConfigManager.shared.promptProfile.scene_templates?[scene.profileKey]

        var skills: [String] = []
        if let tplSkills = customTemplate?.default_skills {
            skills = tplSkills.filter { availableSkillIDs.contains($0) }
        } else {
            switch scene {
            case .launch, .auto:
                if lower.contains("fomo") || lower.contains("leo") || lower.contains("60fps") {
                    skills.append("leo-fomo-digital-motion")
                } else if lower.contains("plasma") || lower.contains("实拍") {
                    skills.append("plasma-cinema-launch")
                } else if lower.contains("档案") || lower.contains("快剪") {
                    skills.append("archival-montage-launch")
                } else {
                    skills.append("apple-product-video")
                }
            case .aigc:
                skills.append("ai-video-prompt-director")
                if lower.contains("白模") { skills.append("baimo-skills") }
                skills.append("ai-video-prompt-preflight")
            case .revise:
                if lower.contains("ui") || lower.contains("界面") || lower.contains("插件") {
                    skills.append("design")
                } else {
                    skills.append("video-editing")
                }
            case .audio:
                skills.append("audio-direction-brief")
                skills.append("ai-audio-production")
            case .image:
                skills.append("apple-product-image")
            case .code:
                if lower.contains("ui") || lower.contains("界面") || lower.contains("美观") {
                    skills.append("design")
                }
                if lower.contains("动画") || lower.contains("动效") {
                    skills.append("disney-animation-rule-skill")
                }
            }
            skills = skills.filter { availableSkillIDs.contains($0) }
        }

        var constraints: [String] = customTemplate?.constraints ?? defaultConstraints(for: scene)

        // Inject auto-expanded oral specs
        for hint in expandedHints {
            if !constraints.contains(where: { $0.contains(hint.prefix(12)) }) {
                constraints.insert("视觉与质感标准：\(hint)。", at: 0)
            }
        }

        if chips.contains(.keepLocal) && scene != .revise {
            constraints.insert("严格局部修改：只改明确指出的问题，其余已确认内容保持原样不动。", at: 0)
        }
        if chips.contains(.true3D) {
            constraints.append("空间维度：采用真 3D 立体空间与物理光影（Blender / Three.js），禁止 2.5D 扁平纸片。")
        }
        if chips.contains(.englishUI) {
            constraints.append("语言规范：所有界面、标题与标签统一使用克制自然的纯英文，大字标题无句号。")
        }
        if chips.contains(.keyframeFirst) {
            constraints.append("关键帧闸门：视频或批量生成前先出首帧预览图给我确认，绝不开盲盒。")
        }
        if chips.contains(.confirmCard) {
            constraints.append("前置对齐：若有关键参数缺失，先给我一张 ≤5 行的【理解确认卡】（附默认推荐）再动工。")
        }

        let skillPrefix = skills.isEmpty ? "" : format.format(skills: skills).trimmingCharacters(in: .whitespaces)
        let goalLine = cleaned.isEmpty ? "（输入或语音粘贴口语需求，实时转为 AI 一看就懂的高精 Prompt）" : cleaned

        var lines: [String] = []
        if !skillPrefix.isEmpty { lines.append(skillPrefix) }
        lines.append("【核心目标】\(goalLine)")
        lines.append("【执行约束】")
        for (idx, c) in constraints.enumerated() {
            lines.append("\(idx + 1). \(c)")
        }
        return (scene, lines.joined(separator: "\n"))
    }

    private func defaultConstraints(for scene: PromptScene) -> [String] {
        switch scene {
        case .launch, .auto:
            return [
                "画幅与 UI：16:9 满屏真实产品画面，严禁虚构假 UI 或黑底缩窗 PPT 版式。",
                "去 AI 味：零发光圆点药丸、零彩色文字外发光、独立大字标题末尾无句号。",
                "验收标准：画面留白克制、动效有物理阻尼、交付唯一终版成片并附核验结论。"
            ]
        case .aigc:
            return [
                "先审后生：先交镜头表与关键帧首帧预览，确认后再提交视频生成。",
                "动作清晰：单镜单主动作因果链（起态→接触→响应→末态），左右方向用画面左右（frame left/right），全程单一连续运镜防跳切。",
                "回片质检：成片先跑逐帧跳切与连续性核验，未达标只修单变量。"
            ]
        case .revise:
            return [
                "改动边界：只修改本次明确指出的局部问题，严禁推倒重做或改动已确认部分。",
                "先查根因：定位具体导致观感/逻辑不佳的根源变量，一次只改致错项。",
                "直观验收：改完给出前后对比或实际运行画面确认。"
            ]
        case .audio:
            return [
                "先对齐听感：生成前先给主推 + 备选风格、关键声画卡点与费用，确认后再执行。",
                "音质红线：使用高质量真实音乐/拟音/人声模型，严禁本地硬合成假音效或机械配音。",
                "声画同步：字幕起音与真实人声发声零偏移对齐（误差 ≤1 帧），规范化响度至 -14 LUFS。"
            ]
        case .image:
            return [
                "版式规范：白底或极浅暖灰编辑感优先，少字精炼、大留白网格对齐。",
                "去 AI 味：严禁发光状态点、赛博编号、彩色胶囊框与外发光阴影，标题末尾无句号。"
            ]
        case .code:
            return [
                "工程原则：先查现状与根因，复用现有架构，不层层打补丁；遵循 Apple 第一性原理极简克制 UI。",
                "实测验收：编译/运行自测通过，前端或桌面 UI 交付前检查实际渲染视觉层次与交互。"
            ]
        }
    }

    func deepPolishWithLLM(
        rawInput: String,
        scene: PromptScene,
        localDraft: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let apiKey = LocalConfigManager.shared.resolveOpenAIKey() else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "PromptOpt", code: 1, userInfo: [NSLocalizedDescriptionKey: "未配置 OPENAI_API_KEY"])))
                }
                return
            }

            let extraSys = LocalConfigManager.shared.promptProfile.extra_system_prompt ?? ""
            let systemPrompt = """
            你是用户的专属 Prompt 架构师。请把用户的简短中文口语需求，改写为一段直接可发给 AI Coding / Video Agent 的高精度、可执行、零歧义 Prompt。
            要求：
            1. 保留草稿开头已匹配的 `/skill` 或 `$skill` 路由指令，不编造不存在的技能名。
            2. 将模糊口语形容词转化为具体可验收的视觉、交互或工程标准。
            3. 简洁有力（120–240 中文字），结构清晰：【任务目标】+【核心约束】+【验收标准】，不要客套话，直接输出最终 Prompt 正文。
            \(extraSys)
            """

            let model = LocalConfigManager.shared.appConfig.deep_polish_model ?? "gpt-4o-mini"
            let userContent = "场景：\(scene.rawValue)\n原始口语：\(rawInput)\n本地规则初稿：\n\(localDraft)"
            let body: [String: Any] = [
                "model": model,
                "temperature": 0.35,
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userContent]
                ]
            ]

            guard let url = URL(string: "https://api.openai.com/v1/chat/completions"),
                  let jsonData = try? JSONSerialization.data(withJSONObject: body) else { return }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 25
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = jsonData

            URLSession.shared.dataTask(with: req) { data, _, error in
                if let error = error {
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                guard let data = data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any],
                      let content = msg["content"] as? String else {
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "PromptOpt", code: 3, userInfo: [NSLocalizedDescriptionKey: "润色响应解析失败"])))
                    }
                    return
                }
                DispatchQueue.main.async {
                    completion(.success(content.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
            }.resume()
        }
    }
}

// MARK: - Optional Custom Mascot Sprite Loader (~/.config/skill-prompt-helper/mascot/)

enum MascotPose: String {
    case idle = "pose_idle"
    case laugh = "pose_laugh"
    case offer = "pose_offer"
}

final class MascotSprites {
    static let shared = MascotSprites()

    let idle: NSImage?
    let laugh: NSImage?
    let offer: NSImage?
    let menubarIcon: NSImage?
    let loopFrames: [NSImage]

    var hasCustomMascot: Bool {
        idle != nil || !loopFrames.isEmpty
    }

    private init() {
        let externalDir = LocalConfigManager.shared.mascotDir
        func load(_ name: String) -> NSImage? {
            let extPath = "\(externalDir)/\(name).png"
            if FileManager.default.fileExists(atPath: extPath),
               let img = NSImage(contentsOfFile: extPath) {
                return img
            }
            if let resURL = Bundle.main.resourceURL?.appendingPathComponent("\(name).png"),
               FileManager.default.fileExists(atPath: resURL.path),
               let img = NSImage(contentsOf: resURL) {
                return img
            }
            return nil
        }
        self.idle = load("pose_idle")
        self.laugh = load("pose_laugh")
        self.offer = load("pose_offer")
        self.menubarIcon = load("menubar_color")

        var frames: [NSImage] = []
        let candidateDirs: [URL] = [
            URL(fileURLWithPath: "\(externalDir)/loop"),
            Bundle.main.resourceURL?.appendingPathComponent("loop")
        ].compactMap { $0 }

        for dir in candidateDirs {
            if let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                let sorted = list
                    .filter { $0.pathExtension.lowercased() == "png" && $0.lastPathComponent.hasPrefix("loop_") }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                if !sorted.isEmpty {
                    frames = sorted.compactMap { NSImage(contentsOf: $0) }
                    break
                }
            }
        }
        self.loopFrames = frames
    }

    func image(for pose: MascotPose) -> NSImage? {
        switch pose {
        case .idle: return idle
        case .laugh: return laugh ?? idle
        case .offer: return offer ?? idle
        }
    }

    func videoFrame(at time: TimeInterval, fps: Double = 20.0) -> NSImage? {
        guard !loopFrames.isEmpty else { return idle }
        let idx = Int(floor(time * fps)) % loopFrames.count
        return loopFrames[max(0, idx)]
    }
}

// MARK: - Store

final class SkillStore: ObservableObject {
    @Published var allSkills: [SkillItem] = []
    @Published var panelMode: PanelMode = .local
    @Published var searchText: String = "" {
        didSet {
            selectedIndex = 0
            if panelMode == .online { scheduleOnlineSearch() }
        }
    }
    @Published var selectedCategory: SkillCategory = .all { didSet { selectedIndex = 0 } }
    @Published var triggerFormat: TriggerFormat {
        didSet { UserDefaults.standard.set(triggerFormat.rawValue, forKey: "sf_trigger_format") }
    }
    @Published var includeBuiltins: Bool {
        didSet {
            UserDefaults.standard.set(includeBuiltins, forKey: "sf_include_builtins")
            selectedIndex = 0
        }
    }
    @Published var autoCloseOnCopy: Bool {
        didSet { UserDefaults.standard.set(autoCloseOnCopy, forKey: "sf_auto_close") }
    }
    @Published var isPanelPinned: Bool = false
    @Published var isPanelOpen: Bool = false
    @Published var showFloatingPet: Bool {
        didSet {
            UserDefaults.standard.set(showFloatingPet, forKey: "sf_show_pill")
            onPetVisibilityChanged?(showFloatingPet)
        }
    }
    @Published var petScale: PetScalePreset {
        didSet {
            UserDefaults.standard.set(petScale.rawValue, forKey: "sf_pet_scale")
            onPetScaleChanged?(petScale)
        }
    }
    @Published var hotkeyPreset: HotkeyPreset {
        didSet {
            UserDefaults.standard.set(hotkeyPreset.rawValue, forKey: "sf_hotkey_preset")
            onHotkeyChanged?(hotkeyPreset)
        }
    }

    @Published var pinnedIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(pinnedIDs), forKey: "sf_pinned_ids") }
    }
    @Published var recentIDs: [String] {
        didSet { UserDefaults.standard.set(recentIDs, forKey: "sf_recent_ids") }
    }
    @Published var multiSelectedIDs: [String] = []
    @Published var selectedIndex: Int = 0
    @Published var toastMessage: String? = nil
    @Published var focusSearchTrigger: Int = 0

    // Online GitHub search & sync state
    @Published var onlineResults: [GitHubRepoResult] = []
    @Published var isSearchingOnline: Bool = false
    @Published var onlineError: String? = nil
    @Published var isSyncingGitHub: Bool = false
    @Published var pullingRepoIDs: Set<Int> = []
    private var onlineDebounceWork: DispatchWorkItem?

    // Prompt Optimizer state
    @Published var promptRawInput: String = "" { didSet { aiPolishedPrompt = nil } }
    @Published var promptScene: PromptScene = .auto { didSet { aiPolishedPrompt = nil } }
    @Published var promptChips: Set<PromptModifierChip> = [] { didSet { aiPolishedPrompt = nil } }
    @Published var aiPolishedPrompt: String? = nil
    @Published var isPolishingPrompt: Bool = false

    // Mascot interactive physics
    @Published var isPetHovering: Bool = false
    @Published var isPetDragging: Bool = false
    @Published var dragTiltDegrees: Double = 0.0
    @Published var hoverStartTime: TimeInterval = 0
    @Published var landStartTime: TimeInterval = -10
    @Published var celebrateStartTime: TimeInterval = -10
    @Published var petSpeechText: String? = nil

    var onRequestClosePanel: (() -> Void)?
    var onPetVisibilityChanged: ((Bool) -> Void)?
    var onPetScaleChanged: ((PetScalePreset) -> Void)?
    var onHotkeyChanged: ((HotkeyPreset) -> Void)?

    init() {
        let savedFmt = UserDefaults.standard.string(forKey: "sf_trigger_format") ?? TriggerFormat.slash.rawValue
        self.triggerFormat = TriggerFormat(rawValue: savedFmt) ?? .slash
        self.includeBuiltins = UserDefaults.standard.object(forKey: "sf_include_builtins") as? Bool ?? false
        self.autoCloseOnCopy = UserDefaults.standard.object(forKey: "sf_auto_close") as? Bool ?? true
        self.showFloatingPet = UserDefaults.standard.object(forKey: "sf_show_pill") as? Bool ?? true
        let savedScale = UserDefaults.standard.string(forKey: "sf_pet_scale") ?? PetScalePreset.standard.rawValue
        self.petScale = PetScalePreset(rawValue: savedScale) ?? .standard
        let savedHotkey = UserDefaults.standard.string(forKey: "sf_hotkey_preset") ?? HotkeyPreset.optSpace.rawValue
        self.hotkeyPreset = HotkeyPreset(rawValue: savedHotkey) ?? .optSpace
        self.pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: "sf_pinned_ids") ?? [])
        self.recentIDs = UserDefaults.standard.stringArray(forKey: "sf_recent_ids") ?? []
        reloadSkills()
    }

    func reloadSkills() {
        allSkills = SkillScanner.scanAll()
    }

    func switchMode(_ mode: PanelMode) {
        panelMode = mode
        selectedIndex = 0
        if mode == .online && onlineResults.isEmpty { runOnlineSearchNow() }
    }

    var optimizedPromptResult: (resolvedScene: PromptScene, prompt: String) {
        let ids = Set(allSkills.map(\.id))
        let local = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: promptRawInput,
            selectedScene: promptScene,
            chips: promptChips,
            format: triggerFormat,
            availableSkillIDs: ids
        )
        if let polished = aiPolishedPrompt, !polished.isEmpty {
            return (local.resolvedScene, polished)
        }
        return local
    }

    func togglePromptChip(_ chip: PromptModifierChip) {
        if promptChips.contains(chip) { promptChips.remove(chip) } else { promptChips.insert(chip) }
    }

    func runDeepPolish() {
        let raw = promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !isPolishingPrompt else { return }
        let local = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: raw,
            selectedScene: promptScene,
            chips: promptChips,
            format: triggerFormat,
            availableSkillIDs: Set(allSkills.map(\.id))
        )
        isPolishingPrompt = true
        PromptOptimizerService.shared.deepPolishWithLLM(rawInput: raw, scene: local.resolvedScene, localDraft: local.prompt) { [weak self] res in
            guard let self = self else { return }
            self.isPolishingPrompt = false
            switch res {
            case .success(let polished):
                self.aiPolishedPrompt = polished
                self.showToast("AI 深度润色完成")
            case .failure(let err):
                self.showToast("润色失败：\(err.localizedDescription)")
            }
        }
    }

    func copyOptimizedPrompt() {
        let out = optimizedPromptResult.prompt
        guard !promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("请先输入你的口语想法")
            return
        }
        writeClipboard(out)
        showToast("已复制优化后的 Prompt")
        triggerCelebration(speech: "Prompt 好了")
        maybeAutoClose()
    }

    func scheduleOnlineSearch() {
        onlineDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runOnlineSearchNow() }
        onlineDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func runOnlineSearchNow() {
        isSearchingOnline = true
        onlineError = nil
        GitHubService.shared.searchSkillsOnGitHub(query: searchText) { [weak self] result in
            guard let self = self else { return }
            self.isSearchingOnline = false
            switch result {
            case .success(let list): self.onlineResults = list
            case .failure(let err): self.onlineError = err.localizedDescription
            }
        }
    }

    func syncAllGitHubRepos() {
        guard !isSyncingGitHub else { return }
        isSyncingGitHub = true
        showToast("正在同步 GitHub 技能库…")
        GitHubService.shared.syncLocalGitRepos { [weak self] msg in
            guard let self = self else { return }
            self.isSyncingGitHub = false
            self.reloadSkills()
            self.showToast(msg)
            self.triggerCelebration(speech: "同步完成")
        }
    }

    func pullRepo(_ repo: GitHubRepoResult) {
        guard !pullingRepoIDs.contains(repo.id) else { return }
        pullingRepoIDs.insert(repo.id)
        showToast("正在拉取 \(repo.fullName)…")
        GitHubService.shared.pullGitHubRepo(repo) { [weak self] result in
            guard let self = self else { return }
            self.pullingRepoIDs.remove(repo.id)
            switch result {
            case .success(let linked):
                self.reloadSkills()
                self.showToast(linked > 0 ? "已拉取并接入 \(linked) 个 Skill" : "仓库已克隆到 ~/.agents/skills/_github")
                self.triggerCelebration(speech: "拉取成功")
            case .failure(let err):
                self.showToast(err.localizedDescription)
            }
        }
    }

    var visibleBaseSkills: [SkillItem] {
        includeBuiltins ? allSkills : allSkills.filter { !$0.isSystemBuiltin }
    }

    var filteredSkills: [SkillItem] {
        var list = visibleBaseSkills
        switch selectedCategory {
        case .all: break
        case .favorites:
            let favSet = pinnedIDs.union(recentIDs)
            list = list.filter { favSet.contains($0.id) }
        default:
            list = list.filter { $0.category == selectedCategory }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            let tokens = q.split(separator: " ").map(String.init)
            list = list.filter { item in tokens.allSatisfy { item.searchBlob.contains($0) } }
            list.sort { a, b in
                let aExact = a.id.lowercased().hasPrefix(q) || a.displayTitle.lowercased().hasPrefix(q)
                let bExact = b.id.lowercased().hasPrefix(q) || b.displayTitle.lowercased().hasPrefix(q)
                if aExact != bExact { return aExact }
                let aPin = pinnedIDs.contains(a.id)
                let bPin = pinnedIDs.contains(b.id)
                if aPin != bPin { return aPin }
                return a.id < b.id
            }
            return list
        }

        list.sort { a, b in
            let aPin = pinnedIDs.contains(a.id)
            let bPin = pinnedIDs.contains(b.id)
            if aPin != bPin { return aPin }
            let aRec = recentIDs.firstIndex(of: a.id) ?? Int.max
            let bRec = recentIDs.firstIndex(of: b.id) ?? Int.max
            if selectedCategory == .favorites && aRec != bRec { return aRec < bRec }
            return a.id.localizedCaseInsensitiveCompare(b.id) == .orderedAscending
        }
        return list
    }

    var highlightedSkill: SkillItem? {
        let list = filteredSkills
        guard !list.isEmpty else { return nil }
        return list[min(max(0, selectedIndex), list.count - 1)]
    }

    func togglePin(_ id: String) {
        if pinnedIDs.contains(id) { pinnedIDs.remove(id) } else { pinnedIDs.insert(id) }
    }

    func toggleMultiSelect(_ id: String) {
        if let idx = multiSelectedIDs.firstIndex(of: id) { multiSelectedIDs.remove(at: idx) } else { multiSelectedIDs.append(id) }
    }

    func clearMultiSelect() { multiSelectedIDs.removeAll() }

    func triggerCelebration(speech: String) {
        celebrateStartTime = Date().timeIntervalSinceReferenceDate
        petSpeechText = speech
        let stamp = celebrateStartTime
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.65) { [weak self] in
            guard let self = self, self.celebrateStartTime == stamp else { return }
            self.petSpeechText = nil
        }
    }

    func copySingle(_ skill: SkillItem) {
        let text = triggerFormat.format(skills: [skill.id])
        writeClipboard(text)
        recordRecent([skill.id])
        showToast("已复制 \(skill.id)")
        triggerCelebration(speech: "已复制 /\(skill.id)")
        maybeAutoClose()
    }

    func copyMultiSelection() {
        guard !multiSelectedIDs.isEmpty else { return }
        let text = triggerFormat.format(skills: multiSelectedIDs)
        writeClipboard(text)
        recordRecent(multiSelectedIDs)
        let count = multiSelectedIDs.count
        showToast("已复制 \(count) 个组合技能")
        triggerCelebration(speech: "已复制 \(count) 个组合")
        multiSelectedIDs.removeAll()
        maybeAutoClose()
    }

    func copySkillPath(_ skill: SkillItem) {
        writeClipboard(skill.filePath)
        showToast("已复制路径")
    }

    func openSkillFile(_ skill: SkillItem) {
        NSWorkspace.shared.open(URL(fileURLWithPath: skill.filePath))
    }

    func moveSelection(delta: Int) {
        let count = panelMode == .local ? filteredSkills.count : onlineResults.count
        guard count > 0 else { return }
        selectedIndex = min(max(0, selectedIndex + delta), count - 1)
    }

    private func recordRecent(_ ids: [String]) {
        var updated = recentIDs
        for id in ids.reversed() {
            updated.removeAll { $0 == id }
            updated.insert(id, at: 0)
        }
        if updated.count > 18 { updated = Array(updated.prefix(18)) }
        recentIDs = updated
    }

    private func writeClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func showToast(_ msg: String) {
        toastMessage = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            if self?.toastMessage == msg { self?.toastMessage = nil }
        }
    }

    private func maybeAutoClose() {
        guard autoCloseOnCopy && !isPanelPinned else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            self?.onRequestClosePanel?()
        }
    }
}

// MARK: - Apple First-Principles HIG Tokens

enum AppleUI {
    static let primaryLabel = Color(red: 0.114, green: 0.114, blue: 0.122)
    static let secondaryLabel = Color(red: 0.431, green: 0.431, blue: 0.451)
    static let tertiaryLabel = Color(red: 0.525, green: 0.525, blue: 0.545)
    static let accentBlue = Color(red: 0.086, green: 0.255, blue: 0.478)
    static let accentGold = Color(red: 0.788, green: 0.565, blue: 0.145)
    static let rowHighlight = Color.black.opacity(0.052)
    static let hairline = Color.black.opacity(0.075)
    static let glassTint = Color.white.opacity(0.76)
}

struct VisualEffectBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .aqua)
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - Floating Mascot / Glass Orb View

struct PetPoseSample {
    var pose: MascotPose
    var scaleX: CGFloat
    var scaleY: CGFloat
    var offsetY: CGFloat
    var rotationDeg: Double
    var shadowScale: CGFloat
    var shadowOpacity: Double
}

enum DisneyPetRig {
    static func evaluate(now: TimeInterval, store: SkillStore) -> PetPoseSample {
        if store.isPetDragging {
            return PetPoseSample(pose: .offer, scaleX: 0.95, scaleY: 1.06, offsetY: -9, rotationDeg: store.dragTiltDegrees + sin(now * 13.5) * 2.4, shadowScale: 0.68, shadowOpacity: 0.10)
        }
        let dtCelebrate = now - store.celebrateStartTime
        if dtCelebrate >= 0 && dtCelebrate < 1.50 {
            let env = exp(-dtCelebrate * 2.1)
            let bounce = abs(sin(dtCelebrate * .pi * 3.6)) * env
            let sy = 1.0 + 0.08 * bounce - 0.035 * (1.0 - bounce) * env
            return PetPoseSample(pose: .laugh, scaleX: 1.0 / sqrt(max(0.85, sy)), scaleY: sy, offsetY: -11.0 * bounce, rotationDeg: sin(dtCelebrate * .pi * 3.6) * 4.5 * env, shadowScale: 1.0 - 0.2 * bounce, shadowOpacity: 0.20)
        }
        let dtLand = now - store.landStartTime
        if dtLand >= 0 && dtLand < 0.44 {
            if dtLand < 0.10 {
                let u = sin((dtLand / 0.10) * .pi * 0.5)
                return PetPoseSample(pose: .idle, scaleX: 1.0 + 0.13 * u, scaleY: 1.0 - 0.14 * u, offsetY: 0, rotationDeg: 0, shadowScale: 1.12, shadowOpacity: 0.24)
            } else {
                let u = (dtLand - 0.10) / 0.34
                let damp = (1.0 - u) * sin(u * .pi * 2.0)
                let sy = 1.0 + 0.07 * damp
                return PetPoseSample(pose: .idle, scaleX: 1.0 / sqrt(sy), scaleY: sy, offsetY: -5.0 * max(0, damp), rotationDeg: 0, shadowScale: 1.0, shadowOpacity: 0.20)
            }
        }
        return PetPoseSample(pose: .idle, scaleX: 1.0, scaleY: 1.0, offsetY: 0, rotationDeg: 0, shadowScale: 1.0, shadowOpacity: 0.20)
    }
}

struct FloatingMascotView: View {
    @ObservedObject var store: SkillStore

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let sample = DisneyPetRig.evaluate(now: now, store: store)
            let h = store.petScale.spriteHeight

            ZStack(alignment: .bottom) {
                if MascotSprites.shared.hasCustomMascot {
                    Ellipse()
                        .fill(Color.black.opacity(sample.shadowOpacity))
                        .frame(width: h * 0.56 * sample.shadowScale, height: h * 0.10 * sample.shadowScale)
                        .blur(radius: 4)
                        .offset(y: -4)

                    let activeImage: NSImage? = {
                        let dtCelebrate = now - store.celebrateStartTime
                        if dtCelebrate >= 0 && dtCelebrate < 1.50 { return MascotSprites.shared.image(for: .laugh) }
                        if !MascotSprites.shared.loopFrames.isEmpty {
                            let speed = (store.isPetHovering || store.isPanelOpen) ? 22.0 : 18.0
                            return MascotSprites.shared.videoFrame(at: now, fps: speed)
                        }
                        return MascotSprites.shared.image(for: sample.pose)
                    }()

                    if let nsImg = activeImage {
                        Image(nsImage: nsImg)
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: h, height: h)
                            .scaleEffect(x: sample.scaleX, y: sample.scaleY, anchor: .bottom)
                            .rotationEffect(.degrees(sample.rotationDeg), anchor: .bottom)
                            .offset(y: sample.offsetY - 6)
                            .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 3)
                    }
                } else {
                    // Default Apple-clean floating glass pill when no custom mascot sprites are installed
                    HStack(spacing: 6) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(AppleUI.primaryLabel)
                        Text("Skills")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(AppleUI.primaryLabel)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.white.opacity(0.92)))
                    .overlay(Capsule().strokeBorder(AppleUI.hairline, lineWidth: 0.8))
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)
                    .scaleEffect(x: sample.scaleX, y: sample.scaleY, anchor: .bottom)
                    .offset(y: sample.offsetY - 10)
                }

                if let bubbleText = currentBubbleText {
                    Text(bubbleText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppleUI.primaryLabel)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.white.opacity(0.95)).shadow(color: Color.black.opacity(0.10), radius: 6, y: 2))
                        .overlay(Capsule().strokeBorder(AppleUI.hairline, lineWidth: 0.7))
                        .offset(y: MascotSprites.shared.hasCustomMascot ? -(h + 11) : -54)
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var currentBubbleText: String? {
        if let speech = store.petSpeechText { return speech }
        if !store.multiSelectedIDs.isEmpty && !store.isPanelOpen { return "已选 \(store.multiSelectedIDs.count) 项" }
        if store.isPetHovering && !store.isPanelOpen && !store.isPetDragging && MascotSprites.shared.hasCustomMascot { return "Skills" }
        return nil
    }
}

final class InteractivePetHostView: NSView {
    private let store: SkillStore
    private let onTap: () -> Void
    private let onRightClick: (NSEvent) -> Void
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var lastMouseX: CGFloat = 0
    private var lastMoveTime: TimeInterval = 0
    private var didDrag: Bool = false
    private var trackingAreaRef: NSTrackingArea?

    init(frame: NSRect, store: SkillStore, onTap: @escaping () -> Void, onRightClick: @escaping (NSEvent) -> Void) {
        self.store = store
        self.onTap = onTap
        self.onRightClick = onRightClick
        super.init(frame: frame)
        let host = NSHostingView(rootView: FloatingMascotView(store: store))
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        store.hoverStartTime = Date().timeIntervalSinceReferenceDate
        store.isPetHovering = true
    }
    override func mouseExited(with event: NSEvent) { store.isPetHovering = false }
    override func rightMouseUp(with event: NSEvent) { onRightClick(event) }

    override func mouseDown(with event: NSEvent) {
        let loc = NSEvent.mouseLocation
        dragStartMouse = loc
        dragStartOrigin = window?.frame.origin ?? .zero
        lastMouseX = loc.x
        lastMoveTime = Date().timeIntervalSinceReferenceDate
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartMouse.x
        let dy = cur.y - dragStartMouse.y
        if hypot(dx, dy) > 4.0 && !didDrag {
            didDrag = true
            store.isPetDragging = true
        }
        if didDrag, let win = window {
            let now = Date().timeIntervalSinceReferenceDate
            let dt = max(0.008, now - lastMoveTime)
            let vx = (cur.x - lastMouseX) / CGFloat(dt)
            let targetTilt = Double(min(max(-vx * 0.020, -16.0), 16.0))
            store.dragTiltDegrees = store.dragTiltDegrees * 0.65 + targetTilt * 0.35
            lastMouseX = cur.x
            lastMoveTime = now
            win.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            store.isPetDragging = false
            store.dragTiltDegrees = 0
            store.landStartTime = Date().timeIntervalSinceReferenceDate
            if let frame = window?.frame {
                UserDefaults.standard.set(frame.origin.x, forKey: "sf_pill_x")
                UserDefaults.standard.set(frame.origin.y, forKey: "sf_pill_y")
            }
        } else {
            onTap()
        }
    }
}

// MARK: - Search Input

struct SearchInputView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusTrigger: Int
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onSubmit: () -> Void
    var onTabToggle: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField()
        tf.placeholderString = placeholder
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        tf.textColor = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
        tf.delegate = context.coordinator
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.placeholderString != placeholder { nsView.placeholderString = placeholder }
        if nsView.stringValue != text { nsView.stringValue = text }
        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async { nsView.window?.makeFirstResponder(nsView) }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchInputView
        var lastFocusTrigger: Int = -1
        init(_ parent: SearchInputView) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            parent.text = tf.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)): parent.onMoveUp(); return true
            case #selector(NSResponder.moveDown(_:)): parent.onMoveDown(); return true
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit(); return true
            case #selector(NSResponder.insertTab(_:)): parent.onTabToggle(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                if !parent.text.isEmpty { parent.text = "" } else { parent.onEscape() }
                return true
            default: return false
            }
        }
    }
}

// MARK: - Apple First-Principles Minimalist Popover (360 × 416)

struct SkillPickerView: View {
    @ObservedObject var store: SkillStore

    static let panelWidth: CGFloat = 360
    static let panelHeight: CGFloat = 416

    var body: some View {
        ZStack {
            VisualEffectBackdrop()
            AppleUI.glassTint

            VStack(spacing: 0) {
                spotlightSearchBar
                Rectangle().fill(AppleUI.hairline).frame(height: 0.5)
                slimNavStrip
                Rectangle().fill(AppleUI.hairline).frame(height: 0.5)

                if store.panelMode == .local {
                    localSkillsList
                } else if store.panelMode == .optimizer {
                    promptOptimizerBody
                } else {
                    onlineGitHubList
                }

                if !store.multiSelectedIDs.isEmpty && store.panelMode == .local {
                    Rectangle().fill(AppleUI.hairline).frame(height: 0.5)
                    compactComboBar
                }

                Rectangle().fill(AppleUI.hairline).frame(height: 0.5)
                ultraSlimFooter
            }
        }
        .frame(width: Self.panelWidth, height: Self.panelHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.11), lineWidth: 0.6)
        )
        .overlay(alignment: .bottom) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AppleUI.primaryLabel.opacity(0.92)))
                    .padding(.bottom, 38)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: store.toastMessage)
    }

    private var spotlightSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: store.panelMode == .online ? "globe" : (store.panelMode == .optimizer ? "wand.and.stars" : "magnifyingglass"))
                .font(.system(size: 13.5, weight: .medium))
                .foregroundColor(store.panelMode == .local ? AppleUI.tertiaryLabel : AppleUI.accentBlue)

            if store.panelMode == .optimizer {
                Text("Prompt 口语优化工坊")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppleUI.primaryLabel)
                Spacer()
            } else {
                SearchInputView(
                    text: $store.searchText,
                    placeholder: store.panelMode == .online ? "联网搜 GitHub Skills 仓库…" : "搜索 Skills…",
                    focusTrigger: store.focusSearchTrigger,
                    onMoveUp: { store.moveSelection(delta: -1) },
                    onMoveDown: { store.moveSelection(delta: 1) },
                    onSubmit: {
                        if store.panelMode == .online {
                            store.runOnlineSearchNow()
                        } else if !store.multiSelectedIDs.isEmpty {
                            store.copyMultiSelection()
                        } else if let item = store.highlightedSkill {
                            store.copySingle(item)
                        } else if !store.searchText.isEmpty {
                            store.switchMode(.online)
                        }
                    },
                    onTabToggle: {
                        if store.panelMode == .local, let item = store.highlightedSkill {
                            store.toggleMultiSelect(item.id)
                        }
                    },
                    onEscape: { store.onRequestClosePanel?() }
                )
                .frame(height: 22)

                if !store.searchText.isEmpty {
                    Button { store.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(AppleUI.tertiaryLabel)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                store.switchMode(store.panelMode == .optimizer ? .local : .optimizer)
            } label: {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(store.panelMode == .optimizer ? .white : AppleUI.secondaryLabel)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(store.panelMode == .optimizer ? AppleUI.accentBlue : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help(store.panelMode == .optimizer ? "返回 Skills 列表" : "口语转高精 Prompt 优化库")

            Button {
                store.switchMode(store.panelMode == .local || store.panelMode == .optimizer ? .online : .local)
            } label: {
                Image(systemName: "globe")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(store.panelMode == .online ? .white : AppleUI.secondaryLabel)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(store.panelMode == .online ? AppleUI.accentBlue : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help(store.panelMode == .online ? "切回本地 Skills" : "联网搜索 GitHub Skills 库")

            Button {
                store.syncAllGitHubRepos()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(store.isSyncingGitHub ? AppleUI.accentBlue : AppleUI.secondaryLabel)
                    .rotationEffect(.degrees(store.isSyncingGitHub ? 360 : 0))
                    .animation(store.isSyncingGitHub ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.isSyncingGitHub)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("从 GitHub 同步拉取最新 Skills")
        }
        .padding(.horizontal, 13)
        .frame(height: 44)
    }

    private var slimNavStrip: some View {
        HStack(spacing: 0) {
            if store.panelMode == .local {
                ForEach(SkillCategory.allCases) { cat in
                    let active = store.selectedCategory == cat
                    Button { store.selectedCategory = cat } label: {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(cat.rawValue)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? AppleUI.primaryLabel : AppleUI.tertiaryLabel)
                            Spacer(minLength: 0)
                            Rectangle().fill(active ? AppleUI.accentBlue : Color.clear).frame(height: 1.5)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else if store.panelMode == .optimizer {
                ForEach(PromptScene.allCases) { sc in
                    let active = store.promptScene == sc
                    Button { store.promptScene = sc } label: {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(sc.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? AppleUI.primaryLabel : AppleUI.tertiaryLabel)
                            Spacer(minLength: 0)
                            Rectangle().fill(active ? AppleUI.accentBlue : Color.clear).frame(height: 1.5)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 6) {
                    Text("GitHub 联网检索")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppleUI.primaryLabel)
                    Spacer()
                    Text(store.isSearchingOnline ? "搜索中…" : "\(store.onlineResults.count) 个仓库")
                        .font(.system(size: 10.5))
                        .foregroundColor(AppleUI.tertiaryLabel)
                }
                .padding(.horizontal, 14)
            }
        }
        .frame(height: 30)
    }

    private var localSkillsList: some View {
        let items = store.filteredSkills
        return ScrollViewReader { proxy in
            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Text("本地未匹配「\(store.searchText)」")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(AppleUI.secondaryLabel)
                        Button { store.switchMode(.online) } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "globe").font(.system(size: 11))
                                Text("去 GitHub 联网搜相关 Skills").font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(AppleUI.accentBlue))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 72)
                } else {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, skill in
                            AppleSkillRow(
                                skill: skill,
                                isHighlighted: idx == store.selectedIndex,
                                isPinned: store.pinnedIDs.contains(skill.id),
                                isMultiSelected: store.multiSelectedIDs.contains(skill.id),
                                onHover: { store.selectedIndex = idx },
                                onSelectSingle: {
                                    if NSEvent.modifierFlags.contains(.command) {
                                        store.toggleMultiSelect(skill.id)
                                    } else {
                                        store.copySingle(skill)
                                    }
                                },
                                onToggleMulti: { store.toggleMultiSelect(skill.id) },
                                onTogglePin: { store.togglePin(skill.id) },
                                onCopyPath: { store.copySkillPath(skill) },
                                onOpenFile: { store.openSkillFile(skill) }
                            )
                            .id(skill.id)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                }
            }
            .onChange(of: store.selectedIndex) { _, newIdx in
                guard newIdx >= 0 && newIdx < items.count else { return }
                proxy.scrollTo(items[newIdx].id, anchor: nil)
            }
        }
    }

    private var promptOptimizerBody: some View {
        let result = store.optimizedPromptResult
        return VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $store.promptRawInput)
                    .font(.system(size: 12))
                    .foregroundColor(AppleUI.primaryLabel)
                    .scrollContentBackground(.hidden)
                    .padding(6)

                if store.promptRawInput.isEmpty {
                    Text("直接语音或口语输入想法…\n例如：帮我做一个硅谷风产品发布片，不要太AI，或者把这里改得更克制高级")
                        .font(.system(size: 11.5))
                        .foregroundColor(AppleUI.tertiaryLabel)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 82)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.75)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AppleUI.hairline, lineWidth: 0.7))

            HStack(spacing: 4) {
                ForEach(PromptModifierChip.allCases) { chip in
                    let active = store.promptChips.contains(chip)
                    Button { store.togglePromptChip(chip) } label: {
                        Text(chip.rawValue)
                            .font(.system(size: 10, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? .white : AppleUI.secondaryLabel)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(active ? AppleUI.accentBlue : Color.black.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                if !store.promptRawInput.isEmpty {
                    Button("清空") { store.promptRawInput = "" }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(AppleUI.tertiaryLabel)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(store.aiPolishedPrompt != nil ? "AI 深度润色 · \(result.resolvedScene.rawValue)" : "实时转化 · \(result.resolvedScene.rawValue)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(AppleUI.accentBlue)
                    Spacer()
                    if store.isPolishingPrompt {
                        ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
                    }
                }
                ScrollView {
                    Text(result.prompt)
                        .font(.system(size: 11))
                        .foregroundColor(AppleUI.primaryLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding(9)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.032)))

            HStack(spacing: 8) {
                Button { store.runDeepPolish() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").font(.system(size: 10.5))
                        Text(store.isPolishingPrompt ? "润色中…" : "AI 深度润色").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(AppleUI.primaryLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.055)))
                }
                .buttonStyle(.plain)
                .disabled(store.promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isPolishingPrompt)

                Spacer()

                Button { store.copyOptimizedPrompt() } label: {
                    Text("复制优化 Prompt")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(AppleUI.accentBlue))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var onlineGitHubList: some View {
        ScrollView {
            if let err = store.onlineError {
                VStack(spacing: 8) {
                    Text(err).font(.system(size: 12)).foregroundColor(AppleUI.secondaryLabel).multilineTextAlignment(.center)
                    Button("重试") { store.runOnlineSearchNow() }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundColor(AppleUI.accentBlue)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 72).padding(.horizontal, 20)
            } else if store.isSearchingOnline && store.onlineResults.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().scaleEffect(0.75)
                    Text("正在检索 GitHub Skills 仓库…").font(.system(size: 11.5)).foregroundColor(AppleUI.tertiaryLabel)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 80)
            } else if store.onlineResults.isEmpty {
                Text("输入关键词搜索 GitHub Skills 仓库").font(.system(size: 12)).foregroundColor(AppleUI.tertiaryLabel)
                    .frame(maxWidth: .infinity).padding(.vertical, 80)
            } else {
                LazyVStack(spacing: 1) {
                    ForEach(Array(store.onlineResults.enumerated()), id: \.element.id) { idx, repo in
                        GitHubRepoRow(
                            repo: repo,
                            isHighlighted: idx == store.selectedIndex,
                            isPulling: store.pullingRepoIDs.contains(repo.id),
                            onHover: { store.selectedIndex = idx },
                            onOpenWeb: { if let u = URL(string: repo.htmlURL) { NSWorkspace.shared.open(u) } },
                            onPull: { store.pullRepo(repo) }
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
            }
        }
    }

    private var compactComboBar: some View {
        HStack(spacing: 8) {
            Text("已选 \(store.multiSelectedIDs.count) 项").font(.system(size: 11, weight: .semibold)).foregroundColor(AppleUI.accentBlue)
            Text(store.multiSelectedIDs.joined(separator: ", ")).font(.system(size: 10.5)).foregroundColor(AppleUI.secondaryLabel).lineLimit(1)
            Spacer()
            Button("清空") { store.clearMultiSelect() }.buttonStyle(.plain).font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel)
            Button { store.copyMultiSelection() } label: {
                Text("复制组合").font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(AppleUI.accentBlue))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    private var ultraSlimFooter: some View {
        HStack(spacing: 8) {
            if store.panelMode == .local, let item = store.highlightedSkill {
                Text(item.summary).font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1).truncationMode(.tail)
            } else if store.panelMode == .optimizer {
                Text("支持 ~/.config/skill-prompt-helper/prompt-profile.json 自定义")
                    .font(.system(size: 10)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1)
            } else if store.panelMode == .online {
                Text("拉取后自动软链到 ~/.agents/skills").font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1)
            } else {
                Text("\(store.visibleBaseSkills.count) 个本地技能").font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel)
            }

            Spacer(minLength: 4)

            Button { store.triggerFormat = store.triggerFormat.next } label: {
                Text(store.triggerFormat.shortLabel)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(AppleUI.secondaryLabel)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.black.opacity(0.045)))
            }
            .buttonStyle(.plain)
            .help("点击切换复制格式：/skill · $skill · 中文 · 纯名")

            Menu {
                Button(store.isPanelPinned ? "✓ 固定面板常驻" : "固定面板常驻") { store.isPanelPinned.toggle() }
                Button("立即同步 GitHub Skills") { store.syncAllGitHubRepos() }
                Divider()
                Menu("呼出快捷键 (\(store.hotkeyPreset.displayLabel))") {
                    ForEach(HotkeyPreset.allCases) { preset in
                        Button(store.hotkeyPreset == preset ? "✓ \(preset.displayLabel)" : preset.displayLabel) { store.hotkeyPreset = preset }
                    }
                }
                Menu("悬浮组件尺寸") {
                    ForEach(PetScalePreset.allCases) { sc in
                        Button(store.petScale == sc ? "✓ \(sc.label)" : sc.label) { store.petScale = sc }
                    }
                }
                Divider()
                Button(store.showFloatingPet ? "隐藏桌面悬浮组件" : "显示桌面悬浮组件") { store.showFloatingPet.toggle() }
                Button(store.includeBuiltins ? "隐藏内置技能" : "显示内置技能 (\(store.allSkills.count))") { store.includeBuiltins.toggle() }
                if let item = store.highlightedSkill, store.panelMode == .local {
                    Divider()
                    Button("打开 \(item.id)/SKILL.md") { store.openSkillFile(item) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppleUI.secondaryLabel)
                    .frame(width: 22, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
    }
}

struct AppleSkillRow: View {
    let skill: SkillItem
    let isHighlighted: Bool
    let isPinned: Bool
    let isMultiSelected: Bool
    let onHover: () -> Void
    let onSelectSingle: () -> Void
    let onToggleMulti: () -> Void
    let onTogglePin: () -> Void
    let onCopyPath: () -> Void
    let onOpenFile: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelectSingle) {
                HStack(spacing: 6) {
                    if isMultiSelected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundColor(AppleUI.accentBlue)
                    }
                    Text(skill.displayTitle).font(.system(size: 12.5, weight: .medium)).foregroundColor(AppleUI.primaryLabel).lineLimit(1)
                    Spacer(minLength: 4)
                    if !isHighlighted {
                        Text(skill.id).font(.system(size: 10.5, design: .monospaced)).foregroundColor(AppleUI.tertiaryLabel)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 132, alignment: .trailing)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHighlighted || isMultiSelected {
                HStack(spacing: 6) {
                    Button(action: onToggleMulti) {
                        Image(systemName: isMultiSelected ? "minus.circle" : "plus.circle")
                            .font(.system(size: 12.5)).foregroundColor(isMultiSelected ? AppleUI.accentBlue : AppleUI.secondaryLabel)
                    }.buttonStyle(.plain)
                    Button(action: onTogglePin) {
                        Image(systemName: isPinned ? "star.fill" : "star")
                            .font(.system(size: 11.5)).foregroundColor(isPinned ? AppleUI.accentGold : AppleUI.tertiaryLabel)
                    }.buttonStyle(.plain)
                }
            } else if isPinned {
                Image(systemName: "star.fill").font(.system(size: 9.5)).foregroundColor(AppleUI.accentGold.opacity(0.85))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHighlighted ? AppleUI.rowHighlight : Color.clear))
        .onHover { inside in if inside { onHover() } }
        .contextMenu {
            Button("复制触发指令") { onSelectSingle() }
            Button(isMultiSelected ? "移出组合多选" : "加入组合多选") { onToggleMulti() }
            Button(isPinned ? "取消常用置顶" : "设为常用置顶") { onTogglePin() }
            Divider()
            Button("复制 SKILL.md 路径") { onCopyPath() }
            Button("打开 SKILL.md") { onOpenFile() }
        }
    }
}

struct GitHubRepoRow: View {
    let repo: GitHubRepoResult
    let isHighlighted: Bool
    let isPulling: Bool
    let onHover: () -> Void
    let onOpenWeb: () -> Void
    let onPull: () -> Void

    private var formattedStars: String {
        repo.stars >= 1000 ? String(format: "%.1fk", Double(repo.stars) / 1000.0) : "\(repo.stars)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpenWeb) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(repo.fullName).font(.system(size: 12, weight: .semibold)).foregroundColor(AppleUI.primaryLabel).lineLimit(1)
                        Text("★ \(formattedStars)").font(.system(size: 10, weight: .medium)).foregroundColor(AppleUI.accentGold)
                    }
                    Text(repo.description).font(.system(size: 10.5)).foregroundColor(AppleUI.secondaryLabel).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onPull) {
                if isPulling {
                    ProgressView().scaleEffect(0.55).frame(width: 38, height: 22)
                } else {
                    Text("拉取").font(.system(size: 10.5, weight: .medium)).foregroundColor(AppleUI.accentBlue)
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(Capsule().fill(AppleUI.accentBlue.opacity(0.10)))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHighlighted ? AppleUI.rowHighlight : Color.clear))
        .onHover { inside in if inside { onHover() } }
    }
}

// MARK: - Panels & Hotkey

final class PickerFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PetFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class GlobalHotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onTrigger: (() -> Void)?

    init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData = userData else { return noErr }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { manager.onTrigger?() }
                return noErr
            },
            1, &eventType, selfPtr, &eventHandlerRef
        )
    }

    func register(preset: HotkeyPreset) {
        if let existing = hotKeyRef { UnregisterEventHotKey(existing); hotKeyRef = nil }
        let hotKeyID = EventHotKeyID(signature: OSType(0x534B4654), id: 1)
        RegisterEventHotKey(preset.keyCode, preset.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SkillStore()
    var statusItem: NSStatusItem!
    var pickerPanel: PickerFloatingPanel!
    var petPanel: PetFloatingPanel!
    let hotkeyManager = GlobalHotkeyManager()
    var globalClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPickerPanel()
        setupPetPanel()
        setupHotkeys()
        setupOutsideClickMonitor()

        store.onRequestClosePanel = { [weak self] in self?.hidePickerPanel() }
        store.onPetVisibilityChanged = { [weak self] visible in
            guard let self = self else { return }
            if visible { self.petPanel.orderFrontRegardless() } else { self.petPanel.orderOut(nil) }
        }
        store.onPetScaleChanged = { [weak self] newScale in
            guard let self = self else { return }
            var frame = self.petPanel.frame
            frame.size = newScale.windowSize
            self.petPanel.setFrame(frame, display: true, animate: true)
        }
        store.onHotkeyChanged = { [weak self] preset in self?.hotkeyManager.register(preset: preset) }

        if CommandLine.arguments.contains("--open-on-launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                self?.showPickerPanel(anchorToPet: true)
            }
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let colorIcon = MascotSprites.shared.menubarIcon {
                colorIcon.size = NSSize(width: 20, height: 20)
                colorIcon.isTemplate = false
                button.image = colorIcon
            } else {
                button.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: "SkillFloat")
                button.image?.isTemplate = true
            }
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { togglePickerPanel(anchorToPet: false); return }
        if event.type == .rightMouseUp { popContextMenu(fromStatusBar: true, event: event) }
        else { togglePickerPanel(anchorToPet: store.showFloatingPet) }
    }

    private func popContextMenu(fromStatusBar: Bool, event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "打开 Skills (\(store.hotkeyPreset.displayLabel))", action: #selector(openFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打开 Prompt 优化工坊", action: #selector(openOptimizerFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "同步 GitHub 最新 Skills", action: #selector(syncFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: store.showFloatingPet ? "隐藏桌面悬浮组件" : "显示桌面悬浮组件", action: #selector(togglePetFromMenu), keyEquivalent: ""))
        let sizeMenu = NSMenu()
        for sc in PetScalePreset.allCases {
            let item = NSMenuItem(title: sc.label, action: #selector(selectPetScale(_:)), keyEquivalent: "")
            item.representedObject = sc.rawValue
            item.state = (store.petScale == sc) ? .on : .off
            item.target = self
            sizeMenu.addItem(item)
        }
        let sizeParent = NSMenuItem(title: "悬浮组件尺寸", action: nil, keyEquivalent: "")
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 SkillFloat", action: #selector(quitApp), keyEquivalent: "q"))
        for item in menu.items where item.submenu == nil { item.target = self }

        if fromStatusBar {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else if let view = petPanel.contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }

    @objc private func openFromMenu() { showPickerPanel(anchorToPet: store.showFloatingPet) }
    @objc private func openOptimizerFromMenu() {
        store.switchMode(.optimizer)
        showPickerPanel(anchorToPet: store.showFloatingPet)
    }
    @objc private func syncFromMenu() { store.syncAllGitHubRepos() }
    @objc private func togglePetFromMenu() { store.showFloatingPet.toggle() }
    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func selectPetScale(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let sc = PetScalePreset(rawValue: raw) { store.petScale = sc }
    }

    private func setupPickerPanel() {
        let panel = PickerFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: SkillPickerView.panelWidth, height: SkillPickerView.panelHeight),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .aqua)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.contentView = NSHostingView(rootView: SkillPickerView(store: store))
        self.pickerPanel = panel
    }

    private func setupPetPanel() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = store.petScale.windowSize
        let savedX = UserDefaults.standard.object(forKey: "sf_pill_x") as? CGFloat
        let savedY = UserDefaults.standard.object(forKey: "sf_pill_y") as? CGFloat
        let defaultX = screenFrame.maxX - size.width - 14
        let defaultY = screenFrame.minY + 86

        let originX = min(max(screenFrame.minX + 6, savedX ?? defaultX), screenFrame.maxX - size.width - 6)
        let originY = min(max(screenFrame.minY + 6, savedY ?? defaultY), screenFrame.maxY - size.height - 6)

        let panel = PetFloatingPanel(
            contentRect: NSRect(origin: NSPoint(x: originX, y: originY), size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .aqua)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false

        let hostView = InteractivePetHostView(
            frame: NSRect(origin: .zero, size: size),
            store: store,
            onTap: { [weak self] in self?.togglePickerPanel(anchorToPet: true) },
            onRightClick: { [weak self] event in self?.popContextMenu(fromStatusBar: false, event: event) }
        )
        panel.contentView = hostView
        self.petPanel = panel
        if store.showFloatingPet { panel.orderFrontRegardless() }
    }

    private func setupHotkeys() {
        hotkeyManager.onTrigger = { [weak self] in
            guard let self = self else { return }
            self.togglePickerPanel(anchorToPet: self.store.showFloatingPet)
        }
        hotkeyManager.register(preset: store.hotkeyPreset)
    }

    private func setupOutsideClickMonitor() {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.pickerPanel.isVisible, !self.store.isPanelPinned else { return }
            self.hidePickerPanel()
        }
    }

    func togglePickerPanel(anchorToPet: Bool = true) {
        if pickerPanel.isVisible { hidePickerPanel() } else { showPickerPanel(anchorToPet: anchorToPet) }
    }

    func showPickerPanel(anchorToPet: Bool = true) {
        store.reloadSkills()
        positionPickerPanel(anchorToPet: anchorToPet)
        store.isPanelOpen = true
        store.hoverStartTime = Date().timeIntervalSinceReferenceDate
        pickerPanel.makeKeyAndOrderFront(nil)
        store.focusSearchTrigger += 1
    }

    func hidePickerPanel() {
        store.isPanelOpen = false
        pickerPanel.orderOut(nil)
    }

    private func positionPickerPanel(anchorToPet: Bool) {
        let mouseLoc = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        let vf = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pw = SkillPickerView.panelWidth
        let ph = SkillPickerView.panelHeight

        var targetX: CGFloat
        var targetY: CGFloat
        if anchorToPet && petPanel.isVisible {
            let pf = petPanel.frame
            targetX = (pf.midX > vf.midX) ? (pf.minX - pw - 6) : (pf.maxX + 6)
            targetY = pf.minY - 6
        } else {
            targetX = vf.midX - pw / 2
            targetY = vf.minY + vf.height * 0.56 - ph / 2
        }
        targetX = min(max(vf.minX + 12, targetX), vf.maxX - pw - 12)
        targetY = min(max(vf.minY + 12, targetY), vf.maxY - ph - 12)
        pickerPanel.setFrameOrigin(NSPoint(x: targetX, y: targetY))
    }
}

// MARK: - CLI Self-Test

if CommandLine.arguments.contains("--self-test") {
    let skills = SkillScanner.scanAll()
    let nonBuiltin = skills.filter { !$0.isSystemBuiltin }
    let emptyDesc = skills.filter { $0.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    print("SELF_TEST_OK total=\(skills.count) user_skills=\(nonBuiltin.count) empty_summaries=\(emptyDesc.count) custom_mascot=\(MascotSprites.shared.hasCustomMascot) video_loop_frames=\(MascotSprites.shared.loopFrames.count)")
    if CommandLine.arguments.contains("--test-optimizer") {
        let sample = "帮我把这个发布片改一下，不要太AI，换个高级点的配乐"
        let res = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: sample,
            selectedScene: .auto,
            chips: [.keepLocal],
            format: .slash,
            availableSkillIDs: Set(skills.map(\.id))
        )
        print("OPTIMIZER_SCENE=\(res.resolvedScene.rawValue)")
        print(res.prompt)
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
