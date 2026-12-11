import AppKit
import SwiftUI
import Combine
import Carbon
import QuartzCore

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
    case daily = "日常"
    case code = "代码"
    case research = "调研"
    case writing = "写作"
    case launch = "发布"
    case aigc = "AIGC"
    case editAudio = "剪辑"
    case image = "出图"

    var id: String { rawValue }

    var profileKey: String {
        switch self {
        case .auto: return "auto"
        case .daily: return "daily"
        case .code: return "code"
        case .research: return "research"
        case .writing: return "writing"
        case .launch: return "launch"
        case .aigc: return "aigc"
        case .editAudio: return "revise"
        case .image: return "image"
        }
    }

    var quickExamples: [String] {
        switch self {
        case .auto, .daily:
            return [
                "我脑子里有个做AI小工具的想法但很乱，帮我理出最核心的MVP切入点、取舍和第一步怎么做",
                "帮我对比一下这两个方案各自的坑点，直接给我你的推荐结论，别说模棱两可的废话"
            ]
        case .code:
            return [
                "这个弹窗界面还是太丑太臃肿了，按苹果第一性原理做减法改清爽，现有功能逻辑别动",
                "帮我查一下这个报错到底是什么根因，别硬打补丁，修完跑一遍真实测试验证"
            ]
        case .research:
            return [
                "帮我扒一下最近X上最火的几个AI视频工具各自是怎么做增长的，要真实数据和出处",
                "学习拆解一下这个参考视频为什么看着这么高级，告诉我哪些结构能复用到我的片子里"
            ]
        case .writing:
            return [
                "把下面这段口语笔记改成发在X上的英文推文，要像一线Builder自己写的，去掉所有AI腔",
                "帮我把这份项目进展整理成一页能直接发给团队看的简洁汇报，结论和卡点放最前面"
            ]
        case .launch:
            return [
                "帮我给新产品做一个硅谷风发布片，用我现有的真实页面，不要太AI，配个大片音乐",
                "做一个fomo那种60帧很丝滑的产品功能演示短片，重点突出极速响应和极简质感"
            ]
        case .aigc:
            return [
                "用seed dream和happy wan做一个5秒年轻人在阴天窗边抬头看雨停的电影感镜头，先给我看首帧",
                "我想照着参考片的节奏做一段15秒潮玩角色互动短片，先用Seedream出首帧排成总览给我看"
            ]
        case .editAudio:
            return [
                "这个片子中间那段节奏太拖了帮我剪紧一点，换个更有张力的配乐，其他镜头别动",
                "把这段访谈录音剪成60秒金句切片，配双语大字字幕，声音和字一定要卡准"
            ]
        case .image:
            return [
                "用Seedream帮我做一张极简白底的产品宣传主图，字少一点高级一点，不要太AI",
                "做一张2026年AI编程工具的行业全景汇总图，白底全英文，排名要查最新的真实数据"
            ]
        }
    }
}

enum PromptOutputStyle: String, CaseIterable, Identifiable {
    case agentContract = "Agent 指令"
    case modelDirect = "模型直出稿"

    var id: String { rawValue }
}

enum TaskPolarity: String {
    case create = "新建创作"
    case revise = "局部微创"
    case debug = "根因排错"
    case audit = "只读拆解"
}

enum PromptModifierChip: String, CaseIterable, Identifiable {
    case keepLocal = "只改局部"
    case lookbookGate = "12x看板"
    case keyframeFirst = "先看首帧"
    case deAI = "去AI味"
    case englishUI = "全英文"

    var id: String { rawValue }
}

struct PromptHistoryEntry: Codable, Identifiable, Hashable {
    let id: String
    let rawInput: String
    let finalPrompt: String
    let sceneRaw: String
    let styleRaw: String
    let timeLabel: String
}

struct CompiledPromptDraft {
    let resolvedScene: PromptScene
    let polarity: TaskPolarity
    let outputStyle: PromptOutputStyle
    let matchedSkills: [SkillItem]
    let activeSkills: [SkillItem]
    let guards: [String]
    let prompt: String

    var wasReoptimizedIdempotently: Bool = false

    static let empty = CompiledPromptDraft(
        resolvedScene: .daily,
        polarity: .create,
        outputStyle: .agentContract,
        matchedSkills: [],
        activeSkills: [],
        guards: [],
        prompt: "",
        wasReoptimizedIdempotently: false
    )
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
    let sections: [String]
    let bodyExcerpt: String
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

    static func makeFriendlyTitle(slug: String, h1: String, summary: String) -> String {
        // 1. Prefer authentic `# Heading 1` inside SKILL.md (stripping parenthetical or pipe subtitles)
        var cleanedH1 = h1.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedH1.isEmpty {
            for sep in ["｜", " | ", "（", " ("] {
                if let r = cleanedH1.range(of: sep) {
                    let prefix = String(cleanedH1[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if prefix.count >= 2 {
                        cleanedH1 = prefix
                        break
                    }
                }
            }
            cleanedH1 = cleanedH1.replacingOccurrences(of: "`", with: "")
            if cleanedH1.count >= 2 && cleanedH1.count <= 24 {
                return cleanedH1
            }
        }

        // 2. Fallback: extract clean noun phrase from Chinese summary (avoiding conditional clauses like "用户点名...")
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCJK = trimmed.unicodeScalars.prefix(12).contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        if hasCJK && !trimmed.hasPrefix("用户") && !trimmed.hasPrefix("当用户") && !trimmed.hasPrefix("在") {
            let delimiters = CharacterSet(charactersIn: "（(：:。，,；;—")
            if let range = trimmed.rangeOfCharacter(from: delimiters) {
                let head = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                if head.count >= 3 && head.count <= 20 { return head }
            }
        }

        // 3. Clean English Title Case
        return slug
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .map { word in
                let lower = word.lowercased()
                if ["ai", "ui", "api", "cli", "sdk", "mcp", "seo", "ci", "lcp", "id", "3d", "im2", "aigc"].contains(lower) {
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
            let parsed = parseSkillMarkdown(at: entry.realPath, fallbackSlug: entry.slug)
            let friendly = makeFriendlyTitle(slug: entry.slug, h1: parsed.h1, summary: parsed.desc)
            let category = classify(slug: entry.slug, realPath: entry.realPath)
            let orderedTags = ["Claude", "Codex", "AGY", "Cursor", "Shared", "Workspace"].filter { entry.tags.contains($0) }
            let blob = "\(entry.slug) \(friendly) \(parsed.desc) \(parsed.sections.joined(separator: " ")) \(category.rawValue) \(orderedTags.joined(separator: " "))".lowercased()
            items.append(
                SkillItem(
                    id: entry.slug,
                    displayTitle: friendly,
                    summary: parsed.desc,
                    sections: parsed.sections,
                    bodyExcerpt: parsed.bodyExcerpt,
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

    private struct ParsedMarkdown {
        var name: String
        var desc: String
        var h1: String
        var sections: [String]
        var bodyExcerpt: String
    }

    private struct CachedMarkdownEntry {
        var mtimeSec: Int
        var mtimeNsec: Int
        var fileSize: off_t
        var parsed: ParsedMarkdown
    }

    private static let cacheLock = NSLock()
    private static var markdownCache: [String: CachedMarkdownEntry] = [:]

    private static func parseSkillMarkdown(at path: String, fallbackSlug: String) -> ParsedMarkdown {
        var st = stat()
        let hasStat = (stat(path, &st) == 0)
        if hasStat {
            cacheLock.lock()
            if let hit = markdownCache[path],
               hit.mtimeSec == st.st_mtimespec.tv_sec,
               hit.mtimeNsec == st.st_mtimespec.tv_nsec,
               hit.fileSize == st.st_size {
                cacheLock.unlock()
                return hit.parsed
            }
            cacheLock.unlock()
        }

        guard let handle = FileHandle(forReadingAtPath: path),
              let data = try? handle.read(upToCount: 24576),
              !data.isEmpty else {
            return ParsedMarkdown(name: fallbackSlug, desc: "", h1: "", sections: [], bodyExcerpt: "")
        }
        try? handle.close()
        let text = String(decoding: data, as: UTF8.self)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let allLines = trimmed.components(separatedBy: .newlines)

        var name = fallbackSlug
        var desc = ""
        var bodyStartIdx = 0

        if trimmed.hasPrefix("---") {
            var fmLines: [String] = []
            for i in 1..<allLines.count {
                if allLines[i].trimmingCharacters(in: .whitespaces) == "---" {
                    bodyStartIdx = i + 1
                    break
                }
                fmLines.append(allLines[i])
            }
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
        } else {
            desc = allLines.first ?? ""
        }

        var h1 = ""
        var sections: [String] = []
        var cleanBodyLines: [String] = []

        if bodyStartIdx < allLines.count {
            for rawLine in allLines[bodyStartIdx...] {
                let t = rawLine.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("# ") && h1.isEmpty {
                    h1 = String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    continue
                }
                if t.hasPrefix("## ") {
                    let sec = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "")
                    if !sec.isEmpty && sections.count < 6 {
                        sections.append(sec)
                    }
                }
                if !t.isEmpty && !t.hasPrefix("```") && !t.hasPrefix("<!--") {
                    cleanBodyLines.append(rawLine)
                }
                if cleanBodyLines.count >= 42 { break }
            }
        }

        let excerpt = cleanBodyLines.joined(separator: "\n")
        let result = ParsedMarkdown(name: name, desc: desc, h1: h1, sections: sections, bodyExcerpt: excerpt)
        if hasStat {
            cacheLock.lock()
            markdownCache[path] = CachedMarkdownEntry(
                mtimeSec: st.st_mtimespec.tv_sec,
                mtimeNsec: st.st_mtimespec.tv_nsec,
                fileSize: st.st_size,
                parsed: result
            )
            cacheLock.unlock()
        }
        return result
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

// MARK: - Skill-Driven Spoken-to-Pro Prompt Optimizer Engine v2.0

final class PromptOptimizerService {
    static let shared = PromptOptimizerService()

    private static let defaultVoiceCorrections: [(String, String)] = [
        ("seed dream", "Seedream 5.0 Pro"),
        ("sea dream", "Seedream 5.0 Pro"),
        ("c dream", "Seedream 5.0 Pro"),
        ("即梦生图", "Seedream 5.0 Pro"),
        ("西梦", "Seedream 5.0 Pro"),
        ("happy wan", "HappyWan"),
        ("happy one", "HappyWan"),
        ("海皮万", "HappyWan"),
        ("阿里万相", "HappyWan"),
        ("c audio", "Seed Audio 1.5"),
        ("formo", "fomo"),
        ("白膜", "Blender 白模"),
        ("白魔", "Blender 白模"),
        ("色宿", "配色/色值"),
        ("节凑", "节奏"),
        ("叫上效果", "加上效果"),
        ("很清亮", "极简轻量、苹果通透浅色风格")
    ]

    private static let defaultOralExpansions: [(String, String)] = [
        ("太丑", "按 Apple 第一性原理做减法重构：砍掉厚重套娃边框与多余装饰，依靠原生通透材质、字重对比与呼吸感留白建立层次"),
        ("不要太ai", "剥离发光状态圆点药丸（如 ● LIVE）、全大写等宽眉标、赛博斜杠编号（01 //）、紫蓝霓虹渐变与文字外发光，独立大字标题末尾严禁句号"),
        ("太ai", "剥离发光状态圆点药丸、全大写等宽眉标、赛博斜杠编号与彩色文字外发光，独立大字标题末尾严禁句号"),
        ("硅谷风", "采用克制编辑感（Editorial Tech）：干净浅白底或极浅暖灰底优先、SF Pro / Inter 紧凑负字距（-0.03em）、大留白与极细分割线"),
        ("高级感", "依靠克制的排版比例、光学留白、真实摄影微距或物理光影建立质感，拒绝廉价渐变与空泛形容词堆砌"),
        ("电影感", "采用单一物理有源主光 + 4:1~6:1 负补光真实暗部滚降（室内拍人窗外 +2.5 档柔白过曝，禁金光假 HDR 与呲牙营业笑），保留原生 35mm 胶片微纹理"),
        ("丝滑", "采用 60/120fps 动静极差物理阻尼（expo.out 快速入位 / power3.in 利落收束，落定清晰无廉价弹簧抖动）")
    ]

    /// Reads the installed specialized `prompt-optimizer/SKILL.md` rules from disk so optimization is genuinely Skill-driven
    private var promptOptimizerSkillBody: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.agents/skills/prompt-optimizer/SKILL.md",
            "\(home)/.claude/skills/prompt-optimizer/SKILL.md",
            "\(home)/.codex/skills/prompt-optimizer/SKILL.md"
        ]
        for p in candidates {
            if let txt = try? String(contentsOfFile: p, encoding: .utf8), !txt.isEmpty {
                return String(txt.prefix(4600))
            }
        }
        return ""
    }

    private static let generatedLeadMarkers: [String] = [
        "请先取证复现并定位根因（禁止盲打补丁），彻底解决以下问题并完成实测验证：",
        "请保持只读（不擅自建工程或触发付费生成），基于最新核实证据完成以下调研与结构化拆解：",
        "请按原片微创保真原则（锁定已确认角色/场景与其余镜头不动），使用 Seedream 5.0 Pro 首帧确认 + HappyWan 完成以下局部镜头修改：",
        "请严格执行原片微创保真（100% 锁定已成立时间轴、影调与未点名段落），仅针对以下目标做增量精修：",
        "请在严格保留现有正常功能、数据结构与视觉上下文不动的前提下，精准完成以下局部优化：",
        "请针对以下目标做第一性原理推演，直接给出首推决策方案与可执行路径：",
        "请遵循现有工程架构与 Apple 第一性原理设计标准，实现并验证以下功能：",
        "请围绕以下主题做基于最新真实证据的深度调研与拆解：",
        "请按真人一线实操语感完成以下内容撰写（剔除一切 AI 套话与八股腔）：",
        "请按零盲盒两步确认标准，规划并制作以下产品发布/动效视频：",
        "请按导演分镜流程，采用 Seedream 5.0 Pro（首帧）+ HappyWan（视频生成）双模管线完成",
        "请按商业级后期与声画同步标准，执行以下剪辑与音频制作任务：",
        "请按克制编辑感视觉标准，使用 Seedream 5.0 Pro 设计并生成以下高精图像资产：",
        "请针对以下问题做结构化推演并直接给出可执行方案：",
        "请在保留现有正常功能与上下文的前提下，完成以下开发/优化任务：",
        "请规划并制作以下产品发布/动效视频任务：",
        "请按专业导演分镜与关键帧确认流程，设计并执行以下 AI 视频镜头：",
        "请在严格保护已确认素材与段落的前提下，完成以下后期剪辑/声音处理："
    ]

    private static let llmBoilerplateParagraphPrefixes: [String] = [
        "请先交付镜头表",
        "首帧美术与光线要去 AI 味",
        "首帧与光线去 AI 味",
        "等首帧确认后，再写 HappyWan",
        "首帧确认后，再提交 HappyWan",
        "交付前必须预留至少 0.5s",
        "回片验收：",
        "严格去 AI 味：",
        "正式动工前，如果",
        "正式动工或扣费前",
        "正式生成或写全量代码前",
        "交付前请对照上述要求自检"
    ]

    /// Detects whether a string is already a structured/polished output from PromptOptimizerService (preventing recursive bloat & clipboard false-triggers)
    func isLikelyAlreadyOptimized(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        if s.contains("执行约束与验收边界：") || s.contains("具体要求与边界：") || s.contains("【执行约束】") {
            return true
        }
        if s.contains("【Stage 1 · Seedream") || s.contains("【Seedream 5.0 Pro 高精生图稿") {
            return true
        }
        if Self.generatedLeadMarkers.contains(where: { s.contains($0) }) {
            return true
        }
        let firstLine = s.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""
        if (firstLine.hasPrefix("/") || firstLine.hasPrefix("$")) && s.count > 120 {
            return true
        }
        let boilerHits = Self.llmBoilerplateParagraphPrefixes.filter { s.contains($0) }.count
        return boilerHits >= 2
    }

    /// Unwraps a previously optimized prompt (from history, local template, or multi-paragraph LLM output) back to its clean core user intent (+ any newly typed delta) so re-pasting is strictly idempotent: f(f(x)) == f(x)!
    func unwrapOptimizedEnvelope(_ raw: String, history: [PromptHistoryEntry] = []) -> (coreIntent: String, wasAlreadyOptimized: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", false) }

        // 1. Exact or delta match against recent Prompt History (recovers exact original spoken rawInput even for freeform LLM rewrites!)
        for item in history {
            let fp = item.finalPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fp.isEmpty else { continue }
            if trimmed == fp {
                return (item.rawInput, true)
            }
            if trimmed.hasPrefix(fp) {
                let delta = String(trimmed.dropFirst(fp.count)).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。；;")))
                return delta.isEmpty ? (item.rawInput, true) : ("\(item.rawInput)，\(delta)", true)
            }
            if trimmed.hasSuffix(fp) {
                let delta = String(trimmed.dropLast(fp.count)).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。；;")))
                return delta.isEmpty ? (item.rawInput, true) : ("\(item.rawInput)，\(delta)", true)
            }
        }

        guard isLikelyAlreadyOptimized(trimmed) else {
            return (trimmed, false)
        }

        // 2. Direct Model Draft envelope (`【Stage 1 · Seedream...】` or `【Seedream 5.0 Pro 高精生图稿...】`)
        if trimmed.contains("【Stage 1 · Seedream") || trimmed.contains("【Seedream 5.0 Pro 高精生图稿") {
            let lines = trimmed.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            var extractedCore = ""
            var userExtras: [String] = []
            for line in lines where !line.isEmpty {
                if line.hasPrefix("画面与起动蓄势：") {
                    var body = String(line.dropFirst("画面与起动蓄势：".count))
                    if let cut = body.range(of: "。锁定动作") ?? body.range(of: "。") {
                        body = String(body[..<cut.lowerBound])
                    }
                    extractedCore = body.trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("主体与构图：") {
                    var body = String(line.dropFirst("主体与构图：".count))
                    if let cut = body.range(of: "；采用 9 槽位") ?? body.range(of: "；") {
                        body = String(body[..<cut.lowerBound])
                    }
                    extractedCore = body.trimmingCharacters(in: .whitespaces)
                } else if !line.hasPrefix("【") && !line.hasPrefix("电影光学") && !line.hasPrefix("光影与材质")
                            && !line.hasPrefix("版式文字") && !line.hasPrefix("去 AI 味") && !line.hasPrefix("风格强化")
                            && !line.hasPrefix("@Image ") && !line.hasPrefix("顺时动作因果链")
                            && line.range(of: #"^-\s*\d+\.\d+–"#, options: .regularExpression) == nil
                            && !line.hasPrefix("运镜与保真")
                            && !line.hasPrefix("附加质感约束") {
                    userExtras.append(line)
                }
            }
            if !extractedCore.isEmpty {
                let merged = ([extractedCore] + userExtras).joined(separator: "，")
                return (merged, true)
            }
        }

        // 3. Agent Contract / LLM Multi-Paragraph Envelope
        var working = trimmed

        // 3a. Strip leading `/skill-a /skill-b` or `$skill-a` or `请按 [skill] 技能执行：` prefix tokens
        while true {
            let ws = working.trimmingCharacters(in: .whitespacesAndNewlines)
            if ws.hasPrefix("/") || ws.hasPrefix("$") {
                let firstTokenEnd = ws.firstIndex(where: { $0.isWhitespace }) ?? ws.endIndex
                let token = String(ws[..<firstTokenEnd])
                let slug = String(token.dropFirst())
                let isSlug = !slug.isEmpty && slug.unicodeScalars.allSatisfy {
                    CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_"
                }
                if isSlug {
                    working = String(ws[firstTokenEnd...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    continue
                }
            }
            if let r = ws.range(of: #"^请(组合使用|按)\s*\[[^\]]+\]\s*技能执行："#, options: .regularExpression) {
                working = String(ws[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            break
        }

        // 3b. Cut off structured specification section (`执行约束与验收边界：` / `具体要求与边界：` / `【执行约束】`), preserving only unnumbered user addenda at the bottom
        var trailingUserAddenda: [String] = []
        for divider in ["执行约束与验收边界：", "具体要求与边界：", "【执行约束】"] {
            if let range = working.range(of: divider) {
                let tail = String(working[range.upperBound...])
                working = String(working[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                for rawLine in tail.components(separatedBy: .newlines) {
                    let ln = rawLine.trimmingCharacters(in: .whitespaces)
                    guard !ln.isEmpty else { continue }
                    let isNumberedRule = ln.range(of: #"^(\d+[\.\、\)]|[-•])\s*"#, options: .regularExpression) != nil
                    let isClosingBoiler = Self.llmBoilerplateParagraphPrefixes.contains(where: { ln.hasPrefix($0) })
                    if !isNumberedRule && !isClosingBoiler {
                        trailingUserAddenda.append(ln)
                    }
                }
                break
            }
        }

        // 3c. Filter out multi-paragraph LLM boilerplate blocks if this was an LLM-polished output without a literal `执行约束` divider
        let paragraphs = working
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var keptParagraphs: [String] = []
        for (idx, para) in paragraphs.enumerated() {
            if idx > 0 && Self.llmBoilerplateParagraphPrefixes.contains(where: { para.hasPrefix($0) }) {
                continue
            }
            if idx > 0 && para.range(of: #"^\d+[\.\、]\s+"#, options: .regularExpression) != nil {
                continue
            }
            keptParagraphs.append(para)
        }
        working = keptParagraphs.joined(separator: "，")

        // 3d. Strip our generated imperative lead wrapper (`请按...完成以下...：` -> pure core intent)
        for marker in Self.generatedLeadMarkers {
            if let r = working.range(of: marker) {
                var after = String(working[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if after.hasPrefix("以下"), let colon = after.firstIndex(of: "：") {
                    after = String(after[after.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                }
                working = after
                break
            }
        }
        // Also strip LLM's "先只出首帧，不要直接开视频；首帧必须让人一眼看出..." tail sentence inside paragraph 1 if present
        if let boilerTail = working.range(of: "。先只出首帧，不要直接开视频") ?? working.range(of: "；首帧必须让人一眼看出") {
            working = String(working[..<boilerTail.lowerBound])
        }

        working = working.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "。；;")))
        if !trailingUserAddenda.isEmpty {
            working = ([working] + trailingUserAddenda).filter { !$0.isEmpty }.joined(separator: "，")
        }
        return (working.isEmpty ? trimmed : working, true)
    }

    func normalizeAndExpand(_ raw: String, history: [PromptHistoryEntry] = []) -> (cleaned: String, expandedHints: [String], wasAlreadyOptimized: Bool) {
        let unwrapped = unwrapOptimizedEnvelope(raw, history: history)
        var text = unwrapped.coreIntent.trimmingCharacters(in: .whitespacesAndNewlines)

        var corrections = Self.defaultVoiceCorrections
        if let customCorr = LocalConfigManager.shared.promptProfile.voice_corrections {
            for pair in customCorr.reversed() where pair.count == 2 {
                corrections.insert((pair[0], pair[1]), at: 0)
            }
        }
        for (idx, pair) in corrections.enumerated() {
            let (wrong, fixed) = pair
            guard wrong.lowercased() != fixed.lowercased() else {
                // Exact case-normalization only (e.g. "happywan" -> "HappyWan")
                if text.range(of: wrong, options: .caseInsensitive) != nil {
                    text = text.replacingOccurrences(of: wrong, with: fixed, options: .caseInsensitive)
                }
                continue
            }
            // Protect already-expanded `fixed` occurrences when `fixed` contains `wrong` (e.g. "Seedream 5.0 Pro" contains "seedream" / "wan3" in "HappyWan (wan3.0-video)")
            if fixed.lowercased().contains(wrong.lowercased()) {
                let sentinel = "\u{0007}__SF_FIXED_\(idx)__\u{0007}"
                let masked = text.replacingOccurrences(of: fixed, with: sentinel, options: .caseInsensitive)
                let replaced = masked.replacingOccurrences(of: wrong, with: fixed, options: .caseInsensitive)
                text = replaced.replacingOccurrences(of: sentinel, with: fixed)
            } else if text.range(of: wrong, options: .caseInsensitive) != nil {
                text = text.replacingOccurrences(of: wrong, with: fixed, options: .caseInsensitive)
            }
        }

        var expansions = Self.defaultOralExpansions
        if let customExp = LocalConfigManager.shared.promptProfile.oral_expansions, !customExp.isEmpty {
            let parsed = customExp.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
            for p in parsed.reversed() {
                expansions.insert(p, at: 0)
            }
        }

        let lower = text.lowercased()
        var hints: [String] = []
        var seenTriggers: Set<String> = []
        for (trigger, spec) in expansions {
            let key = trigger.lowercased()
            if seenTriggers.contains(where: { $0.contains(key) || key.contains($0) }) { continue }
            if lower.contains(key) && !hints.contains(spec) {
                hints.append(spec)
                seenTriggers.insert(key)
            }
        }
        return (text, Array(hints.prefix(3)), unwrapped.wasAlreadyOptimized)
    }

    private func hasWord(_ lower: String, _ word: String) -> Bool {
        lower.range(of: #"(?<![a-z0-9])\#(word)(?![a-z0-9])"#, options: .regularExpression) != nil
    }

    private func extractDurationSeconds(_ text: String) -> Double? {
        if let r = text.range(of: #"(\d+(?:\.\d+)?)\s*(?:秒|s\b)"#, options: [.regularExpression, .caseInsensitive]) {
            let match = String(text[r])
            let numStr = match.replacingOccurrences(of: #"[^\d\.]"#, with: "", options: .regularExpression)
            if let v = Double(numStr), v >= 2.0 && v <= 45.0 { return v }
        }
        return nil
    }

    /// Distinguishes meta/requirement/workflow/system-design requests (e.g. "帮我做一个模型分级选择，不要固定seedream，善用nanobanana和gpt") from object-level shot generation!
    func isMetaRequirementRequest(_ lower: String) -> Bool {
        let metaCues = [
            "分级", "我可以选", "可选", "根据不同需求", "不同需求", "不是固定", "不要固定", "别固定",
            "善用", "不要浪费", "不浪费", "选型", "模型路由", "路由", "工作流", "流程", "规则",
            "架构", "策略", "功能", "方案", "需求", "配置", "开关", "提示词优化", "优化我的prompt",
            "优化一下prompt", "全部的prompt", "做一个系统", "做一个工具", "分级吧", "帮我选模型"
        ]
        let concreteShotCues = [
            "特写", "微距", "俯拍", "仰拍", "推近", "拉远", "跟拍", "运镜", "首尾帧",
            "揉眼", "挥手", "打哈欠", "跺脚", "抬头看", "端起", "喝茶", "奔跑", "转身",
            "人物短片", "短剧", "白模", "海报", "主图", "封面", "全景图", "汇总图"
        ]
        let metaScore = metaCues.filter { lower.contains($0) }.count
        let shotScore = concreteShotCues.filter { lower.contains($0) }.count
        if metaScore >= 2 && shotScore == 0 { return true }
        if metaScore >= 1 && (lower.contains("api") || lower.contains("模型") || lower.contains("prompt")) && shotScore == 0 {
            return true
        }
        return false
    }

    func detectScene(for text: String) -> PromptScene {
        let lower = text.lowercased()
        if lower.isEmpty { return .daily }

        // 0. Meta-requirement / workflow / model-tiering design ALWAYS takes precedence over raw model-name keywords!
        if isMetaRequirementRequest(lower) {
            let isPureEngineering = lower.contains("代码") || lower.contains("swift") || lower.contains("react")
                || lower.contains("弹窗") || lower.contains("报错") || lower.contains("重构")
            return isPureEngineering ? .code : .daily
        }

        if lower.contains("seedream") || lower.contains("happywan") || lower.contains("magi") ||
            lower.contains("图生视频") || lower.contains("首帧") || lower.contains("尾帧") ||
            lower.contains("短剧") || lower.contains("分镜") || lower.contains("白模") ||
            lower.contains("镜头") || lower.contains("kalshi") || lower.contains("人物短片") ||
            hasWord(lower, "i2v") || hasWord(lower, "r2v") || hasWord(lower, "omni") {
            let isPureImage = (lower.contains("海报") || lower.contains("主图") || lower.contains("封面") || lower.contains("信息图") || lower.contains("全景图") || lower.contains("汇总图"))
                && !lower.contains("视频") && !lower.contains("镜头") && !lower.contains("happywan") && !lower.contains("动起来")
            return isPureImage ? .image : .aigc
        }
        if lower.contains("调研") || lower.contains("研究") || lower.contains("拆解") ||
            lower.contains("学习一下") || lower.contains("扒一下") || lower.contains("竞品") ||
            lower.contains("twitter") || lower.contains("x上") || lower.contains("依据是什么") ||
            (lower.contains("对比") && (lower.contains("工具") || lower.contains("市场") || lower.contains("打法"))) {
            return .research
        }
        if lower.contains("剪辑") || lower.contains("剪紧") || lower.contains("配音") ||
            lower.contains("配乐") || lower.contains("音效") || hasWord(lower, "bgm") ||
            lower.contains("字幕") || lower.contains("调色") || lower.contains("切片") ||
            lower.contains("访谈") || lower.contains("改片") || lower.contains("seed audio") ||
            lower.contains("声线") || lower.contains("音色") || lower.contains("女声") || lower.contains("男声") ||
            lower.contains("的声音") || lower.contains("片段") || lower.contains("旁白") {
            return .editAudio
        }
        if hasWord(lower, "launch") || lower.contains("发布片") || lower.contains("宣传片") ||
            lower.contains("产品视频") || lower.contains("fomo") || lower.contains("plasma") ||
            lower.contains("功能演示") || lower.contains("hyperframes") || lower.contains("openfilm") {
            return .launch
        }
        if lower.contains("海报") || lower.contains("封面") || lower.contains("主图") ||
            lower.contains("信息图") || lower.contains("汇总图") || lower.contains("全景图") ||
            lower.contains("静帧") || lower.contains("生图") || lower.contains("出图") {
            return .image
        }
        if lower.contains("推文") || lower.contains("文案") || lower.contains("写一") ||
            lower.contains("汇报") || lower.contains("邮件") || hasWord(lower, "ppt") ||
            lower.contains("slides") || lower.contains("文档") || lower.contains("报告") ||
            lower.contains("改写") || lower.contains("润色文") {
            return .writing
        }
        if lower.contains("代码") || lower.contains("插件") || lower.contains("界面") ||
            hasWord(lower, "ui") || lower.contains("前端") || lower.contains("弹窗") ||
            hasWord(lower, "bug") || lower.contains("报错") || lower.contains("重构") ||
            lower.contains("github") || lower.contains("swift") || lower.contains("react") ||
            hasWord(lower, "api") || lower.contains("太丑") || lower.contains("有点卡") ||
            lower.contains("不丝滑") || lower.contains("复制不") {
            return .code
        }
        return .daily
    }

    func detectPolarity(for cleanedText: String, scene: PromptScene, chips: Set<PromptModifierChip>) -> TaskPolarity {
        let lower = cleanedText.lowercased()
        if chips.contains(.keepLocal) { return .revise }
        if scene == .research { return .audit }

        let debugTokens = ["报错", "为什么不", "为什么我", "怎么不", "失败", "没反应", "卡顿", "有点卡", "不够丝滑", "不丝滑", "复制不", "不会跟着", "crash", "bug", "error", "404", "429", "排查", "查看原因"]
        if debugTokens.contains(where: { lower.contains($0) }) {
            return .debug
        }

        let auditTokens = ["学习一下", "拆解", "调研", "扒一下", "依据是什么", "原理", "帮我看一下", "都在里面了吗"]
        if auditTokens.contains(where: { lower.contains($0) }) && !lower.contains("做一个") && !lower.contains("生成") {
            return .audit
        }

        let reviseTokens = ["改一下", "改得", "改成", "改好", "修改", "微调", "优化一下", "剪紧", "其他别动", "其他功能别", "其他镜头别", "保留", "重新生成", "换个", "换成", "太丑", "太大了", "很奇怪", "中间那段"]
        if scene == .editAudio || reviseTokens.contains(where: { lower.contains($0) }) {
            return .revise
        }

        return .create
    }

    private func detectMissingContextGate(for cleanedText: String, scene: PromptScene, polarity: TaskPolarity) -> String? {
        let lower = cleanedText.lowercased()
        let hasDanglingRef = (lower.contains("照着参考") || lower.contains("照这个") || lower.contains("参考片") || lower.contains("这张图") || lower.contains("这个视频") || lower.contains("下面这段"))
            && !lower.contains("http") && !lower.contains("/") && cleanedText.count < 72
        if hasDanglingRef {
            return "若当前会话尚未附带上述参考素材/目标文件路径，请先提示我补充或定位工作区对应文件，严禁脱离真实参考凭空脑补。"
        }
        if polarity == .create && (scene == .launch || scene == .aigc) {
            let hasDuration = extractDurationSeconds(cleanedText) != nil || lower.contains("分钟")
            let hasRatio = lower.contains("16:9") || lower.contains("9:16") || lower.contains("竖屏") || lower.contains("横屏") || lower.contains("1:1")
            if !hasDuration || !hasRatio {
                return "正式生成或写全量代码前，若时长、画幅（默认 16:9）或核心情绪基调尚需拍板，请先用 ≤4 行的确认卡（含你的首推默认值）与我对齐一次。"
            }
        }
        return nil
    }

    /// Hybrid Domain + Full-Catalog Skill Matcher across all installed SKILL.md entries (up to 3 precision skills)
    func matchSpecializedSkills(
        for cleanedText: String,
        scene: PromptScene,
        polarity: TaskPolarity,
        allSkills: [SkillItem],
        byID: [String: SkillItem]
    ) -> [SkillItem] {
        let lower = cleanedText.lowercased()
        var picked: [String] = []

        func pick(_ id: String) {
            if byID[id] != nil && !picked.contains(id) { picked.append(id) }
        }

        // 1. Explicit user skill mention (by slug or display title) always wins first!
        for sk in allSkills where !sk.isSystemBuiltin && sk.id != "prompt-optimizer" {
            if lower.contains(sk.id.lowercased()) {
                pick(sk.id)
            }
        }

        // 2. Domain-curated orchestration routing
        switch scene {
        case .launch:
            if lower.contains("fomo") || hasWord(lower, "leo") || lower.contains("60fps") || lower.contains("60帧") || lower.contains("丝滑") {
                pick("leo-fomo-digital-motion")
            } else if lower.contains("plasma") || lower.contains("实拍蒙太奇") {
                pick("plasma-cinema-launch")
            } else if lower.contains("快剪") || lower.contains("档案") || lower.contains("宣言") {
                pick("archival-montage-launch")
            } else if lower.contains("创始人") && (lower.contains("手机") || lower.contains("iphone") || lower.contains("出镜")) {
                pick("founder-iphone-shoot")
            } else if lower.contains("创始人") || lower.contains("人物档案") {
                pick("founder-archival-montage")
            } else if lower.contains("苹果") || lower.contains("apple") || lower.contains("发布会") {
                pick("apple-product-video")
            } else {
                pick("launch-film-video")
            }
            if lower.contains("机位") || lower.contains("微距") || lower.contains("景深") { pick("cinematic-shot") }
            if lower.contains("openfilm") { pick("openfilm") }
            if lower.contains("音乐") || lower.contains("配乐") || lower.contains("音效") || lower.contains("seed audio") {
                pick("audio-direction-brief")
            }
        case .aigc:
            pick("ai-video-prompt-director")
            if lower.contains("人物短片") || lower.contains("剧情") || lower.contains("叙事") || lower.contains("连贯") {
                pick("aigc-director")
            }
            if lower.contains("定妆") || lower.contains("参考图") || lower.contains("首尾帧") {
                pick("film-reference-stills")
            }
            if lower.contains("白模") { pick("baimo-skills") }
            if lower.contains("短剧") || lower.contains("荒诞") || lower.contains("kalshi") { pick("kalshi-aigc-skit-ad") }
            if lower.contains("动作") || lower.contains("武器") || lower.contains("打斗") { pick("action-showcase-direction") }
            if lower.contains("张力") || lower.contains("冲击") || lower.contains("悬念") { pick("high-tension-shot-design") }
            if polarity == .revise || lower.contains("一致") || lower.contains("漂移") { pick("cross-shot-consistency-audit") }
            pick("ai-video-prompt-preflight")
        case .editAudio:
            if lower.contains("配乐") || lower.contains("配音") || lower.contains("音乐") || lower.contains("音效") || lower.contains("拟音") || lower.contains("seed audio") {
                pick("audio-direction-brief")
                pick("ai-audio-production")
            } else if lower.contains("切片") || lower.contains("访谈") || lower.contains("播客") {
                pick("interview-clip")
            } else if lower.contains("space") {
                pick("space")
            } else if lower.contains("调色") || lower.contains("偏色") || lower.contains("lut") {
                pick("video-color-grading")
            } else {
                pick("video-editing")
            }
        case .image:
            if lower.contains("电影") || lower.contains("定妆") || lower.contains("剧照") {
                pick("film-reference-stills")
            } else {
                pick("apple-product-image")
            }
            if polarity == .revise || lower.contains("修") || lower.contains("局部") || lower.contains("质感") {
                pick("im2-clean-image")
            }
        case .code:
            if lower.contains("复刻") && (lower.contains("网页") || lower.contains("动画") || lower.contains("交互")) {
                pick("reanimate")
            }
            if hasWord(lower, "ui") || lower.contains("界面") || lower.contains("弹窗") || lower.contains("丑") || lower.contains("苹果") || lower.contains("美观") {
                pick("design")
            }
            if lower.contains("动画") || lower.contains("动效") || lower.contains("死板") || lower.contains("互动") {
                pick("disney-animation-rule-skill")
            }
            if lower.contains("过渡") || hasWord(lower, "css") { pick("transitions-dev") }
            if lower.contains("浏览器") || lower.contains("网页") && polarity == .debug { pick("chrome-devtools") }
            if hasWord(lower, "ci") || lower.contains("github actions") { pick("gh-fix-ci") }
            if hasWord(lower, "lcp") || lower.contains("加载慢") { pick("debug-optimize-lcp") }
            if lower.contains("安全") { pick("security-best-practices") }
        case .research:
            if lower.contains("视频") || lower.contains("参考片") || lower.contains("拆解") || lower.contains("分镜") {
                pick("dsh-video-storyboard")
            }
            if lower.contains("x上") || lower.contains("twitter") || lower.contains("推文") || hasWord(lower, "kol") {
                pick("opentwitter")
            }
        case .writing:
            if hasWord(lower, "ppt") || lower.contains("演示") || lower.contains("slides") { pick("gslides") }
            if hasWord(lower, "doc") || lower.contains("google 文档") { pick("gdocs") }
            if lower.contains("邮件") || lower.contains("gmail") { pick("gmail") }
            if lower.contains("对白") || lower.contains("台词") { pick("dialogue") }
            if lower.contains("剧本") || lower.contains("故事") { pick("screenwriting-story-craft") }
        case .daily, .auto:
            if lower.contains("需求") || lower.contains("理清") || lower.contains("方案") || lower.contains("想法") || isMetaRequirementRequest(lower) {
                pick("requirement-brief-builder")
            }
        }

        return Array(picked.prefix(3)).compactMap { byID[$0] }
    }

    /// Rewrites colloquial Mandarin opening fillers into crisp imperative Chinese task phrasing tailored to Polarity & Scene
    private func polishColloquialOpening(_ cleaned: String, scene: PromptScene, polarity: TaskPolarity) -> String {
        var s = cleaned
        let prefixes = [
            "我想让你帮我", "能不能给我", "能不能帮我", "你能不能", "你帮我", "麻烦帮我", "请帮我", "给我把", "帮我把", "给我", "帮我",
            "我现在想", "我想要", "我想", "我觉得现在", "我觉得", "我感觉现在", "我感觉"
        ]
        for p in prefixes {
            if s.hasPrefix(p) {
                s = String(s.dropFirst(p.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ，,：:。"))
                break
            }
        }
        while s.hasSuffix("。") || s.hasSuffix("！") || s.hasSuffix("呀") || s.hasSuffix("啊") {
            s = String(s.dropLast())
        }
        guard !s.isEmpty else { return "" }

        switch polarity {
        case .debug:
            return "请先取证复现并定位根因（禁止盲打补丁），彻底解决以下问题并完成实测验证：\(s)。"
        case .audit:
            return "请保持只读（不擅自建工程或触发付费生成），基于最新核实证据完成以下调研与结构化拆解：\(s)。"
        case .revise:
            switch scene {
            case .aigc:
                return "请按原片微创保真原则（锁定已确认角色/场景与其余镜头不动），使用 Seedream 5.0 Pro 首帧确认 + HappyWan 完成以下局部镜头修改：\(s)。"
            case .launch, .editAudio:
                return "请严格执行原片微创保真（100% 锁定已成立时间轴、影调与未点名段落），仅针对以下目标做增量精修：\(s)。"
            default:
                return "请在严格保留现有正常功能、数据结构与视觉上下文不动的前提下，精准完成以下局部优化：\(s)。"
            }
        case .create:
            switch scene {
            case .daily, .auto:
                return "请针对以下目标做第一性原理推演，直接给出首推决策方案与可执行路径：\(s)。"
            case .code:
                return "请遵循现有工程架构与 Apple 第一性原理设计标准，实现并验证以下功能：\(s)。"
            case .research:
                return "请围绕以下主题做基于最新真实证据的深度调研与拆解：\(s)。"
            case .writing:
                return "请按真人一线实操语感完成以下内容撰写（剔除一切 AI 套话与八股腔）：\(s)。"
            case .launch:
                return "请按零盲盒两步确认标准，规划并制作以下产品发布/动效视频：\(s)。"
            case .aigc:
                return "请按导演分镜流程，采用 Seedream 5.0 Pro（首帧）+ HappyWan（视频生成）双模管线完成以下 AI 视频创作：\(s)。"
            case .editAudio:
                return "请按商业级后期与声画同步标准，执行以下剪辑与音频制作任务：\(s)。"
            case .image:
                return "请按克制编辑感视觉标准，使用 Seedream 5.0 Pro 设计并生成以下高精图像资产：\(s)。"
            }
        }
    }

    /// Builds a direct two-stage Seedream 5.0 Pro + HappyWan model-ready prompt draft when `.modelDirect` is active on a genuine visual shot!
    private func buildModelDirectDraft(
        cleaned: String,
        scene: PromptScene,
        expandedHints: [String],
        chips: Set<PromptModifierChip>
    ) -> (guards: [String], prompt: String) {
        // Strip meta operation instructions ("用 Seedream 和 HappyWan 做个 5 秒", "先给我看首帧") so only pure visual subject enters model prompts
        var coreSubject = cleaned
            .replacingOccurrences(of: #"(?:帮我|给我|请)?用\s*(?:Seedream(?:\s*5\.0\s*Pro)?|HappyWan|MAGI-2|Nano Banana|GPT(?:\s*Image)?)(?:\s*[和与+＋/、]\s*(?:Seedream(?:\s*5\.0\s*Pro)?|HappyWan|MAGI-2|Nano Banana|GPT(?:\s*Image)?))*\s*(?:做个|做一个|生成个|生成一个|拍个|拍一个)?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\d+(?:\.\d+)?\s*(?:秒|s)\s*(?:的)?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "先给我看首帧", with: "")
            .replacingOccurrences(of: "先把首帧弄出来给我看", with: "")
            .replacingOccurrences(of: "的电影感镜头", with: "")
            .replacingOccurrences(of: "的镜头", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ，,。；;"))
        if coreSubject.isEmpty { coreSubject = cleaned }

        let dur = extractDurationSeconds(cleaned) ?? 5.0
        let t1 = String(format: "%.1f", dur * 0.30)
        let t2 = String(format: "%.1f", dur * 0.72)
        let tEnd = String(format: "%.1f", dur)

        let uniqueHints = expandedHints.filter { !$0.contains("4:1") && !$0.contains("负补光") }

        if scene == .image {
            var lines: [String] = []
            lines.append("【Seedream 5.0 Pro 高精生图稿 · 原生 2K (seedream-5-0-pro)】")
            lines.append("主体与构图：\(coreSubject)；采用 9 槽位减法编辑感构图，主体轮廓清晰，四周留足光学呼吸留白。")
            lines.append("光影与材质：单一物理有源主光配合柔和暗部滚降，真实表面微纹理直出（零塑料磨皮、零廉价紫蓝霓虹泛光）。")
            if chips.contains(.englishUI) {
                lines.append("版式文字：画面若含标题/标签一律采用精炼纯英文，SF Pro / Inter 紧凑负字距（-0.03em），平涂锐利无外发光，末尾严禁句号。")
            } else {
                lines.append("去 AI 味红线：严禁发光圆点状态药丸（● LIVE）、赛博斜杠编号（01 //）、彩色胶囊套框与文字外发光，独立标题末尾无句号。")
            }
            for h in uniqueHints { lines.append("风格强化：\(h)。") }
            return (["模型直出", "Seedream 2K", "9槽位减法", "去AI味"], lines.joined(separator: "\n"))
        }

        // Dual-Stage Seedream 5.0 Pro Keyframe + HappyWan I2V Motion Prompt with dynamic duration!
        var lines: [String] = []
        lines.append("【Stage 1 · Seedream 5.0 Pro 首帧生图稿 (seedream-5-0-pro · 原生 2560×1440 2K 16:9)】")
        lines.append("画面与起动蓄势：\(coreSubject)。锁定动作即将发生前 0.1s 的蓄势起动姿态（严禁把动作提前做完或摆呆板正面营业假笑），角色视线真实落向互动目标/道具；若含随镜运动品牌 Logo 直接在首帧画准字形与位置。")
        lines.append("电影光学（防假脸铁律）：单一物理有源主光 + 4:1~6:1 强负补光暗部自然滚降（若有室内白昼窗户，窗外高光保持 +2.5 档柔白过曝，禁窗内外双清金光假 HDR），保留柔和 35mm 胶片颗粒与真实表面微纹理。")
        lines.append("")
        lines.append("【Stage 2 · HappyWan 视频生成稿 (Qwen MaaS: happywan · 1080P I2V · \(tEnd)s)】")
        lines.append("@Image 1 is the first frame locking character appearance, environment layout, and lighting.")
        lines.append("顺时动作因果链（删掉首帧静态复述，严控 80–130 词）：")
        lines.append("- 0.0–\(t1)s（起态→触发）：从首帧蓄势姿态平滑起动，明确施力部位与画面左右方位（frame left / frame right），完成核心触发接触：\(coreSubject)；")
        lines.append("- \(t1)–\(t2)s（物理与神态耦合响应）：呈现接触后的主动作峰值及衣料/发丝/光影/眼神呼吸的自然从属物理响应，不中途突变机位；")
        lines.append("- \(t2)–\(tEnd)s（稳定落定余量）：动作自然收束落定在清晰的剪出帧真值（Ending Truth），预留 ≥0.5s 剪辑余量。")
        lines.append("运镜与保真硬约束：全程单一连续运镜（locked-off 或从第 0 秒贯穿结尾的极慢单一推/跟拍）；Single continuous unbroken take, preserving natural 35mm film grain, subtle skin pores, and soft optical roll-off from the first frame（防磨皮蜡像化与硬锐边）。")
        for h in uniqueHints { lines.append("附加质感约束：\(h)。") }

        return (["双模直出", "Seedream 2K", "HappyWan I2V", "4:1负补光"], lines.joined(separator: "\n"))
    }

    func buildLocalOptimizedPrompt(
        rawInput: String,
        selectedScene: PromptScene,
        outputStyle: PromptOutputStyle = .agentContract,
        chips: Set<PromptModifierChip>,
        excludedSkillIDs: Set<String> = [],
        history: [PromptHistoryEntry] = [],
        format: TriggerFormat,
        allSkills: [SkillItem],
        skillsByID: [String: SkillItem]? = nil
    ) -> CompiledPromptDraft {
        let (cleaned, expandedHints, wasAlreadyOptimized) = normalizeAndExpand(rawInput, history: history)
        let scene = (selectedScene == .auto) ? detectScene(for: cleaned) : selectedScene
        let polarity = detectPolarity(for: cleaned, scene: scene, chips: chips)
        guard !cleaned.isEmpty else {
            return CompiledPromptDraft(
                resolvedScene: scene,
                polarity: polarity,
                outputStyle: outputStyle,
                matchedSkills: [],
                activeSkills: [],
                guards: [],
                prompt: "",
                wasReoptimizedIdempotently: false
            )
        }

        let lookup = skillsByID ?? Dictionary(uniqueKeysWithValues: allSkills.map { ($0.id, $0) })
        let matched = matchSpecializedSkills(for: cleaned, scene: scene, polarity: polarity, allSkills: allSkills, byID: lookup)
        let activeSkills = matched.filter { !excludedSkillIDs.contains($0.id) }
        let isMetaReq = isMetaRequirementRequest(cleaned.lowercased())

        // Safety Guard: NEVER turn a meta requirement / feature / workflow request into a camera shot even if user left `模型直出` toggled ON!
        let effectiveDirect = (outputStyle == .modelDirect) && (scene == .aigc || scene == .image || scene == .launch) && !isMetaReq
        if effectiveDirect {
            let direct = buildModelDirectDraft(cleaned: cleaned, scene: scene, expandedHints: expandedHints, chips: chips)
            var g = direct.guards
            if wasAlreadyOptimized { g.insert("幂等防膨胀", at: 0) }
            return CompiledPromptDraft(
                resolvedScene: scene,
                polarity: polarity,
                outputStyle: .modelDirect,
                matchedSkills: matched,
                activeSkills: activeSkills,
                guards: g,
                prompt: direct.prompt,
                wasReoptimizedIdempotently: wasAlreadyOptimized
            )
        }

        let skillPrefix = activeSkills.isEmpty ? "" : format.format(skills: activeSkills.map(\.id)).trimmingCharacters(in: .whitespaces)
        let rewrittenLead = polishColloquialOpening(cleaned, scene: scene, polarity: polarity)

        var specs: [String] = []
        var guards: [String] = isMetaReq ? ["需求规格"] : [polarity.rawValue]
        if outputStyle == .modelDirect && !effectiveDirect {
            guards.append("自动切Agent")
        }

        // 1. Polarity-specific execution boundary first!
        if polarity == .revise && !isMetaReq {
            specs.append("局部微创锁（refine_existing）：只修改本次明确点名的目标项，严禁擅自改动其余已正常工作的代码、已成立的镜头时间轴、配色或推倒重做")
            guards.append("局部微创锁")
        } else if polarity == .debug {
            specs.append("根因优先：先用最小日志/断点或复现步骤定位真实根因，讲清原因后再实施治本修复，严禁叠打掩盖症状的脆弱补丁")
            guards.append("根因定位")
        } else if polarity == .audit {
            specs.append("只读核验：未获我明确下一步指令前保持只读（不新建工程、不改现有文件、不跑付费生成）")
            guards.append("只读保护")
        }

        for hint in expandedHints {
            if scene == .aigc && (hint.contains("4:1") || hint.contains("负补光")) { continue }
            specs.append(hint)
        }

        // 2. High-signal domain engineering & anti-pitfall contracts
        switch scene {
        case .daily, .auto:
            if isMetaReq {
                specs.append("需求结构化拆解：围绕我的真实诉求，按『核心目标 → 维度/分级规则（含默认推荐与手动可选）→ 已有资源/API 善用策略 → 兼容边界』给出清晰可执行方案，严禁把我的显式诉求覆盖回单一写死模板")
                specs.append("交付与对齐：先呈现简洁方案对照表与关键取舍（Trade-offs），若存在会实质改变架构的缺口，用 ≤4 行确认卡（附推荐默认值）向我确认后直接落地并验证")
                guards.append("用户意图优先")
            } else {
                specs.append("结论先行：首段直接给出你的核心判断与首推方案，随后用精炼要点列出关键取舍（Trade-offs）、潜在坑点与立刻能执行的第一步")
                specs.append("拒绝正确的废话与填空模板：若缺少决定走向的输入，在开头用 ≤4 行确认卡（附默认推荐项）提问对齐")
                guards.append("结论先行")
            }
        case .code:
            if polarity != .debug {
                specs.append("先查现有代码结构与调用链再动手，100% 复用当前技术栈，不引入冗余依赖或破坏既有接口")
            }
            specs.append("涉及 UI/动效时遵循 Apple 第一性原理（减法层级、原生通透磨砂材质、紧凑字距、60/120fps 顺滑阻尼）；交付前必须编译跑通自测并亲眼核验实际渲染画面")
            guards.append("Apple HIG")
            guards.append("编译实测")
        case .research:
            specs.append("联网核实最新真实数据、事实与日期（X/Twitter 数据优先走 6551 opentwitter），严格区分『已核实客观证据』与『分析推断』并附可点击出处")
            specs.append("若属参考片/竞品学习，按『选题钩子 → 空间几何锚点 → 节奏切点 → 技术实现路线 → 配乐声线』5 层提取我方可直接复用的打法")
            guards.append("联网核实")
            guards.append("5层拆解")
        case .writing:
            specs.append("锁定目标受众与一线实操者语感，开门见山给核心判断或事实；彻底剔除『总而言之/不仅如此/赋能/闭环』等 AI 八股腔连接词")
            specs.append("控制段落呼吸感与信息密度，独立大字标题末尾严禁加句号，输出即终稿可直接复制发布")
            guards.append("去AI八股")
        case .launch:
            if polarity == .create || chips.contains(.lookbookGate) {
                specs.append("必过零盲盒两步闸门：动工前先对齐本片独立内容气质，并调用 style_lookbook.py 直发 2–3 张 12x 视觉看板大图供我按格号挑选，列清『网上真实实拍 / Seedream+HappyWan 生成 / 真实 UI / 代码动效』四象限分工后再写代码")
                guards.append("12x看板闸门")
            }
            specs.append("版式与动效铁律：16:9 满屏真实产品界面（严禁虚构假 UI 或死板 PPT 黑底缩窗）；优先采用清爽浅白底/毛玻璃 2D 平面动效与光学滚轮，克制按需点睛真 3D（严禁把普通列表全包成笨重暗黑金属砖块）")
            specs.append("交片四道防火墙：零发光圆点药丸/零外发光/紧凑负字距/标题无句号；片头锁 f0–f1 两帧配 cover.png，全量前先审 ≥960×540 高分试帧，过 video_gate.py 校验并清理中间残留")
            guards.append("清爽2D优先")
            guards.append("video_gate验收")
        case .aigc:
            specs.append("默认双模硬路由（不开盲盒）：先完整读完镜头导演技能，交出镜头表 + 5 项零歧义镜头契约 + Seedream 5.0 Pro（seedream-5-0-pro，原生 2560×1440 2K 16:9 外部 API）首帧预览总览图，经我确认首帧后再提交 HappyWan（Qwen MaaS 直连 happywan / happywan-prime / wan3.0-video，严禁回退 Higgsfield）生成视频")
            specs.append("首帧与 I2V 质量铁律：Seedream 首帧锁动作发生前 0.1s 的起动蓄势姿态与真实视线朝向（单一有源主光 + 4:1~6:1 负补光暗部滚降，禁金光假 HDR 与营业假笑）；HappyWan I2V 稿删掉首帧静态复述，写 80–140 词顺时动作因果链（frame left/right + 单一连续运镜 + 保留原生 2K 胶片颗粒与毛孔防磨皮蜡像化）")
            specs.append("回片验收：预留 ≥0.5s 剪辑余量，回片必跑 post-check / ffmpeg scdet 逐帧突变扫描确认零跳切、动作与人脸/徽章无崩坏后再入库")
            guards.append("Seedream 2K首帧")
            guards.append("HappyWan视频")
            guards.append("防磨皮&零跳切")
        case .editAudio:
            specs.append("声音通道铁律：涉及配乐/拟音/旁白动工前必先过 audio-direction-brief 给首推+备选听感与关键卡点方案；确认后统一走 Higgsfield CLI（seed_audio_1_5 / elevenlabs_music_v2_5 / mirelo_text_to_audio / elevenlabs_v4），永久禁用本地合成假波形或系统机械 TTS")
            specs.append("对齐与响度验收：用 whisper-cli 校验字幕与真实人声起音零偏移（≤±20ms，禁线性估算），纯字卡禁 >0.25s 绝对静音断音，终混按 -14 LUFS / -1.0 dBTP 与 video_gate.py 验收")
            guards.append("Higgsfield真音频")
            guards.append("-14LUFS零偏移")
        case .image:
            specs.append("模型与构图：默认走 Seedream 5.0 Pro（seedream-5-0-pro，原生 2K 外部 API 直连，禁内置 imagegen 与回退 Higgsfield）；采用 9 槽位减法编辑感画布（干净白底或极浅暖灰底优先、主体留足安全呼吸留白）")
            specs.append("去 AI 味排版：全程紧凑负字距（-0.04em ~ -0.01em）、平涂锐利无外发光，严禁发光圆点状态药丸（● LIVE）、赛博斜杠编号（01 //）与句末句号；若是榜单/全景图必先联网核实最新真实数据")
            guards.append("Seedream 2K")
            guards.append("去AI味排版")
        }

        // 3. Explicit user Modifier Chips (honored deterministically in both local & LLM modes!)
        if chips.contains(.lookbookGate) && scene != .launch {
            specs.insert("视觉零盲盒闸门：正式编码或渲染前，先调用 style_lookbook.py 调出 2–3 张 12x 视觉看板大图供我按格号确认调性与版式", at: 0)
            if !guards.contains("12x看板闸门") { guards.append("12x看板闸门") }
        }
        if chips.contains(.keyframeFirst) && scene != .aigc {
            specs.append("首帧先行：任何批量生成或高耗时渲染前，先出 Seedream 5.0 Pro 单张关键帧/高分静帧试样给我确认")
            if !guards.contains("先看首帧") { guards.append("先看首帧") }
        }
        if chips.contains(.deAI) && scene != .image && scene != .launch {
            specs.append("严格去 AI 味：剥离发光状态圆点药丸、全大写等宽眉标、赛博斜杠编号、紫蓝霓虹渐变与文字外发光，独立标题末尾不加句号")
            if !guards.contains("去AI味") { guards.append("去AI味") }
        }
        if chips.contains(.englishUI) {
            specs.append("全英文视觉文案：画面内所有 UI 标签、标题与图表文案统一采用地道克制的纯英文，标题末尾不加句号")
            guards.append("全英文文案")
        }

        if let missingGate = detectMissingContextGate(for: cleaned, scene: scene, polarity: polarity) {
            specs.append(missingGate)
            guards.append("缺口对齐卡")
        }

        var outLines: [String] = []
        if !skillPrefix.isEmpty { outLines.append(skillPrefix) }
        outLines.append(rewrittenLead)
        outLines.append("")
        outLines.append("执行约束与验收边界：")
        for (i, sp) in specs.enumerated() {
            let trimmedSp = sp.trimmingCharacters(in: CharacterSet(charactersIn: "。；; "))
            outLines.append("\(i + 1). \(trimmedSp)。")
        }

        if wasAlreadyOptimized {
            guards.insert("幂等防膨胀", at: 0)
        }

        return CompiledPromptDraft(
            resolvedScene: scene,
            polarity: polarity,
            outputStyle: outputStyle,
            matchedSkills: matched,
            activeSkills: activeSkills,
            guards: guards,
            prompt: outLines.joined(separator: "\n"),
            wasReoptimizedIdempotently: wasAlreadyOptimized
        )
    }

    /// Skill-Driven LLM Rewriter v2.1: preserves voice corrections, polarity, chips, output style, AND enforces strict idempotent anti-bloat ceiling!
    func deepPolishWithLLM(
        rawInput: String,
        draft: CompiledPromptDraft,
        chips: Set<PromptModifierChip>,
        history: [PromptHistoryEntry] = [],
        skillPrefix: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let apiKey = LocalConfigManager.shared.resolveOpenAIKey() else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "PromptOpt", code: 1, userInfo: [NSLocalizedDescriptionKey: "未配置 OPENAI_API_KEY"])))
                }
                return
            }

            let (cleanedInput, expandedHints, wasAlreadyOptimized) = self.normalizeAndExpand(rawInput, history: history)
            let antiBloatRule = wasAlreadyOptimized
                ? "\n【防递归膨胀最高红线】：检测到用户粘入的是已经润色/结构化过的 Prompt！已为你剥离旧外壳还原出纯粹核心意图。严禁叠床架屋再套多层导语或扩写长篇大论！必须收敛去重，全文总字数严格控制在 150–260 字以内（绝不允许比原输入更长）！"
                : "\n【篇幅密度铁律】：保持高信息密度，全文总字数严格控制在 140–280 字以内，绝不把一句简单需求水成冗长多段八股文。"

            var domainSkillContext = ""
            for sk in draft.activeSkills {
                if let content = try? String(contentsOfFile: sk.filePath, encoding: .utf8) {
                    let excerpt = String(content.prefix(1350))
                    domainSkillContext += "\n--- Matched Local Skill: \(sk.id) ---\n\(excerpt)\n"
                }
            }

            let extraSys = LocalConfigManager.shared.promptProfile.extra_system_prompt ?? ""
            let optimizerSkill = self.promptOptimizerSkillBody
            let chipList = chips.map(\.rawValue).sorted().joined(separator: "、")
            let outputModeInstruction: String = {
                let isMetaReq = self.isMetaRequirementRequest(cleanedInput.lowercased())
                if draft.outputStyle == .modelDirect && !isMetaReq && (draft.resolvedScene == .aigc || draft.resolvedScene == .image || draft.resolvedScene == .launch) {
                    if draft.resolvedScene == .image {
                        return "当前为【模型直出稿】模式：请直接输出一段可直接喂给生图模型的纯净提示词（含主体构图、单一有源光路与真实微纹理、紧凑留白排版与去 AI 味红线），剥离『用某模型做』『先给我看』等操作元话语与 8K/masterpiece 等废词。若用户原话实际是在提产品/功能/工作流需求而非画具体画面，严禁脑补画面，请自动改按【Agent 需求执行指令】输出！"
                    }
                    return """
                    当前为【模型直出稿（首帧 + 视频双联稿）】模式（仅当用户输入明确描述具体画面/镜头时生效；若用户原话实际是产品/工作流/模型分级需求，严禁脑补摄影镜头，请立即自动改按【Agent 需求执行指令】输出！）：
                    - 剥离一切『用某模型做』『先给我看首帧』等操作说明与 8K/cinematic/masterpiece/no blur 等 6 类空话，按用户原话真实时长切分：
                    1) `【Stage 1 · 首帧生图稿 (2K 16:9)】`：具体写出主体材质外观、动作发生前 0.1s 的起动蓄势姿态与真实视线落点、空间前后景层次、单一物理有源主光 + 4:1 负补光暗部滚降与 35mm 胶片微纹理。
                    2) `【Stage 2 · 视频生成稿 (1080P I2V)】`：首行写 `@Image 1 is the first frame locking character appearance, environment, and lighting.`；随后用高密度英文（85–130 词，绝不重复描述首帧静态外观）按真实时长分拍写清 `起态 → 触发 → 耦合响应 → 稳定末态`，方位用 `frame left / frame right`，单一连续运镜，末尾锁 `Single continuous unbroken take, preserving natural 35mm film grain.`
                    """
                } else {
                    return """
                    当前为【Agent 执行契约 Prompt】模式：
                    - 【用户原话主权最高】：你必须先独立读懂用户的真实核心意图！若用户是在提产品需求、工作流优化、模型分级选型或善用已有 API（如 Nano Banana / GPT 等），严禁被任何旧默认模板绑架，严禁反向写死用户明确反对的单一模型，更严禁脑补摄影镜头！
                    - 针对需求/方案类输入：按『1 句核心目标 + 3–4 条结构化功能/分级/资源利用拆解 + 兼容边界 + 交付物与验收标准』精炼重写。
                    - 针对实际开发/创作/局部修改输入：严格遵守任务极性 `\(draft.polarity.rawValue)` 与用户显式勾选的修饰开关：`\(chipList.isEmpty ? "无额外开关" : chipList)`。
                    - 若已给定技能路由前缀 `\(skillPrefix)` 且与真实意图相符，保留在第一行（若路由明显误判则不强挂）。
                    - 直接输出最终可直接粘贴发送给 AI Agent 的成品中文 Prompt 正文，不要包裹 ``` 代码块，不要任何前后解释语，绝对禁止 `[填写...]` 占位符。
                    """
                }
            }()

            let systemPrompt = """
            \(optimizerSkill)

            【用户个人工作流习惯补充】
            \(extraSys)

            【当前任务匹配的本机专项 Skill 参考】
            \(domainSkillContext.isEmpty ? "（通用任务，无额外专项 Skill）" : domainSkillContext)

            【本次输出形态与硬约束】
            \(outputModeInstruction)
            \(antiBloatRule)
            """

            let hintsBlock = expandedHints.isEmpty ? "无" : expandedHints.joined(separator: "；")
            let userContent = """
            任务赛道：\(draft.resolvedScene.rawValue)
            任务极性：\(draft.polarity.rawValue)
            输出模式：\(draft.outputStyle.rawValue)
            用户勾选修饰标签：\(chipList.isEmpty ? "无" : chipList)
            用户口语原话（已做同音词纠偏）：\(cleanedInput)
            命中的个人语境翻译：\(hintsBlock)

            本地规则编译器生成的基线参考（请在此基础上把任务描述重写得更具体、自然、直击痛点，同时完整保留其中的模型路由、芯片开关与防坑硬边界）：
            \(draft.prompt)
            """

            let primaryModel = LocalConfigManager.shared.appConfig.deep_polish_model ?? "gpt-6.2-astra"
            let fallbackModel = "gpt-6.2-sol"

            func send(model: String, allowFallback: Bool) {
                var body: [String: Any] = [
                    "model": model,
                    "messages": [
                        ["role": "system", "content": systemPrompt],
                        ["role": "user", "content": userContent]
                    ]
                ]
                // Only legacy non-reasoning models accept custom temperature; gpt-5/6 & o-series reject it.
                if model.hasPrefix("gpt-4") || model.hasPrefix("gpt-3") {
                    body["temperature"] = 0.25
                }

                guard let url = URL(string: "https://api.openai.com/v1/chat/completions"),
                      let jsonData = try? JSONSerialization.data(withJSONObject: body) else { return }

                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 45
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = jsonData

                URLSession.shared.dataTask(with: req) { data, _, error in
                    func fail(_ msg: String) {
                        if allowFallback && model != fallbackModel {
                            send(model: fallbackModel, allowFallback: false)
                        } else {
                            DispatchQueue.main.async {
                                completion(.failure(NSError(domain: "PromptOpt", code: 3, userInfo: [NSLocalizedDescriptionKey: msg])))
                            }
                        }
                    }
                    if let error = error {
                        fail(error.localizedDescription)
                        return
                    }
                    guard let data = data,
                          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        fail("润色响应解析失败")
                        return
                    }
                    if let apiErr = root["error"] as? [String: Any] {
                        let m = (apiErr["message"] as? String) ?? "未知错误"
                        fail("\(model)：\(String(m.prefix(80)))")
                        return
                    }
                    guard let choices = root["choices"] as? [[String: Any]],
                          let msg = choices.first?["message"] as? [String: Any] else {
                        fail("润色响应解析失败")
                        return
                    }
                    var content: String = ""
                    if let s = msg["content"] as? String {
                        content = s
                    } else if let parts = msg["content"] as? [[String: Any]] {
                        content = parts.compactMap { $0["text"] as? String }.joined()
                    }
                    content = content.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !content.isEmpty else {
                        fail("模型返回为空")
                        return
                    }
                    if content.hasPrefix("```") {
                        let lines = content.components(separatedBy: .newlines)
                        if lines.count >= 3 {
                            content = lines.dropFirst().dropLast().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    let finalContent = content
                    DispatchQueue.main.async {
                        completion(.success(finalContent))
                    }
                }.resume()
            }

            send(model: primaryModel, allowFallback: true)
        }
    }
}

// MARK: - Optional Custom Mascot Sprite Loader (~/.config/skill-prompt-helper/mascot/)

enum MascotPose: String {
    case idle = "pose_idle"
    case laugh = "pose_laugh"
    case offer = "pose_offer"
}

enum MascotTrack: String, CaseIterable {
    case idle = "loop"
    case hover = "loop_hover"
    case poke = "loop_poke"
    case celebrate = "loop_celebrate"
    case sleepy = "loop_sleepy"
    case angry = "loop_angry"
}

enum PetBodyZone {
    case head
    case belly
    case butt
}

enum EdgePeekSide {
    case none
    case left
    case right
}

final class MascotSprites {
    static let shared = MascotSprites()

    let idleCG: CGImage?
    let laughCG: CGImage?
    let offerCG: CGImage?
    let menubarIcon: NSImage?
    private let framesLock = NSLock()
    private var _tracks: [MascotTrack: [CGImage]] = [:]

    var loopFrames: [CGImage] {
        framesLock.lock()
        defer { framesLock.unlock() }
        return _tracks[.idle] ?? []
    }
    var loopFrameCount: Int {
        frameCount(for: .idle)
    }

    func frameCount(for track: MascotTrack) -> Int {
        framesLock.lock()
        defer { framesLock.unlock() }
        return _tracks[track]?.count ?? 0
    }

    var trackSummary: String {
        framesLock.lock()
        defer { framesLock.unlock() }
        return MascotTrack.allCases.map { "\($0.rawValue)=\(_tracks[$0]?.count ?? 0)" }.joined(separator: ",")
    }

    var hasCustomMascot: Bool {
        idleCG != nil || loopFrameCount > 0 || hasLoopFiles
    }
    private let hasLoopFiles: Bool

    private static let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Decodes & pre-bakes directly into QuartzCore's native BGRA8888 premultipliedFirst sRGB format so CALayer never runs CMS color conversion on main thread
    private static func decodeNativeCALayerCGImage(at url: URL, maxPixel: Int = 240) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let raw = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) ??
                CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        let w = raw.width
        let h = raw.height
        guard w > 0, h > 0 else { return raw }
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: srgbSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return raw
        }
        ctx.interpolationQuality = .high
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? raw
    }

    private static func decodeTrackURLs(_ urls: [URL], maxPixel: Int = 228) -> [CGImage] {
        guard !urls.isEmpty else { return [] }
        let count = urls.count
        let buffer = UnsafeMutablePointer<CGImage?>.allocate(capacity: count)
        buffer.initialize(repeating: nil, count: count)
        DispatchQueue.concurrentPerform(iterations: count) { idx in
            buffer[idx] = Self.decodeNativeCALayerCGImage(at: urls[idx], maxPixel: maxPixel)
        }
        var decoded: [CGImage] = []
        decoded.reserveCapacity(count)
        for i in 0..<count {
            if let cg = buffer[i] { decoded.append(cg) }
        }
        buffer.deinitialize(count: count)
        buffer.deallocate()
        return decoded
    }

    private init() {
        let externalDir = LocalConfigManager.shared.mascotDir
        func resolveURL(_ name: String) -> URL? {
            let extPath = "\(externalDir)/\(name).png"
            if FileManager.default.fileExists(atPath: extPath) {
                return URL(fileURLWithPath: extPath)
            }
            if let resURL = Bundle.main.resourceURL?.appendingPathComponent("\(name).png"),
               FileManager.default.fileExists(atPath: resURL.path) {
                return resURL
            }
            return nil
        }
        self.idleCG = resolveURL("pose_idle").flatMap { Self.decodeNativeCALayerCGImage(at: $0, maxPixel: 272) }
        self.laughCG = resolveURL("pose_laugh").flatMap { Self.decodeNativeCALayerCGImage(at: $0, maxPixel: 272) }
        self.offerCG = resolveURL("pose_offer").flatMap { Self.decodeNativeCALayerCGImage(at: $0, maxPixel: 272) }
        self.menubarIcon = resolveURL("menubar_color").flatMap { NSImage(contentsOf: $0) }

        var urlsByTrack: [MascotTrack: [URL]] = [:]
        for track in MascotTrack.allCases {
            let folder = track.rawValue
            let candidateDirs: [URL] = [
                URL(fileURLWithPath: "\(externalDir)/\(folder)"),
                Bundle.main.resourceURL?.appendingPathComponent(folder)
            ].compactMap { $0 }

            for dir in candidateDirs {
                if let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    let sorted = list
                        .filter { $0.pathExtension.lowercased() == "png" && $0.lastPathComponent.hasPrefix("loop_") }
                        .sorted { $0.lastPathComponent < $1.lastPathComponent }
                    if !sorted.isEmpty {
                        urlsByTrack[track] = sorted
                        break
                    }
                }
            }
        }
        self.hasLoopFiles = !urlsByTrack.isEmpty

        if !urlsByTrack.isEmpty {
            let decodeAll = { [weak self] in
                var loaded: [MascotTrack: [CGImage]] = [:]
                for track in MascotTrack.allCases {
                    if let urls = urlsByTrack[track] {
                        loaded[track] = Self.decodeTrackURLs(urls, maxPixel: 228)
                    }
                }
                guard let self = self else { return }
                self.framesLock.lock()
                self._tracks = loaded
                self.framesLock.unlock()
            }
            if CommandLine.arguments.contains("--self-test") {
                decodeAll()
            } else {
                if let firstIdle = urlsByTrack[.idle]?.first,
                   let cg = Self.decodeNativeCALayerCGImage(at: firstIdle, maxPixel: 228) {
                    self._tracks[.idle] = [cg]
                }
                DispatchQueue.global(qos: .userInitiated).async(execute: decodeAll)
            }
        }
    }

    func cgImage(for pose: MascotPose) -> CGImage? {
        switch pose {
        case .idle: return idleCG
        case .laugh: return laughCG ?? idleCG
        case .offer: return offerCG ?? idleCG
        }
    }

    func videoFrame(for track: MascotTrack = .idle, at time: TimeInterval, fps: Double = 18.0, oneShot: Bool = false) -> CGImage? {
        framesLock.lock()
        let arr = _tracks[track] ?? _tracks[.idle] ?? []
        let count = arr.count
        guard count > 0 else {
            framesLock.unlock()
            return idleCG
        }
        let rawIdx = max(0, Int(floor(time * fps)))
        let idx = oneShot ? min(count - 1, rawIdx) : (rawIdx % count)
        let img = arr[idx]
        framesLock.unlock()
        return img
    }
}

// MARK: - Dedicated Lightweight QuickLook & Pet State (Zero Cross-Panel SwiftUI Re-renders)

final class QuickLookModel: ObservableObject {
    @Published var skill: SkillItem? = nil
}

final class PetAnimatorController {
    static let hoverQuips = [
        "看啥？别盯我屁股…",
        "双指滚轮能在我身上撸龙",
        "拍拍屁股，随时开干",
        "点我挑 Skill · ⌥点不同部位有彩蛋"
    ]
    static let headQuips = [
        "摸头长不高啦…",
        "脑瓜里装了 115 个 Skill",
        "再撸两下本龙要犯困了…"
    ]
    static let bellyQuips = [
        "噗！奶油肚是软胶做的！",
        "别戳肚皮，全是干货 Prompt",
        "咳…刚在思考第一性原理"
    ]
    static let buttQuips = [
        "啪！圆屁股手感 Q 弹吧？",
        "没抠！本龙只是在热身",
        "再拍屁股要按 Token 收费了"
    ]
    static let rubQuips = [
        "嗯～再往下搓两下…",
        "手法专业，这波舒服了",
        "呼噜呼噜…好爽别停"
    ]
    static let angryQuips = [
        "戳够5下了！本龙生气跺脚了！",
        "够了啊！再戳把你写成八股文！",
        "气鼓鼓！快拿大白话来哄我！"
    ]

    var isHovering: Bool = false {
        didSet {
            if isHovering && !oldValue {
                hoverEnterTime = Date().timeIntervalSinceReferenceDate
                hoverQuipIndex = (hoverQuipIndex + 1) % Self.hoverQuips.count
            }
            onStateChanged?()
        }
    }
    var isDropTargeting: Bool = false { didSet { onStateChanged?() } }
    var isDragging: Bool = false { didSet { onStateChanged?() } }
    var isPanelOpen: Bool = false { didSet { onStateChanged?() } }
    var edgePeekSide: EdgePeekSide = .none { didSet { onStateChanged?() } }
    /// 0 = fully out on screen, 1 = tucked 52% into screen edge peeking out
    var edgePeekProgress: CGFloat = 0.0
    /// Horizontal shift (pt) & tilt (deg) when tracking a nearby cursor
    var cursorShiftX: CGFloat = 0.0
    var cursorLeanDeg: Double = 0.0

    var dragTiltDegrees: Double = 0.0
    var hoverEnterTime: TimeInterval = 0
    var landStartTime: TimeInterval = -10
    var jellyBellyStartTime: TimeInterval = -10
    var headSquishStartTime: TimeInterval = -10
    var rubImpulseTime: TimeInterval = -10
    var rubPhase: Double = 0.0
    var pokeStartTime: TimeInterval = -10
    var sleepyStartTime: TimeInterval = -10
    var angryStartTime: TimeInterval = -10
    var celebrateStartTime: TimeInterval = -10

    var speechText: String? = nil { didSet { onBubbleChanged?() } }
    var clipboardOfferText: String? = nil { didSet { onBubbleChanged?() } }
    var multiSelectedCount: Int = 0 { didSet { onBubbleChanged?() } }

    private var hoverQuipIndex: Int = 0
    private var zoneQuipCounter: Int = 0

    var onStateChanged: (() -> Void)?
    var onBubbleChanged: (() -> Void)?

    func nextQuip(from pool: [String]) -> String {
        guard !pool.isEmpty else { return "" }
        let q = pool[zoneQuipCounter % pool.count]
        zoneQuipCounter += 1
        return q
    }

    var isClipboardOfferActive: Bool {
        clipboardOfferText != nil && !isDropTargeting
    }

    var activeBubbleText: String? {
        if isDropTargeting { return "松手投喂 → 秒转高精 Prompt" }
        if clipboardOfferText != nil { return "✦ 点我转高精 Prompt" }
        if let s = speechText { return s }
        if multiSelectedCount > 0 && !isPanelOpen { return "已选 \(multiSelectedCount) 项" }
        if isHovering && !isPanelOpen && !isDragging && edgePeekProgress < 0.35 && MascotSprites.shared.hasCustomMascot {
            return Self.hoverQuips[hoverQuipIndex % Self.hoverQuips.count]
        }
        return nil
    }
}

// MARK: - Store

final class SkillStore: ObservableObject {
    @Published var allSkills: [SkillItem] = [] {
        didSet {
            skillsByID = Dictionary(uniqueKeysWithValues: allSkills.map { ($0.id, $0) })
            rebuildFilteredSkills()
            rebuildLocalPromptImmediately()
        }
    }
    private(set) var skillsByID: [String: SkillItem] = [:]
    @Published private(set) var filteredSkills: [SkillItem] = []
    @Published private(set) var visibleSkillCount: Int = 0

    @Published var panelMode: PanelMode = .local
    @Published var searchText: String = "" {
        didSet {
            selectedIndex = 0
            rebuildFilteredSkills()
            if panelMode == .online { scheduleOnlineSearch() }
        }
    }
    @Published var selectedCategory: SkillCategory = .all {
        didSet {
            selectedIndex = 0
            rebuildFilteredSkills()
        }
    }
    @Published var triggerFormat: TriggerFormat {
        didSet {
            UserDefaults.standard.set(triggerFormat.rawValue, forKey: "sf_trigger_format")
            rebuildLocalPromptImmediately()
        }
    }
    @Published var includeBuiltins: Bool {
        didSet {
            UserDefaults.standard.set(includeBuiltins, forKey: "sf_include_builtins")
            selectedIndex = 0
            rebuildFilteredSkills()
        }
    }
    @Published var autoCloseOnCopy: Bool {
        didSet { UserDefaults.standard.set(autoCloseOnCopy, forKey: "sf_auto_close") }
    }
    @Published var isPanelPinned: Bool = false
    @Published var isPanelOpen: Bool = false {
        didSet { petAnimator.isPanelOpen = isPanelOpen }
    }
    @Published var showFloatingPet: Bool {
        didSet {
            UserDefaults.standard.set(showFloatingPet, forKey: "sf_show_pill")
            onPetVisibilityChanged?(showFloatingPet)
        }
    }
    @Published var clipboardSenseEnabled: Bool {
        didSet {
            UserDefaults.standard.set(clipboardSenseEnabled, forKey: "sf_clip_sense")
            if !clipboardSenseEnabled { petAnimator.clipboardOfferText = nil }
        }
    }
    var lastInternalClipboardCount: Int = NSPasteboard.general.changeCount
    private var lastPokeTimestamp: TimeInterval = 0
    private var pokeComboCount: Int = 0
    private var rubAccumulated: CGFloat = 0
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
        didSet {
            UserDefaults.standard.set(Array(pinnedIDs), forKey: "sf_pinned_ids")
            rebuildFilteredSkills()
        }
    }
    @Published var recentIDs: [String] {
        didSet {
            UserDefaults.standard.set(recentIDs, forKey: "sf_recent_ids")
            if selectedCategory == .favorites { rebuildFilteredSkills() }
        }
    }
    @Published var multiSelectedIDs: [String] = [] {
        didSet { petAnimator.multiSelectedCount = multiSelectedIDs.count }
    }
    @Published var selectedIndex: Int = 0
    @Published var keyboardScrollTrigger: Int = 0
    @Published var inspectedSkill: SkillItem? = nil
    @Published var hoveredSkill: SkillItem? = nil
    @Published var toastMessage: String? = nil
    @Published var focusSearchTrigger: Int = 0
    @Published var focusPromptTrigger: Int = 0

    // Online GitHub search & sync state
    @Published var onlineResults: [GitHubRepoResult] = []
    @Published var isSearchingOnline: Bool = false
    @Published var onlineError: String? = nil
    @Published var isSyncingGitHub: Bool = false
    @Published var pullingRepoIDs: Set<Int> = []
    private var onlineDebounceWork: DispatchWorkItem?

    // Prompt Optimizer v2.0 state (cached local draft + dual output style + interactive skill pills + history + async LLM polish)
    @Published var promptRawInput: String = "" {
        didSet {
            aiPolishedPrompt = nil
            scheduleLocalDraftRebuild()
            scheduleAutoAIPolish()
        }
    }
    @Published var promptScene: PromptScene = .auto {
        didSet {
            aiPolishedPrompt = nil
            rebuildLocalPromptImmediately()
            scheduleAutoAIPolish()
            if panelMode == .optimizer {
                focusPromptTrigger += 1
            }
        }
    }
    @Published var promptOutputStyle: PromptOutputStyle = .agentContract {
        didSet {
            aiPolishedPrompt = nil
            rebuildLocalPromptImmediately()
            scheduleAutoAIPolish()
        }
    }
    @Published var promptChips: Set<PromptModifierChip> = [] {
        didSet {
            aiPolishedPrompt = nil
            rebuildLocalPromptImmediately()
            scheduleAutoAIPolish()
        }
    }
    @Published var excludedOptimizerSkillIDs: Set<String> = [] {
        didSet {
            aiPolishedPrompt = nil
            rebuildLocalPromptImmediately()
            scheduleAutoAIPolish()
        }
    }
    @Published var promptHistory: [PromptHistoryEntry] = []
    @Published private(set) var cachedLocalDraft: CompiledPromptDraft = .empty
    @Published var autoAIPolishEnabled: Bool = true
    @Published var aiPolishedPrompt: String? = nil
    @Published var isPolishingPrompt: Bool = false
    private var localDraftDebounceWork: DispatchWorkItem?
    private var polishDebounceWork: DispatchWorkItem?
    private var isReloadingInBackground: Bool = false

    // Decoupled hardware-accelerated mascot controller (never triggers SwiftUI SkillPickerView re-renders!)
    let petAnimator = PetAnimatorController()
    let quickLookModel = QuickLookModel()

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
        self.clipboardSenseEnabled = UserDefaults.standard.object(forKey: "sf_clip_sense") as? Bool ?? true
        let savedScale = UserDefaults.standard.string(forKey: "sf_pet_scale") ?? PetScalePreset.standard.rawValue
        self.petScale = PetScalePreset(rawValue: savedScale) ?? .standard
        let savedHotkey = UserDefaults.standard.string(forKey: "sf_hotkey_preset") ?? HotkeyPreset.optSpace.rawValue
        self.hotkeyPreset = HotkeyPreset(rawValue: savedHotkey) ?? .optSpace
        self.pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: "sf_pinned_ids") ?? [])
        self.recentIDs = UserDefaults.standard.stringArray(forKey: "sf_recent_ids") ?? []
        if let histData = UserDefaults.standard.data(forKey: "sf_prompt_history"),
           let decoded = try? JSONDecoder().decode([PromptHistoryEntry].self, from: histData) {
            self.promptHistory = decoded
        }
        reloadSkillsSync()
    }

    func reloadSkillsSync() {
        let scanned = SkillScanner.scanAll()
        self.allSkills = scanned
    }

    func reloadSkillsAsync() {
        guard !isReloadingInBackground else { return }
        isReloadingInBackground = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let scanned = SkillScanner.scanAll()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isReloadingInBackground = false
                if scanned != self.allSkills {
                    self.allSkills = scanned
                }
            }
        }
    }

    func switchMode(_ mode: PanelMode) {
        panelMode = mode
        inspectedSkill = nil
        selectedIndex = 0
        if mode == .online && onlineResults.isEmpty { runOnlineSearchNow() }
        if mode == .optimizer {
            focusPromptTrigger += 1
        } else {
            focusSearchTrigger += 1
        }
    }

    func jumpToOptimizer(with skill: SkillItem) {
        inspectedSkill = nil
        panelMode = .optimizer
        if promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            promptRawInput = "用 \(skill.id) 帮我处理："
        }
        focusPromptTrigger += 1
    }

    @discardableResult
    func pasteClipboardIntoCurrentInput(replaceAll: Bool = false) -> Bool {
        guard let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty else {
            showToast("剪贴板暂无可粘贴的文本")
            return false
        }
        if panelMode == .optimizer {
            let trimmedCur = promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let shouldReplace = replaceAll
                || trimmedCur.isEmpty
                || PromptOptimizerService.shared.isLikelyAlreadyOptimized(clip)
                || (!trimmedCur.isEmpty && clip.contains(trimmedCur))
            if shouldReplace {
                promptRawInput = clip
            } else {
                let sep = promptRawInput.hasSuffix("\n") || promptRawInput.hasSuffix(" ") ? "" : " "
                promptRawInput += sep + clip
            }
            focusPromptTrigger += 1
        } else {
            searchText = clip
            focusSearchTrigger += 1
        }
        return true
    }

    private func scheduleLocalDraftRebuild() {
        localDraftDebounceWork?.cancel()
        if promptRawInput.isEmpty {
            rebuildLocalPromptImmediately()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.rebuildLocalPromptImmediately()
        }
        localDraftDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045, execute: work)
    }

    func rebuildLocalPromptImmediately() {
        localDraftDebounceWork?.cancel()
        cachedLocalDraft = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: promptRawInput,
            selectedScene: promptScene,
            outputStyle: promptOutputStyle,
            chips: promptChips,
            excludedSkillIDs: excludedOptimizerSkillIDs,
            history: promptHistory,
            format: triggerFormat,
            allSkills: allSkills,
            skillsByID: skillsByID
        )
    }

    var optimizedPromptResult: CompiledPromptDraft {
        let base = cachedLocalDraft
        if let polished = aiPolishedPrompt, !polished.isEmpty {
            return CompiledPromptDraft(
                resolvedScene: base.resolvedScene,
                polarity: base.polarity,
                outputStyle: base.outputStyle,
                matchedSkills: base.matchedSkills,
                activeSkills: base.activeSkills,
                guards: base.guards,
                prompt: polished,
                wasReoptimizedIdempotently: base.wasReoptimizedIdempotently
            )
        }
        return base
    }

    func togglePromptChip(_ chip: PromptModifierChip) {
        if promptChips.contains(chip) { promptChips.remove(chip) } else { promptChips.insert(chip) }
    }

    func toggleOptimizerSkill(_ id: String) {
        if excludedOptimizerSkillIDs.contains(id) {
            excludedOptimizerSkillIDs.remove(id)
        } else {
            excludedOptimizerSkillIDs.insert(id)
        }
    }

    func restoreHistoryEntry(_ entry: PromptHistoryEntry) {
        if let st = PromptOutputStyle(rawValue: entry.styleRaw) {
            promptOutputStyle = st
        }
        promptRawInput = entry.rawInput
        aiPolishedPrompt = entry.finalPrompt
        polishDebounceWork?.cancel()
    }

    private func recordPromptHistory(raw: String, finalPrompt: String, scene: PromptScene, style: PromptOutputStyle) {
        let trimmedRaw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRaw.isEmpty, !finalPrompt.isEmpty else { return }
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        let entry = PromptHistoryEntry(
            id: UUID().uuidString,
            rawInput: trimmedRaw,
            finalPrompt: finalPrompt,
            sceneRaw: scene.rawValue,
            styleRaw: style.rawValue,
            timeLabel: df.string(from: Date())
        )
        var list = promptHistory.filter { $0.rawInput != trimmedRaw || $0.styleRaw != style.rawValue }
        list.insert(entry, at: 0)
        if list.count > 10 { list = Array(list.prefix(10)) }
        promptHistory = list
        if let encoded = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(encoded, forKey: "sf_prompt_history")
        }
    }

    private func scheduleAutoAIPolish() {
        polishDebounceWork?.cancel()
        let trimmed = promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard autoAIPolishEnabled, trimmed.count >= 4, LocalConfigManager.shared.resolveOpenAIKey() != nil else { return }
        // Exact Fixed-Point Fast Path: if user pasted an exact previously-copied finalPrompt without edits, return it verbatim with 0 bloat & 0 API tokens!
        if promptChips.isEmpty,
           let exactHit = promptHistory.first(where: {
               $0.styleRaw == promptOutputStyle.rawValue &&
               $0.finalPrompt.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
           }) {
            aiPolishedPrompt = exactHit.finalPrompt
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.runDeepPolish(silent: true)
        }
        polishDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72, execute: work)
    }

    func runDeepPolish(silent: Bool = false) {
        let raw = promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !isPolishingPrompt else { return }
        rebuildLocalPromptImmediately()
        let local = cachedLocalDraft
        let prefix = local.activeSkills.isEmpty ? "" : triggerFormat.format(skills: local.activeSkills.map(\.id)).trimmingCharacters(in: .whitespaces)
        let snapshotInput = raw
        let snapshotScene = promptScene
        let snapshotStyle = promptOutputStyle
        let snapshotChips = promptChips
        let snapshotExcluded = excludedOptimizerSkillIDs
        let snapshotHistory = promptHistory
        isPolishingPrompt = true
        PromptOptimizerService.shared.deepPolishWithLLM(
            rawInput: raw,
            draft: local,
            chips: snapshotChips,
            history: snapshotHistory,
            skillPrefix: prefix
        ) { [weak self] res in
            guard let self = self else { return }
            self.isPolishingPrompt = false
            // Discard stale response if user changed input, chips, style, or toggled skills!
            guard self.promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines) == snapshotInput,
                  self.promptScene == snapshotScene,
                  self.promptOutputStyle == snapshotStyle,
                  self.promptChips == snapshotChips,
                  self.excludedOptimizerSkillIDs == snapshotExcluded else { return }
            switch res {
            case .success(let polished):
                self.aiPolishedPrompt = polished
                if !silent { self.showToast("已由 prompt-optimizer v2 精修") }
            case .failure(let err):
                if !silent { self.showToast("润色失败：\(err.localizedDescription)") }
            }
        }
    }

    func copyOptimizedPrompt() {
        rebuildLocalPromptImmediately()
        let res = optimizedPromptResult
        let out = res.prompt
        guard !promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("请先输入你的口语想法")
            return
        }
        recordPromptHistory(raw: promptRawInput, finalPrompt: out, scene: res.resolvedScene, style: res.outputStyle)
        writeClipboard(out)
        showToast(res.outputStyle == .modelDirect ? "已复制 Seedream+HappyWan 模型稿" : "已复制优化后的 Prompt")
        triggerCelebration(speech: res.outputStyle == .modelDirect ? "双模提示词好啦！" : "Prompt 好了")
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
            self.reloadSkillsAsync()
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
                self.reloadSkillsAsync()
                self.showToast(linked > 0 ? "已拉取并接入 \(linked) 个 Skill" : "仓库已克隆到 ~/.agents/skills/_github")
                self.triggerCelebration(speech: "拉取成功")
            case .failure(let err):
                self.showToast(err.localizedDescription)
            }
        }
    }

    private func rebuildFilteredSkills() {
        let base = includeBuiltins ? allSkills : allSkills.filter { !$0.isSystemBuiltin }
        visibleSkillCount = base.count
        var list = base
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
            filteredSkills = list
            return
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
        filteredSkills = list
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
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.celebrateStartTime = now
        petAnimator.speechText = speech
        petAnimator.onStateChanged?()
        let dur: TimeInterval = MascotSprites.shared.frameCount(for: .celebrate) > 0 ? 3.85 : 1.65
        DispatchQueue.main.asyncAfter(deadline: .now() + dur) { [weak self] in
            guard let self = self, self.petAnimator.celebrateStartTime == now else { return }
            self.petAnimator.speechText = nil
        }
    }

    func triggerSassyPoke(zone: PetBodyZone = .butt, customSpeech: String? = nil) {
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.clipboardOfferText = nil

        if now - lastPokeTimestamp < 2.5 {
            pokeComboCount += 1
        } else {
            pokeComboCount = 1
        }
        lastPokeTimestamp = now

        // 5-poke combo triggers S05 Grumpy Tantrum Stomp!
        if pokeComboCount >= 5 {
            pokeComboCount = 0
            triggerAngryTantrum(customSpeech: customSpeech)
            return
        }

        let comboBadge = pokeComboCount >= 3 ? " (连戳×\(pokeComboCount))" : ""
        let msg: String
        switch zone {
        case .head:
            petAnimator.headSquishStartTime = now
            msg = (customSpeech ?? petAnimator.nextQuip(from: PetAnimatorController.headQuips)) + comboBadge
        case .belly:
            petAnimator.jellyBellyStartTime = now
            petAnimator.pokeStartTime = now
            msg = (customSpeech ?? petAnimator.nextQuip(from: PetAnimatorController.bellyQuips)) + comboBadge
        case .butt:
            petAnimator.landStartTime = now
            petAnimator.pokeStartTime = now
            msg = (customSpeech ?? petAnimator.nextQuip(from: PetAnimatorController.buttQuips)) + comboBadge
        }

        petAnimator.speechText = msg
        petAnimator.onStateChanged?()
        let stamp = now
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { [weak self] in
            guard let self = self, abs(self.lastPokeTimestamp - stamp) < 0.01 else { return }
            self.petAnimator.speechText = nil
        }
    }

    func triggerSleepyYawn(customSpeech: String? = "呼～撸得本龙好困，打个哈欠…") {
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.sleepyStartTime = now
        petAnimator.speechText = customSpeech
        petAnimator.onStateChanged?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard let self = self, self.petAnimator.sleepyStartTime == now else { return }
            self.petAnimator.speechText = nil
        }
    }

    func triggerAngryTantrum(customSpeech: String? = nil) {
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.angryStartTime = now
        petAnimator.speechText = customSpeech ?? petAnimator.nextQuip(from: PetAnimatorController.angryQuips)
        petAnimator.onStateChanged?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard let self = self, self.petAnimator.angryStartTime == now else { return }
            self.petAnimator.speechText = nil
        }
    }

    func handleScrollRub(deltaY: CGFloat) {
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.rubImpulseTime = now
        petAnimator.rubPhase += Double(deltaY) * 0.18
        rubAccumulated += abs(deltaY)

        if rubAccumulated > 155 {
            rubAccumulated = 0
            triggerSleepyYawn(customSpeech: "撸太舒服犯困了…打个哈欠")
            return
        }
        if petAnimator.speechText == nil {
            let quip = petAnimator.nextQuip(from: PetAnimatorController.rubQuips)
            petAnimator.speechText = quip
            let stamp = now
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                guard let self = self, abs(self.petAnimator.rubImpulseTime - stamp) < 0.6 || now - self.petAnimator.rubImpulseTime > 1.5 else { return }
                if PetAnimatorController.rubQuips.contains(self.petAnimator.speechText ?? "") {
                    self.petAnimator.speechText = nil
                }
            }
        }
        petAnimator.onStateChanged?()
    }

    func offerClipboardForOptimizer(_ text: String) {
        let now = Date().timeIntervalSinceReferenceDate
        petAnimator.landStartTime = now
        petAnimator.clipboardOfferText = text
        petAnimator.onStateChanged?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            guard let self = self, self.petAnimator.clipboardOfferText == text else { return }
            self.petAnimator.clipboardOfferText = nil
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
        let next = min(max(0, selectedIndex + delta), count - 1)
        if next != selectedIndex {
            selectedIndex = next
            keyboardScrollTrigger += 1
        }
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
        lastInternalClipboardCount = pb.changeCount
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
    var cornerRadius: CGFloat = 16

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .aqua)
        v.wantsLayer = true
        v.layer?.cornerRadius = cornerRadius
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - Hardware-Accelerated CoreAnimation Mascot View (Near-0% CPU, Zero SwiftUI TimelineView Overhead)

struct PetPoseSample {
    var pose: MascotPose
    var scaleX: CGFloat
    var scaleY: CGFloat
    var offsetX: CGFloat = 0
    var offsetY: CGFloat
    var rotationDeg: Double
    var shadowScale: CGFloat
    var shadowOpacity: Double
    var isPhysicsActive: Bool
}

enum DisneyPetRig {
    static func evaluate(now: TimeInterval, pet: PetAnimatorController) -> PetPoseSample {
        if pet.isDragging {
            return PetPoseSample(pose: .offer, scaleX: 0.95, scaleY: 1.06, offsetY: -9, rotationDeg: pet.dragTiltDegrees + sin(now * 13.5) * 2.4, shadowScale: 0.68, shadowOpacity: 0.10, isPhysicsActive: true)
        }
        if pet.isDropTargeting {
            let pulse = 1.0 + 0.045 * sin(now * 10.0)
            return PetPoseSample(pose: .offer, scaleX: pulse, scaleY: pulse, offsetY: -5, rotationDeg: 0, shadowScale: 0.92, shadowOpacity: 0.18, isPhysicsActive: true)
        }
        // Edge-Peek Leaning Pose when tucked into left or right screen bezel!
        // Note: spriteLayer is anchored at feet (0.5, 0.0) and rotated by -rotationDeg around Z:
        // +rotationDeg tilts clockwise (head leans RIGHT, out from left bezel); -rotationDeg tilts counter-clockwise (head leans LEFT, out from right bezel).
        if pet.edgePeekProgress > 0.02 {
            let p = pet.edgePeekProgress
            let tilt: Double = (pet.edgePeekSide == .left) ? Double(18.0 * p) : Double(-18.0 * p)
            let bob = sin(now * 2.4) * 2.0 * Double(p)
            return PetPoseSample(pose: .idle, scaleX: 1.0, scaleY: 1.0, offsetY: CGFloat(-bob), rotationDeg: tilt, shadowScale: 1.0 - 0.3 * p, shadowOpacity: Double(0.20 * (1.0 - 0.5 * p)), isPhysicsActive: true)
        }
        // Two-finger scroll-wheel "petting/rubbing" cozy sway!
        let dtRub = now - pet.rubImpulseTime
        if dtRub >= 0 && dtRub < 0.55 {
            let env = 1.0 - (dtRub / 0.55)
            let sway = sin(pet.rubPhase) * 7.5 * env
            let sy = 1.0 - 0.06 * abs(sin(pet.rubPhase)) * env
            let sx = 1.0 / sqrt(max(0.86, sy))
            return PetPoseSample(pose: .laugh, scaleX: sx, scaleY: sy, offsetY: 0, rotationDeg: sway, shadowScale: sx, shadowOpacity: 0.22, isPhysicsActive: true)
        }
        // Angry tantrum foot-stomp micro-tremor (active immediately even before loop_angry frames are bundled)
        let dtAngry = now - pet.angryStartTime
        if dtAngry >= 0 && dtAngry < 1.6 && MascotSprites.shared.frameCount(for: .angry) == 0 {
            let stomp = abs(sin(dtAngry * .pi * 6.5)) * exp(-dtAngry * 1.1)
            let sy = 1.0 + 0.09 * stomp
            return PetPoseSample(pose: .idle, scaleX: 1.0 / sqrt(sy), scaleY: sy, offsetY: -9.0 * stomp, rotationDeg: sin(dtAngry * 22.0) * 5.0, shadowScale: 1.0, shadowOpacity: 0.22, isPhysicsActive: true)
        }
        // Sleepy drowsy sway fallback (active when loop_sleepy frames are not yet bundled)
        let dtSleepy = now - pet.sleepyStartTime
        if dtSleepy >= 0 && dtSleepy < 3.6 && MascotSprites.shared.frameCount(for: .sleepy) == 0 {
            let env = sin(min(1.0, dtSleepy / 3.6) * .pi)
            let sy = 1.0 + 0.055 * sin(dtSleepy * 2.1) * env
            let sway = sin(dtSleepy * 1.9) * 5.5 * env
            return PetPoseSample(pose: .idle, scaleX: 1.0 / sqrt(max(0.88, sy)), scaleY: sy, offsetY: 0, rotationDeg: sway, shadowScale: 1.02, shadowOpacity: 0.20, isPhysicsActive: true)
        }
        // Head-pat gentle squish
        let dtHead = now - pet.headSquishStartTime
        if dtHead >= 0 && dtHead < 0.45 {
            let env = exp(-dtHead * 5.5)
            let sy = 1.0 - 0.13 * cos(dtHead * .pi * 5.0) * env
            return PetPoseSample(pose: .laugh, scaleX: 1.0 / sqrt(max(0.82, sy)), scaleY: sy, offsetY: 0, rotationDeg: 0, shadowScale: 1.08, shadowOpacity: 0.22, isPhysicsActive: true)
        }
        // Belly-poke horizontal jelly ripple
        let dtBelly = now - pet.jellyBellyStartTime
        if dtBelly >= 0 && dtBelly < 0.60 {
            let env = exp(-dtBelly * 4.8)
            let sx = 1.0 + 0.14 * sin(dtBelly * .pi * 9.0) * env
            let sy = 1.0 / max(0.84, sx)
            return PetPoseSample(pose: .idle, scaleX: sx, scaleY: sy, offsetY: 0, rotationDeg: sin(dtBelly * .pi * 6.0) * 3.0 * env, shadowScale: sx, shadowOpacity: 0.21, isPhysicsActive: true)
        }
        let dtCelebrate = now - pet.celebrateStartTime
        if dtCelebrate >= 0 && dtCelebrate < 1.50 && MascotSprites.shared.frameCount(for: .celebrate) == 0 {
            let env = exp(-dtCelebrate * 2.1)
            let bounce = abs(sin(dtCelebrate * .pi * 3.6)) * env
            let sy = 1.0 + 0.08 * bounce - 0.035 * (1.0 - bounce) * env
            return PetPoseSample(pose: .laugh, scaleX: 1.0 / sqrt(max(0.85, sy)), scaleY: sy, offsetY: -11.0 * bounce, rotationDeg: sin(dtCelebrate * .pi * 3.6) * 4.5 * env, shadowScale: 1.0 - 0.2 * bounce, shadowOpacity: 0.20, isPhysicsActive: true)
        }
        let dtLand = now - pet.landStartTime
        if dtLand >= 0 && dtLand < 0.44 {
            if dtLand < 0.10 {
                let u = sin((dtLand / 0.10) * .pi * 0.5)
                return PetPoseSample(pose: .idle, scaleX: 1.0 + 0.13 * u, scaleY: 1.0 - 0.14 * u, offsetY: 0, rotationDeg: 0, shadowScale: 1.12, shadowOpacity: 0.24, isPhysicsActive: true)
            } else {
                let u = (dtLand - 0.10) / 0.34
                let damp = (1.0 - u) * sin(u * .pi * 2.0)
                let sy = 1.0 + 0.07 * damp
                return PetPoseSample(pose: .idle, scaleX: 1.0 / sqrt(sy), scaleY: sy, offsetY: -5.0 * max(0, damp), rotationDeg: 0, shadowScale: 1.0, shadowOpacity: 0.20, isPhysicsActive: true)
            }
        }
        let hasCursorLean = abs(pet.cursorShiftX) > 0.25 || abs(pet.cursorLeanDeg) > 0.25
        let perk: CGFloat = hasCursorLean ? 1.015 : 1.0
        return PetPoseSample(pose: .idle, scaleX: 1.0, scaleY: perk, offsetX: pet.cursorShiftX, offsetY: 0, rotationDeg: pet.cursorLeanDeg, shadowScale: 1.0, shadowOpacity: 0.20, isPhysicsActive: hasCursorLean)
    }
}

final class InteractivePetHostView: NSView {
    private let store: SkillStore
    private let pet: PetAnimatorController
    private let onTap: () -> Void
    private let onRightClick: (NSEvent) -> Void
    var onDragged: (() -> Void)?
    var onFeedText: ((String) -> Void)?
    var onAcceptClipboardOffer: ((String) -> Void)?

    private let shadowLayer = CAGradientLayer()
    private let spriteLayer = CALayer()
    private let fallbackPillLayer = CALayer()
    private let fallbackLabel = NSTextField(labelWithString: "✦ Skills")
    private let bubbleContainer = NSView()
    private let bubbleLabel = NSTextField(labelWithString: "")

    private var animTimer: Timer?
    private var currentTimerInterval: TimeInterval = 0
    private var isPausedForVisibility: Bool = false
    private var lastRenderedContentsPtr: UnsafeMutableRawPointer?
    private var lastWasIdentityTransform: Bool = false

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var lastMousePoint: NSPoint = .zero
    private var lastMouseX: CGFloat = 0
    private var lastMoveTime: TimeInterval = 0
    private var dragVelocity: NSPoint = .zero
    private var throwVelocity: NSPoint = .zero
    private var lastPhysicsTickTime: TimeInterval = 0
    private var shakeDistanceAccum: CGFloat = 0
    private var didDrag: Bool = false
    private var trackingAreaRef: NSTrackingArea?

    init(frame: NSRect, store: SkillStore, onTap: @escaping () -> Void, onRightClick: @escaping (NSEvent) -> Void) {
        self.store = store
        self.pet = store.petAnimator
        self.onTap = onTap
        self.onRightClick = onRightClick
        super.init(frame: frame)
        self.wantsLayer = true
        self.layer?.masksToBounds = false
        self.registerForDraggedTypes([.string])

        setupLayers()
        setupBubbleView()
        layoutMascotLayers()

        pet.onStateChanged = { [weak self] in
            self?.updateBubbleUI()
            self?.rescheduleTimerIfNeeded(forceImmediateTick: true)
        }
        pet.onBubbleChanged = { [weak self] in
            self?.updateBubbleUI()
        }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setAnimationPaused(true)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.setAnimationPaused(!self.store.showFloatingPet)
        }

        setAnimationPaused(!store.showFloatingPet)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setupLayers() {
        guard let root = self.layer else { return }

        if MascotSprites.shared.hasCustomMascot {
            shadowLayer.type = .radial
            shadowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
            shadowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
            shadowLayer.colors = [
                NSColor(white: 0.0, alpha: 0.24).cgColor,
                NSColor(white: 0.0, alpha: 0.0).cgColor
            ]
            root.addSublayer(shadowLayer)

            spriteLayer.contentsGravity = .resizeAspect
            spriteLayer.magnificationFilter = .trilinear
            spriteLayer.minificationFilter = .trilinear
            spriteLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
            spriteLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
            spriteLayer.contents = MascotSprites.shared.videoFrame(at: 0) ?? MascotSprites.shared.cgImage(for: .idle)
            root.addSublayer(spriteLayer)
        } else {
            fallbackPillLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.94).cgColor
            fallbackPillLayer.cornerRadius = 17
            fallbackPillLayer.borderWidth = 0.8
            fallbackPillLayer.borderColor = NSColor(white: 0.0, alpha: 0.09).cgColor
            fallbackPillLayer.shadowColor = NSColor.black.cgColor
            fallbackPillLayer.shadowOpacity = 0.10
            fallbackPillLayer.shadowRadius = 8
            fallbackPillLayer.shadowOffset = CGSize(width: 0, height: -3)
            root.addSublayer(fallbackPillLayer)

            fallbackLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            fallbackLabel.textColor = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
            fallbackLabel.alignment = .center
            addSubview(fallbackLabel)
        }
    }

    private func setupBubbleView() {
        bubbleContainer.wantsLayer = true
        bubbleContainer.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.95).cgColor
        bubbleContainer.layer?.borderWidth = 0.7
        bubbleContainer.layer?.borderColor = NSColor(white: 0.0, alpha: 0.08).cgColor
        bubbleContainer.layer?.shadowColor = NSColor.black.cgColor
        bubbleContainer.layer?.shadowOpacity = 0.10
        bubbleContainer.layer?.shadowRadius = 5
        bubbleContainer.layer?.shadowOffset = CGSize(width: 0, height: -2)
        bubbleContainer.isHidden = true

        bubbleLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        bubbleLabel.textColor = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
        bubbleLabel.lineBreakMode = .byTruncatingTail
        bubbleContainer.addSubview(bubbleLabel)
        addSubview(bubbleContainer)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutMascotLayers()
        updateBubbleUI()
    }

    func layoutMascotLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let h = store.petScale.spriteHeight
        let midX = bounds.midX

        if MascotSprites.shared.hasCustomMascot {
            let sw = h * 0.58
            let sh = h * 0.12
            shadowLayer.bounds = CGRect(x: 0, y: 0, width: sw, height: sh)
            shadowLayer.position = CGPoint(x: midX, y: 5 + sh * 0.5)

            spriteLayer.bounds = CGRect(x: 0, y: 0, width: h, height: h)
            spriteLayer.position = CGPoint(x: midX, y: 6)
        } else {
            let pw: CGFloat = 84
            let ph: CGFloat = 34
            fallbackPillLayer.frame = CGRect(x: midX - pw * 0.5, y: 12, width: pw, height: ph)
            fallbackLabel.sizeToFit()
            fallbackLabel.frame = CGRect(
                x: midX - fallbackLabel.frame.width * 0.5,
                y: 12 + (ph - fallbackLabel.frame.height) * 0.5,
                width: fallbackLabel.frame.width,
                height: fallbackLabel.frame.height
            )
        }
        CATransaction.commit()
    }

    private func updateBubbleUI() {
        guard let text = pet.activeBubbleText, !text.isEmpty else {
            bubbleContainer.isHidden = true
            return
        }
        let isActionableOffer = pet.isClipboardOfferActive
        if isActionableOffer {
            bubbleContainer.layer?.backgroundColor = NSColor(calibratedRed: 0.086, green: 0.255, blue: 0.478, alpha: 0.96).cgColor
            bubbleContainer.layer?.borderColor = NSColor(calibratedRed: 0.85, green: 0.68, blue: 0.28, alpha: 0.55).cgColor
            bubbleLabel.textColor = NSColor.white
            bubbleLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        } else {
            bubbleContainer.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.95).cgColor
            bubbleContainer.layer?.borderColor = NSColor(white: 0.0, alpha: 0.08).cgColor
            bubbleLabel.textColor = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
            bubbleLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        }

        bubbleLabel.stringValue = text
        bubbleLabel.sizeToFit()
        let padX: CGFloat = 10
        let padY: CGFloat = 4.5
        let bw = min(bounds.width - 4, bubbleLabel.frame.width + padX * 2)
        let bh = bubbleLabel.frame.height + padY * 2
        let h = store.petScale.spriteHeight
        let baseY: CGFloat = MascotSprites.shared.hasCustomMascot ? (h + 11) : 54
        bubbleContainer.frame = CGRect(x: bounds.midX - bw * 0.5, y: baseY, width: bw, height: bh)
        bubbleContainer.layer?.cornerRadius = bh * 0.5
        bubbleLabel.frame = CGRect(x: (bw - min(bw - 12, bubbleLabel.frame.width)) * 0.5, y: padY, width: min(bw - 12, bubbleLabel.frame.width), height: bubbleLabel.frame.height)
        bubbleContainer.isHidden = false
    }

    func setAnimationPaused(_ paused: Bool) {
        isPausedForVisibility = paused
        if paused {
            animTimer?.invalidate()
            animTimer = nil
            currentTimerInterval = 0
        } else {
            rescheduleTimerIfNeeded(forceImmediateTick: true)
        }
    }

    private func desiredEdgePeekTarget() -> CGFloat {
        guard pet.edgePeekSide != .none else { return 0.0 }
        if pet.isHovering || pet.isPanelOpen || pet.isDragging || pet.isDropTargeting || pet.clipboardOfferText != nil {
            return 0.0
        }
        return 1.0
    }

    func snapOutFromEdgePeekIfNeeded() {
        guard pet.edgePeekSide != .none, let win = window else { return }
        let vf = activeVisibleFrame(for: win)
        let outX: CGFloat = (pet.edgePeekSide == .left) ? (vf.minX + 4) : (vf.maxX - win.frame.width - 4)
        pet.edgePeekProgress = 0.0
        win.setFrameOrigin(NSPoint(x: outX, y: win.frame.origin.y))
        tickFrame(now: Date().timeIntervalSinceReferenceDate)
    }

    private func activeVisibleFrame(for win: NSWindow) -> NSRect {
        let center = NSPoint(x: win.frame.midX, y: win.frame.midY)
        let scr = NSScreen.screens.first(where: { NSMouseInRect(center, $0.frame, false) })
            ?? NSScreen.screens.first(where: { $0.frame.intersects(win.frame) })
            ?? NSScreen.main
        return scr?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func evaluateEdgeDock(for win: NSWindow) {
        let vf = activeVisibleFrame(for: win)
        if !store.isPanelOpen && win.frame.minX <= vf.minX + 26 {
            pet.edgePeekSide = .left
            UserDefaults.standard.set(vf.minX + 6, forKey: "sf_pill_x")
            UserDefaults.standard.set(win.frame.origin.y, forKey: "sf_pill_y")
        } else if !store.isPanelOpen && win.frame.maxX >= vf.maxX - 26 {
            pet.edgePeekSide = .right
            UserDefaults.standard.set(vf.maxX - win.frame.width - 6, forKey: "sf_pill_x")
            UserDefaults.standard.set(win.frame.origin.y, forKey: "sf_pill_y")
        } else {
            pet.edgePeekSide = .none
            pet.edgePeekProgress = 0.0
            let safeX = min(max(vf.minX + 4, win.frame.origin.x), vf.maxX - win.frame.width - 4)
            let safeY = min(max(vf.minY + 4, win.frame.origin.y), vf.maxY - win.frame.height - 4)
            UserDefaults.standard.set(safeX, forKey: "sf_pill_x")
            UserDefaults.standard.set(safeY, forKey: "sf_pill_y")
        }
    }

    private func desiredTimerInterval(now: TimeInterval) -> TimeInterval {
        if isPausedForVisibility { return 0 }
        let isThrowCoasting = !pet.isDragging && hypot(throwVelocity.x, throwVelocity.y) > 12.0
        let isEdgeSliding = pet.edgePeekSide != .none && abs(desiredEdgePeekTarget() - pet.edgePeekProgress) > 0.006
        if isThrowCoasting || isEdgeSliding {
            return 1.0 / 30.0 // Smooth 30fps window physics only during brief ~0.3s-0.9s slide/throw
        }
        let celebrating = (now - pet.celebrateStartTime) >= 0 && (now - pet.celebrateStartTime) < 4.05
        let poking = (now - pet.pokeStartTime) >= 0 && (now - pet.pokeStartTime) < 4.05
        let sleepying = (now - pet.sleepyStartTime) >= 0 && (now - pet.sleepyStartTime) < 4.05
        let angrying = (now - pet.angryStartTime) >= 0 && (now - pet.angryStartTime) < 4.05
        let rubbing = (now - pet.rubImpulseTime) >= 0 && (now - pet.rubImpulseTime) < 0.58
        let squishing = ((now - pet.headSquishStartTime) >= 0 && (now - pet.headSquishStartTime) < 0.48)
            || ((now - pet.jellyBellyStartTime) >= 0 && (now - pet.jellyBellyStartTime) < 0.62)
        let landing = (now - pet.landStartTime) >= 0 && (now - pet.landStartTime) < 0.48
        if pet.isDragging || pet.isDropTargeting || pet.isHovering || pet.isPanelOpen || celebrating || poking || sleepying || angrying || rubbing || squishing || landing {
            return 1.0 / 18.0 // 18fps native Omni clip cadence
        }
        if MascotSprites.shared.loopFrameCount > 0 {
            return 1.0 / 14.0 // 14fps ultra-lightweight desktop idle loop (<0.3% CPU via pure CALayer pointer swap)
        }
        return 0
    }

    private func rescheduleTimerIfNeeded(forceImmediateTick: Bool = false) {
        let now = Date().timeIntervalSinceReferenceDate
        let target = desiredTimerInterval(now: now)
        if forceImmediateTick {
            tickFrame(now: now)
        }
        if abs(target - currentTimerInterval) < 0.002 { return }
        animTimer?.invalidate()
        animTimer = nil
        currentTimerInterval = target
        guard target > 0 else { return }

        let timer = Timer(timeInterval: target, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let t = Date().timeIntervalSinceReferenceDate
            self.tickFrame(now: t)
            let nextTarget = self.desiredTimerInterval(now: t)
            if abs(nextTarget - self.currentTimerInterval) >= 0.002 {
                self.rescheduleTimerIfNeeded(forceImmediateTick: false)
            }
        }
        timer.tolerance = target > 0.06 ? 0.018 : 0.005
        RunLoop.main.add(timer, forMode: .common)
        animTimer = timer
    }

    private func stepDesktopMotionPhysics(now: TimeInterval) {
        let dtRaw = lastPhysicsTickTime > 0 ? (now - lastPhysicsTickTime) : (1.0 / 30.0)
        let dt = min(max(dtRaw, 0.004), 0.085)
        lastPhysicsTickTime = now

        guard let win = window else { return }

        // 1. Inertial Throw & Soft Vinyl Screen-Edge Bounce
        if !pet.isDragging && hypot(throwVelocity.x, throwVelocity.y) > 12.0 {
            let vf = activeVisibleFrame(for: win)
            let w = win.frame.width
            let h = win.frame.height
            var nx = win.frame.origin.x + throwVelocity.x * CGFloat(dt)
            var ny = win.frame.origin.y + throwVelocity.y * CGFloat(dt)
            var bounced = false

            if nx < vf.minX {
                nx = vf.minX
                throwVelocity.x = abs(throwVelocity.x) * 0.56
                bounced = true
            } else if nx + w > vf.maxX {
                nx = vf.maxX - w
                throwVelocity.x = -abs(throwVelocity.x) * 0.56
                bounced = true
            }
            if ny < vf.minY {
                ny = vf.minY
                throwVelocity.y = abs(throwVelocity.y) * 0.56
                bounced = true
            } else if ny + h > vf.maxY {
                ny = vf.maxY - h
                throwVelocity.y = -abs(throwVelocity.y) * 0.56
                bounced = true
            }

            if bounced {
                pet.landStartTime = now
            }

            let dragFactor = CGFloat(pow(0.055, dt))
            throwVelocity.x *= dragFactor
            throwVelocity.y *= dragFactor
            win.setFrameOrigin(NSPoint(x: nx, y: ny))

            if hypot(throwVelocity.x, throwVelocity.y) <= 12.0 {
                throwVelocity = .zero
                evaluateEdgeDock(for: win)
            }
        }

        // 2. Screen-Edge Peek Slide (tucks 44% behind left/right bezel leaning head out 18°)
        if pet.edgePeekSide != .none && !pet.isDragging && hypot(throwVelocity.x, throwVelocity.y) <= 12.0 {
            let target = desiredEdgePeekTarget()
            if abs(target - pet.edgePeekProgress) > 0.003 {
                let alpha = min(1.0, CGFloat(dt * 11.0))
                pet.edgePeekProgress += (target - pet.edgePeekProgress) * alpha
                if abs(target - pet.edgePeekProgress) <= 0.004 {
                    pet.edgePeekProgress = target
                }
                let vf = activeVisibleFrame(for: win)
                let outX: CGFloat = (pet.edgePeekSide == .left) ? (vf.minX - 6) : (vf.maxX - win.frame.width + 6)
                let tuckDist: CGFloat = win.frame.width * 0.44
                let newX: CGFloat = (pet.edgePeekSide == .left)
                    ? (outX - tuckDist * pet.edgePeekProgress)
                    : (outX + tuckDist * pet.edgePeekProgress)
                if abs(win.frame.origin.x - newX) > 0.25 {
                    win.setFrameOrigin(NSPoint(x: newX, y: win.frame.origin.y))
                }
                updateBubbleUI()
            }
        }

        // 3. Magnetic Near-Field Cursor Gaze & Lean (≤ 220pt)
        if !pet.isDragging && !pet.isHovering && pet.edgePeekProgress < 0.05 {
            let m = NSEvent.mouseLocation
            let wf = win.frame
            let dx = m.x - wf.midX
            let dy = m.y - wf.midY
            let dist = hypot(dx, dy)
            if dist < 220.0 && dist > 12.0 {
                let strength = pow(1.0 - (dist / 220.0), 1.35)
                let normX = max(-1.0, min(1.0, dx / 130.0))
                let targetShift = normX * 5.2 * strength
                let targetLean = Double(normX * 6.0 * strength)
                pet.cursorShiftX = pet.cursorShiftX * 0.70 + targetShift * 0.30
                pet.cursorLeanDeg = pet.cursorLeanDeg * 0.70 + targetLean * 0.30
            } else if abs(pet.cursorShiftX) > 0.05 || abs(pet.cursorLeanDeg) > 0.05 {
                pet.cursorShiftX *= 0.65
                pet.cursorLeanDeg *= 0.65
                if abs(pet.cursorShiftX) <= 0.05 { pet.cursorShiftX = 0 }
                if abs(pet.cursorLeanDeg) <= 0.05 { pet.cursorLeanDeg = 0 }
            }
        } else if abs(pet.cursorShiftX) > 0.01 || abs(pet.cursorLeanDeg) > 0.01 {
            pet.cursorShiftX *= 0.60
            pet.cursorLeanDeg *= 0.60
            if abs(pet.cursorShiftX) <= 0.05 { pet.cursorShiftX = 0 }
            if abs(pet.cursorLeanDeg) <= 0.05 { pet.cursorLeanDeg = 0 }
        }
    }

    private func tickFrame(now: TimeInterval) {
        guard MascotSprites.shared.hasCustomMascot else { return }
        stepDesktopMotionPhysics(now: now)
        let sample = DisneyPetRig.evaluate(now: now, pet: pet)

        let targetCG: CGImage? = {
            // 1. Highest priority: S05 Grumpy Tantrum Foot-Stomp (5-poke combo, 4.0s)
            let dtAngry = now - pet.angryStartTime
            if dtAngry >= 0 && dtAngry < 4.0 {
                if MascotSprites.shared.frameCount(for: .angry) > 0 {
                    return MascotSprites.shared.videoFrame(for: .angry, at: dtAngry, fps: 18.0, oneShot: true)
                } else if MascotSprites.shared.frameCount(for: .poke) > 0 {
                    return MascotSprites.shared.videoFrame(for: .poke, at: dtAngry, fps: 18.0, oneShot: true)
                }
            }
            // 2. S03 Cool Sunglasses Hip-Slap & Finger-Gun Celebration (4.0s)
            let dtCelebrate = now - pet.celebrateStartTime
            if dtCelebrate >= 0 && dtCelebrate < 4.0 {
                if MascotSprites.shared.frameCount(for: .celebrate) > 0 {
                    return MascotSprites.shared.videoFrame(for: .celebrate, at: dtCelebrate, fps: 18.0, oneShot: true)
                } else if dtCelebrate < 1.50 {
                    return MascotSprites.shared.cgImage(for: .laugh)
                }
            }
            // 3. S04 Sleepy Eye-Rub & Big Drowsy Yawn (accumulated scroll-rubbing / late-night doze, 4.0s)
            let dtSleepy = now - pet.sleepyStartTime
            if dtSleepy >= 0 && dtSleepy < 4.0 && MascotSprites.shared.frameCount(for: .sleepy) > 0 {
                return MascotSprites.shared.videoFrame(for: .sleepy, at: dtSleepy, fps: 18.0, oneShot: true)
            }
            // 4. S02 Cheeky Butt-Scratch Caught-in-the-Act -> Cool Hair-Slick Wink (4.0s)
            let dtPoke = now - pet.pokeStartTime
            if dtPoke >= 0 && dtPoke < 4.0 && MascotSprites.shared.frameCount(for: .poke) > 0 {
                return MascotSprites.shared.videoFrame(for: .poke, at: dtPoke, fps: 18.0, oneShot: true)
            }
            // 5. S01 Mouse Hover Over-the-Shoulder Butt-Rub & Wink Seamless Loop
            if (pet.isHovering || pet.isDropTargeting) && MascotSprites.shared.frameCount(for: .hover) > 0 {
                return MascotSprites.shared.videoFrame(for: .hover, at: max(0, now - pet.hoverEnterTime), fps: 18.0, oneShot: false)
            }
            // 6. Spontaneous Desktop Idle Antics: alternates S02 butt-scratch and S04 sleepy yawn every 36s while panel closed!
            if !pet.isPanelOpen && !pet.isDragging && pet.edgePeekProgress < 0.25 {
                let cyclePos = now.truncatingRemainder(dividingBy: 72.0)
                if cyclePos >= 28.0 && cyclePos < 32.0 && MascotSprites.shared.frameCount(for: .poke) > 0 {
                    return MascotSprites.shared.videoFrame(for: .poke, at: cyclePos - 28.0, fps: 18.0, oneShot: true)
                }
                if cyclePos >= 64.0 && cyclePos < 68.0 && MascotSprites.shared.frameCount(for: .sleepy) > 0 {
                    return MascotSprites.shared.videoFrame(for: .sleepy, at: cyclePos - 64.0, fps: 18.0, oneShot: true)
                }
            }
            // 7. Baseline Waving & Belly-Pat Loop
            if MascotSprites.shared.loopFrameCount > 0 {
                let speed = pet.isPanelOpen ? 18.0 : 14.0
                return MascotSprites.shared.videoFrame(for: .idle, at: now, fps: speed, oneShot: false)
            }
            return MascotSprites.shared.cgImage(for: sample.pose)
        }()

        let newPtr = targetCG.map { Unmanaged.passUnretained($0).toOpaque() }
        let needsContentsSwap = (newPtr != lastRenderedContentsPtr)
        let needsTransformUpdate = sample.isPhysicsActive || !lastWasIdentityTransform

        guard needsContentsSwap || needsTransformUpdate else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if needsContentsSwap, let cg = targetCG {
            spriteLayer.contents = cg
            lastRenderedContentsPtr = newPtr
        }

        if sample.isPhysicsActive {
            spriteLayer.position = CGPoint(x: bounds.midX + sample.offsetX, y: 6.0 - sample.offsetY)
            var t = CATransform3DIdentity
            if sample.rotationDeg != 0 {
                t = CATransform3DRotate(t, CGFloat(-sample.rotationDeg * .pi / 180.0), 0, 0, 1)
            }
            t = CATransform3DScale(t, sample.scaleX, sample.scaleY, 1.0)
            spriteLayer.transform = t

            shadowLayer.position = CGPoint(x: bounds.midX + sample.offsetX * 0.7, y: 5.0 + shadowLayer.bounds.height * 0.5)
            shadowLayer.opacity = Float(min(1.0, sample.shadowOpacity / 0.24))
            shadowLayer.transform = CATransform3DMakeScale(sample.shadowScale, sample.shadowScale, 1.0)
            lastWasIdentityTransform = false
        } else if !lastWasIdentityTransform {
            spriteLayer.position = CGPoint(x: bounds.midX, y: 6.0)
            spriteLayer.transform = CATransform3DIdentity
            shadowLayer.position = CGPoint(x: bounds.midX, y: 5.0 + shadowLayer.bounds.height * 0.5)
            shadowLayer.opacity = Float(0.20 / 0.24)
            shadowLayer.transform = CATransform3DIdentity
            lastWasIdentityTransform = true
        }

        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { pet.isHovering = true }
    override func mouseExited(with event: NSEvent) { pet.isHovering = false }
    override func rightMouseUp(with event: NSEvent) { onRightClick(event) }

    override func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        if abs(dy) > 0.35 {
            let scaled = event.hasPreciseScrollingDeltas ? dy : (dy * 6.0)
            store.handleScrollRub(deltaY: scaled)
        }
    }

    private func hitBodyZone(for event: NSEvent) -> PetBodyZone {
        let pt = convert(event.locationInWindow, from: nil)
        let h = max(44.0, store.petScale.spriteHeight)
        let relY = (pt.y - 6.0) / h
        if relY >= 0.68 { return .head }
        if relY >= 0.34 { return .belly }
        return .butt
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.canReadObject(forClasses: [NSString.self], options: nil) {
            pet.hoverEnterTime = Date().timeIntervalSinceReferenceDate
            pet.isDropTargeting = true
            return .copy
        }
        return []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        pet.isDropTargeting = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        pet.isDropTargeting = false
        guard let dropped = sender.draggingPasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !dropped.isEmpty else {
            return false
        }
        onFeedText?(dropped)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let loc = NSEvent.mouseLocation
        dragStartMouse = loc
        dragStartOrigin = window?.frame.origin ?? .zero
        lastMousePoint = loc
        lastMouseX = loc.x
        lastMoveTime = Date().timeIntervalSinceReferenceDate
        dragVelocity = .zero
        throwVelocity = .zero
        shakeDistanceAccum = 0
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartMouse.x
        let dy = cur.y - dragStartMouse.y
        if hypot(dx, dy) > 4.0 && !didDrag {
            didDrag = true
            pet.edgePeekSide = .none
            pet.edgePeekProgress = 0.0
            pet.isDragging = true
        }
        if didDrag, let win = window {
            let now = Date().timeIntervalSinceReferenceDate
            let dt = max(0.006, now - lastMoveTime)
            let stepX = abs(cur.x - lastMouseX)
            shakeDistanceAccum += stepX
            let vx = (cur.x - lastMousePoint.x) / CGFloat(dt)
            let vy = (cur.y - lastMousePoint.y) / CGFloat(dt)
            dragVelocity = NSPoint(
                x: dragVelocity.x * 0.45 + vx * 0.55,
                y: dragVelocity.y * 0.45 + vy * 0.55
            )
            let targetTilt = Double(min(max(-vx * 0.020, -16.0), 16.0))
            pet.dragTiltDegrees = pet.dragTiltDegrees * 0.65 + targetTilt * 0.35
            lastMousePoint = cur
            lastMouseX = cur.x
            lastMoveTime = now
            win.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
            onDragged?()
            tickFrame(now: now)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let now = Date().timeIntervalSinceReferenceDate
        if didDrag {
            pet.dragTiltDegrees = 0
            pet.landStartTime = now
            pet.isDragging = false
            onDragged?()

            // Only launch inertial throw if cursor was actively flicking right before release (< 0.09s)
            if now - lastMoveTime > 0.09 {
                dragVelocity = .zero
            }
            let flickSpeed = hypot(dragVelocity.x, dragVelocity.y)

            if shakeDistanceAccum > 420 && flickSpeed < 360 {
                store.triggerSassyPoke(zone: .butt, customSpeech: "别晃了，圆屁股快散架了！")
            }

            if flickSpeed > 260 && !store.isPanelOpen {
                let capScale = min(1.0, 2200.0 / flickSpeed)
                throwVelocity = NSPoint(x: dragVelocity.x * capScale, y: dragVelocity.y * capScale)
                lastPhysicsTickTime = now
                pet.speechText = "芜湖～起飞弹跳咯！"
                let launchStamp = now
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self = self, self.pet.speechText == "芜湖～起飞弹跳咯！", now == launchStamp else { return }
                    self.pet.speechText = nil
                }
                rescheduleTimerIfNeeded(forceImmediateTick: true)
            } else if let win = window {
                evaluateEdgeDock(for: win)
            }
        } else {
            // 1. Check clickable Clipboard Offer Pill first!
            let ptInSelf = convert(event.locationInWindow, from: nil)
            if !bubbleContainer.isHidden && pet.isClipboardOfferActive && bubbleContainer.frame.insetBy(dx: -6, dy: -6).contains(ptInSelf) {
                if let offered = pet.clipboardOfferText {
                    pet.clipboardOfferText = nil
                    onAcceptClipboardOffer?(offered)
                    return
                }
            }

            let zone = hitBodyZone(for: event)
            if event.modifierFlags.contains(.option) || event.clickCount >= 2 {
                // Option-click or double-poke triggers zone-aware reaction (head / belly / butt) + 5-hit angry combo!
                store.triggerSassyPoke(zone: zone)
            } else {
                if store.isPanelOpen {
                    store.triggerSassyPoke(zone: zone)
                }
                onTap()
            }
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

// MARK: - Native AppKit Multi-line Prompt Input (Reliable ⌘V / Right-Click Paste / IME in Non-Activating NSPanel)

final class PlainPromptTextView: NSTextView {
    var onCommandReturn: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods == [.command] && (event.keyCode == 36 || event.keyCode == 76) {
            onCommandReturn?()
            return
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        pastePlainTextFromClipboard(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        pastePlainTextFromClipboard(sender)
    }

    private func pastePlainTextFromClipboard(_ sender: Any?) {
        let before = self.string
        super.pasteAsPlainText(sender)
        if self.string == before,
           let clip = NSPasteboard.general.string(forType: .string),
           !clip.isEmpty {
            let range = self.selectedRange()
            if self.shouldChangeText(in: range, replacementString: clip) {
                self.replaceCharacters(in: range, with: clip)
                self.didChangeText()
            }
        }
    }
}

struct PromptInputTextView: NSViewRepresentable {
    @Binding var text: String
    var focusTrigger: Int
    var onCommandReturn: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true

        let contentSize = scroll.contentSize
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(containerSize: NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let tv = PlainPromptTextView(frame: NSRect(origin: .zero, size: contentSize), textContainer: textContainer)
        tv.minSize = NSSize(width: 0, height: contentSize.height)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFontPanel = false
        tv.usesRuler = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.drawsBackground = false
        tv.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        tv.textColor = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
        tv.insertionPointColor = NSColor(calibratedRed: 0.086, green: 0.255, blue: 0.478, alpha: 1.0)
        tv.textContainerInset = NSSize(width: 5, height: 7)
        tv.onCommandReturn = { [weak coord = context.coordinator] in
            coord?.parent.onCommandReturn?()
        }
        tv.delegate = context.coordinator

        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        if tv.string != text && !tv.hasMarkedText() {
            context.coordinator.isProgrammaticUpdate = true
            tv.string = text
            context.coordinator.isProgrammaticUpdate = false
        }
        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptInputTextView
        weak var textView: PlainPromptTextView?
        var lastFocusTrigger: Int = -1
        var isProgrammaticUpdate: Bool = false

        init(_ parent: PromptInputTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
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
            VisualEffectBackdrop(cornerRadius: 16)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppleUI.glassTint)

            VStack(spacing: 0) {
                spotlightSearchBar
                Rectangle().fill(AppleUI.hairline).frame(height: 0.5)
                slimNavStrip
                Rectangle().fill(AppleUI.hairline).frame(height: 0.5)

                if store.panelMode == .local {
                    if let detailSkill = store.inspectedSkill {
                        SkillFullDetailView(
                            skill: detailSkill,
                            isPinned: store.pinnedIDs.contains(detailSkill.id),
                            format: store.triggerFormat,
                            onBack: { store.inspectedSkill = nil },
                            onCopy: { store.copySingle(detailSkill) },
                            onTogglePin: { store.togglePin(detailSkill.id) },
                            onUseInOptimizer: { store.jumpToOptimizer(with: detailSkill) },
                            onOpenFile: { store.openSkillFile(detailSkill) }
                        )
                    } else {
                        localSkillsList
                            .clipped()
                    }
                } else if store.panelMode == .optimizer {
                    promptOptimizerBody
                } else {
                    onlineGitHubList
                        .clipped()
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
        .background(Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.11), lineWidth: 0.6)
                .allowsHitTesting(false)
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
        HStack(spacing: 5.5) {
            Image(systemName: store.panelMode == .online ? "globe" : (store.panelMode == .optimizer ? "wand.and.stars" : "magnifyingglass"))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(store.panelMode == .local ? AppleUI.tertiaryLabel : AppleUI.accentBlue)

            if store.panelMode == .optimizer {
                Text("Prompt")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(AppleUI.primaryLabel)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                // Dual Output Target Switch: strictly single-line Apple HIG segmented control
                HStack(spacing: 1) {
                    ForEach(PromptOutputStyle.allCases) { st in
                        let sel = store.promptOutputStyle == st
                        Button { store.promptOutputStyle = st } label: {
                            Text(st == .agentContract ? "Agent指令" : "模型直出")
                                .font(.system(size: 10, weight: sel ? .semibold : .regular))
                                .foregroundColor(sel ? AppleUI.primaryLabel : AppleUI.tertiaryLabel)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(sel ? Color.white.opacity(0.95) : Color.clear)
                                        .shadow(color: sel ? Color.black.opacity(0.06) : .clear, radius: 1.5, y: 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(Color.black.opacity(0.055)))
                .fixedSize(horizontal: true, vertical: false)
                .help("Agent指令：发给 Claude/Codex/Antigravity 执行；模型直出：仅对具体画面/镜头生成首帧+视频双联提示词（需求类会自动切回 Agent指令）")

                Spacer(minLength: 2)

                if !store.promptHistory.isEmpty {
                    Menu {
                        ForEach(store.promptHistory) { item in
                            Button("[\(item.sceneRaw)] \(String(item.rawInput.prefix(22)))\(item.rawInput.count > 22 ? "…" : "") (\(item.timeLabel))") {
                                store.restoreHistoryEntry(item)
                            }
                        }
                        Divider()
                        Button("清空历史记录") {
                            store.promptHistory.removeAll()
                            UserDefaults.standard.removeObject(forKey: "sf_prompt_history")
                        }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(AppleUI.secondaryLabel)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("回溯最近复制过的 Prompt")
                }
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
                    onEscape: {
                        if store.inspectedSkill != nil {
                            store.inspectedSkill = nil
                        } else {
                            store.onRequestClosePanel?()
                        }
                    }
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
        return Group {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NativeSkillsTableRepresentable(store: store, items: items)
            }
        }
    }

    private var promptOptimizerBody: some View {
        let result = store.optimizedPromptResult
        let isEmpty = store.promptRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeTabScene = store.promptScene

        return VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                PromptInputTextView(
                    text: $store.promptRawInput,
                    focusTrigger: store.focusPromptTrigger,
                    onCommandReturn: { store.copyOptimizedPrompt() }
                )

                if store.promptRawInput.isEmpty {
                    Text("直接讲大白话或 ⌘V 粘贴（视频默认锁 Seedream 首帧 + HappyWan 生成；按 ⌘↩ 一键复制）…")
                        .font(.system(size: 11.5))
                        .foregroundColor(AppleUI.tertiaryLabel)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 72)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.78)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AppleUI.hairline, lineWidth: 0.7))

            HStack(spacing: 4) {
                ForEach(PromptModifierChip.allCases) { chip in
                    let active = store.promptChips.contains(chip)
                    Button { store.togglePromptChip(chip) } label: {
                        Text(chip.rawValue)
                            .font(.system(size: 10, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? .white : AppleUI.secondaryLabel)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(active ? AppleUI.accentBlue : Color.black.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button {
                    store.pasteClipboardIntoCurrentInput(replaceAll: false)
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 9.5))
                        Text("粘贴")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundColor(AppleUI.accentBlue)
                }
                .buttonStyle(.plain)
                .help("粘贴剪贴板文本（也可直接按 ⌘V 或右键粘贴）")

                if !isEmpty {
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundColor(AppleUI.tertiaryLabel)
                    Button("清空") { store.promptRawInput = "" }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(AppleUI.tertiaryLabel)
                }
            }

            if isEmpty {
                // Clean clickable quick-start daily examples (zero clipped placeholder text!)
                VStack(alignment: .leading, spacing: 6) {
                    Text("点选一条日常大白话试试转化效果（\(activeTabScene.rawValue)）：")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(AppleUI.tertiaryLabel)

                    ForEach(activeTabScene.quickExamples, id: \.self) { ex in
                        Button {
                            store.promptRawInput = ex
                        } label: {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "quote.opening")
                                    .font(.system(size: 9))
                                    .foregroundColor(AppleUI.accentBlue.opacity(0.7))
                                    .padding(.top, 2)
                                Text(ex)
                                    .font(.system(size: 11))
                                    .foregroundColor(AppleUI.secondaryLabel)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.black.opacity(0.032))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Text(store.aiPolishedPrompt != nil ? "Skill 精修 · \(result.resolvedScene.rawValue)" : "五维初稿 · \(result.resolvedScene.rawValue)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(AppleUI.accentBlue)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        ForEach(result.guards.prefix(3), id: \.self) { g in
                            Text(g)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(AppleUI.accentBlue.opacity(0.88))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(AppleUI.accentBlue.opacity(0.09)))
                        }

                        Spacer(minLength: 2)
                        if store.isPolishingPrompt {
                            HStack(spacing: 3) {
                                ProgressView().scaleEffect(0.45).frame(width: 12, height: 12)
                                Text("精修中")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(AppleUI.tertiaryLabel)
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    if !result.matchedSkills.isEmpty && result.outputStyle == .agentContract {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(result.matchedSkills) { sk in
                                    let enabled = !store.excludedOptimizerSkillIDs.contains(sk.id)
                                    Button {
                                        store.toggleOptimizerSkill(sk.id)
                                    } label: {
                                        HStack(spacing: 2.5) {
                                            Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 8.5))
                                            Text("/\(sk.id)")
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .lineLimit(1)
                                        }
                                        .foregroundColor(enabled ? AppleUI.primaryLabel : AppleUI.tertiaryLabel)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule().fill(enabled ? Color.white.opacity(0.82) : Color.black.opacity(0.03))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .help("点击可开关是否挂载 /\(sk.id)")
                                }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    ScrollView {
                        Text(result.prompt)
                            .font(.system(size: 11))
                            .lineSpacing(2)
                            .foregroundColor(AppleUI.primaryLabel)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 1)
                            .textSelection(.enabled)
                    }
                }
                .padding(8.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.034)))
            }

            HStack(spacing: 8) {
                Button {
                    store.aiPolishedPrompt = nil
                    store.runDeepPolish(silent: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").font(.system(size: 10.5))
                        Text(store.isPolishingPrompt ? "Skill 精修中…" : "重新精修").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(AppleUI.primaryLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.055)))
                }
                .buttonStyle(.plain)
                .disabled(isEmpty || store.isPolishingPrompt)

                Button {
                    store.autoAIPolishEnabled.toggle()
                } label: {
                    Text(store.autoAIPolishEnabled ? "✓ 自动精修" : "自动精修")
                        .font(.system(size: 10.5, weight: store.autoAIPolishEnabled ? .medium : .regular))
                        .foregroundColor(store.autoAIPolishEnabled ? AppleUI.accentBlue : AppleUI.tertiaryLabel)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(store.autoAIPolishEnabled ? AppleUI.accentBlue.opacity(0.10) : Color.clear)
                        )
                }
                .buttonStyle(.plain)

                Spacer()

                Button { store.copyOptimizedPrompt() } label: {
                    Text("复制成品 Prompt")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isEmpty ? AppleUI.tertiaryLabel.opacity(0.4) : AppleUI.accentBlue))
                }
                .buttonStyle(.plain)
                .disabled(isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                VStack(spacing: 1) {
                    ForEach(Array(store.onlineResults.enumerated()), id: \.element.id) { idx, repo in
                        GitHubRepoRow(
                            repo: repo,
                            isHighlighted: idx == store.selectedIndex,
                            isPulling: store.pullingRepoIDs.contains(repo.id),
                            onHover: { if store.selectedIndex != idx { store.selectedIndex = idx } },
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
            if store.panelMode == .local, let detail = store.inspectedSkill {
                Text((detail.filePath as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(AppleUI.tertiaryLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if store.panelMode == .local, let item = store.highlightedSkill {
                Text(item.summary).font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1).truncationMode(.tail)
            } else if store.panelMode == .optimizer {
                Text("支持 ~/.config/skill-prompt-helper/prompt-profile.json 自定义")
                    .font(.system(size: 10)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1)
            } else if store.panelMode == .online {
                Text("拉取后自动软链到 ~/.agents/skills").font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel).lineLimit(1)
            } else {
                Text("\(store.visibleSkillCount) 个本地技能").font(.system(size: 10.5)).foregroundColor(AppleUI.tertiaryLabel)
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

// MARK: - 120Hz Native AppKit Skills TableView (Zero LazyVStack Hitch, Zero Scroll-Hover Thrashing)

final class FirstMouseButton: NSButton {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SkillRowCellView: NSTableCellView {
    static let cellID = NSUserInterfaceItemIdentifier("SkillRowCellView")

    static let primaryNS = NSColor(calibratedRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
    static let secondaryNS = NSColor(calibratedRed: 0.431, green: 0.431, blue: 0.451, alpha: 1.0)
    static let tertiaryNS = NSColor(calibratedRed: 0.525, green: 0.525, blue: 0.545, alpha: 1.0)
    static let accentBlueNS = NSColor(calibratedRed: 0.086, green: 0.255, blue: 0.478, alpha: 1.0)
    static let accentGoldNS = NSColor(calibratedRed: 0.788, green: 0.565, blue: 0.145, alpha: 1.0)
    static let highlightFillCG = NSColor(white: 0.0, alpha: 0.055).cgColor

    static let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    static let slugFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    static let copyFont = NSFont.systemFont(ofSize: 10, weight: .semibold)

    static let checkIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        return NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()
    static let plusIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
        return NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()
    static let minusIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
        return NSImage(systemSymbolName: "minus.circle", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()
    static let starFillIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .regular)
        return NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()
    static let starOutlineIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .regular)
        return NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()
    static let miniStarFillIcon: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .regular)
        return NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }()

    static let copyPillAttrTitle: NSAttributedString = {
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        return NSAttributedString(
            string: "复制",
            attributes: [
                .font: copyFont,
                .foregroundColor: NSColor.white,
                .paragraphStyle: p,
                .baselineOffset: -0.5
            ]
        )
    }()

    private let bgLayer = CALayer()
    private let checkView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let slugField = NSTextField(labelWithString: "")
    private let idleStarView = NSImageView()
    private let copyPillBtn = FirstMouseButton()
    private let multiBtn = FirstMouseButton()
    private let starBtn = FirstMouseButton()

    private(set) var isRowHighlighted: Bool = false
    private var isRowPinned: Bool = false
    private var isRowMultiSelected: Bool = false

    var onQuickCopy: (() -> Void)?
    var onToggleMulti: (() -> Void)?
    var onTogglePin: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        bgLayer.cornerRadius = 8
        bgLayer.cornerCurve = .continuous
        bgLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(bgLayer)

        checkView.image = Self.checkIcon
        checkView.contentTintColor = Self.accentBlueNS
        addSubview(checkView)

        titleField.font = Self.titleFont
        titleField.textColor = Self.primaryNS
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.cell?.truncatesLastVisibleLine = true
        addSubview(titleField)

        slugField.font = Self.slugFont
        slugField.textColor = Self.tertiaryNS
        slugField.alignment = .right
        slugField.lineBreakMode = .byTruncatingMiddle
        slugField.maximumNumberOfLines = 1
        addSubview(slugField)

        idleStarView.image = Self.miniStarFillIcon
        idleStarView.contentTintColor = Self.accentGoldNS.withAlphaComponent(0.85)
        addSubview(idleStarView)

        copyPillBtn.isBordered = false
        copyPillBtn.wantsLayer = true
        copyPillBtn.layer?.backgroundColor = Self.accentBlueNS.cgColor
        copyPillBtn.layer?.cornerRadius = 9.5
        copyPillBtn.layer?.cornerCurve = .continuous
        copyPillBtn.attributedTitle = Self.copyPillAttrTitle
        copyPillBtn.target = self
        copyPillBtn.action = #selector(handleCopyTap)
        copyPillBtn.toolTip = "一键复制触发指令（也可按 Enter）"
        addSubview(copyPillBtn)

        multiBtn.isBordered = false
        multiBtn.imagePosition = .imageOnly
        multiBtn.target = self
        multiBtn.action = #selector(handleMultiTap)
        multiBtn.toolTip = "加入组合多选"
        addSubview(multiBtn)

        starBtn.isBordered = false
        starBtn.imagePosition = .imageOnly
        starBtn.target = self
        starBtn.action = #selector(handleStarTap)
        starBtn.toolTip = "置顶常用"
        addSubview(starBtn)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func handleCopyTap() { onQuickCopy?() }
    @objc private func handleMultiTap() { onToggleMulti?() }
    @objc private func handleStarTap() { onTogglePin?() }

    func configure(skill: SkillItem, highlighted: Bool, pinned: Bool, multiSelected: Bool) {
        titleField.stringValue = skill.displayTitle
        slugField.stringValue = skill.id
        isRowPinned = pinned
        isRowMultiSelected = multiSelected
        isRowHighlighted = highlighted
        applyVisualState()
        needsLayout = true
    }

    func setHighlighted(_ highlighted: Bool) {
        guard isRowHighlighted != highlighted else { return }
        isRowHighlighted = highlighted
        applyVisualState()
        needsLayout = true
    }

    private func applyVisualState() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgLayer.backgroundColor = isRowHighlighted ? Self.highlightFillCG : NSColor.clear.cgColor
        CATransaction.commit()

        checkView.isHidden = !isRowMultiSelected
        let showActions = isRowHighlighted || isRowMultiSelected

        copyPillBtn.isHidden = !showActions
        multiBtn.isHidden = !showActions
        starBtn.isHidden = !showActions

        slugField.isHidden = showActions
        idleStarView.isHidden = showActions || !isRowPinned

        if showActions {
            multiBtn.image = isRowMultiSelected ? Self.minusIcon : Self.plusIcon
            multiBtn.contentTintColor = isRowMultiSelected ? Self.accentBlueNS : Self.secondaryNS
            starBtn.image = isRowPinned ? Self.starFillIcon : Self.starOutlineIcon
            starBtn.contentTintColor = isRowPinned ? Self.accentGoldNS : Self.tertiaryNS
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgLayer.frame = NSRect(x: 6, y: 0, width: max(0, w - 12), height: h)
        CATransaction.commit()

        var leftX: CGFloat = 16
        if isRowMultiSelected {
            checkView.frame = NSRect(x: leftX, y: floor((h - 14) * 0.5), width: 14, height: 14)
            leftX += 19
        }

        var rightEdge: CGFloat = w - 16
        let showActions = isRowHighlighted || isRowMultiSelected

        if showActions {
            let starW: CGFloat = 18
            rightEdge -= starW
            starBtn.frame = NSRect(x: rightEdge, y: floor((h - 18) * 0.5), width: starW, height: 18)

            rightEdge -= 4
            let multiW: CGFloat = 18
            rightEdge -= multiW
            multiBtn.frame = NSRect(x: rightEdge, y: floor((h - 18) * 0.5), width: multiW, height: 18)

            rightEdge -= 5
            let pillW: CGFloat = 36
            let pillH: CGFloat = 19
            rightEdge -= pillW
            copyPillBtn.frame = NSRect(x: rightEdge, y: floor((h - pillH) * 0.5), width: pillW, height: pillH)
            rightEdge -= 8
        } else {
            if isRowPinned {
                idleStarView.frame = NSRect(x: rightEdge - 12, y: floor((h - 12) * 0.5), width: 12, height: 12)
                rightEdge -= 17
            }
            let slugW: CGFloat = min(126, max(60, w * 0.35))
            let sh = slugField.intrinsicContentSize.height
            slugField.frame = NSRect(x: rightEdge - slugW, y: floor((h - sh) * 0.5), width: slugW, height: sh)
            rightEdge -= (slugW + 8)
        }

        let th = titleField.intrinsicContentSize.height
        let titleW = max(40, rightEdge - leftX)
        titleField.frame = NSRect(x: leftX, y: floor((h - th) * 0.5), width: titleW, height: th)
    }
}

final class SmoothSkillTableView: NSTableView {
    weak var coordinatorRef: NativeSkillsTableRepresentable.Coordinator?
    private var trackingAreaRef: NSTrackingArea?
    private(set) var isActivelyScrolling: Bool = false
    private var scrollSettleWork: DispatchWorkItem?
    private var lastHoverMouseScreenLoc: NSPoint = .zero
    private var pressedRow: Int = -1

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func scrollWheel(with event: NSEvent) {
        // Lock out hover/QuickLook mutations throughout the entire scroll & momentum glide for 120Hz butter smoothness!
        isActivelyScrolling = true
        lastHoverMouseScreenLoc = NSEvent.mouseLocation
        scrollSettleWork?.cancel()

        super.scrollWheel(with: event)

        let isEndPhase = (event.momentumPhase == .ended || event.momentumPhase == .cancelled) ||
            (event.phase == .ended && event.momentumPhase.isEmpty)
        let settleDelay: TimeInterval = isEndPhase ? 0.055 : 0.140

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.isActivelyScrolling = false
            if let win = self.window {
                let winPt = win.convertPoint(fromScreen: NSEvent.mouseLocation)
                let localPt = self.convert(winPt, from: nil)
                if self.visibleRect.contains(localPt) {
                    let r = self.row(at: localPt)
                    if r >= 0 {
                        self.coordinatorRef?.handleHoverRow(r, immediateStoreSync: true)
                    }
                }
            }
        }
        scrollSettleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
    }

    override func mouseMoved(with event: NSEvent) {
        if isActivelyScrolling {
            let curScreen = NSEvent.mouseLocation
            // Ignore synthetic mouseMoved fired by scrolling rows under a stationary cursor!
            if hypot(curScreen.x - lastHoverMouseScreenLoc.x, curScreen.y - lastHoverMouseScreenLoc.y) < 6.0 {
                return
            }
            isActivelyScrolling = false
            scrollSettleWork?.cancel()
        }
        lastHoverMouseScreenLoc = NSEvent.mouseLocation
        let pt = convert(event.locationInWindow, from: nil)
        let r = row(at: pt)
        if r >= 0 {
            coordinatorRef?.handleHoverRow(r, immediateStoreSync: false)
        }
    }

    override func mouseExited(with event: NSEvent) {
        coordinatorRef?.handleMouseExited()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let hit = hitTest(superview?.convert(pt, from: self) ?? pt),
           (hit is NSButton || hit.superview is NSButton) {
            super.mouseDown(with: event)
            return
        }
        pressedRow = row(at: pt)
        if pressedRow >= 0 {
            coordinatorRef?.handleHoverRow(pressedRow, immediateStoreSync: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedRow >= 0 else {
            super.mouseUp(with: event)
            return
        }
        let targetRow = pressedRow
        pressedRow = -1
        let pt = convert(event.locationInWindow, from: nil)
        guard row(at: pt) == targetRow else { return }
        let cmdHeld = event.modifierFlags.contains(.command)
        coordinatorRef?.handleRowBodyClick(row: targetRow, commandHeld: cmdHeld, clickCount: event.clickCount)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let pt = convert(event.locationInWindow, from: nil)
        let r = row(at: pt)
        guard r >= 0 else { return nil }
        return coordinatorRef?.buildContextMenu(for: r)
    }
}

struct NativeSkillsTableRepresentable: NSViewRepresentable {
    let store: SkillStore
    let items: [SkillItem]

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.wantsLayer = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.contentView.wantsLayer = true
        scroll.contentView.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)

        let table = SmoothSkillTableView()
        table.wantsLayer = true
        table.style = .fullWidth
        table.rowSizeStyle = .custom
        table.usesAutomaticRowHeights = false
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 34
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("MainCol"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)

        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.coordinatorRef = context.coordinator

        scroll.documentView = table
        context.coordinator.tableView = table
        context.coordinator.applyDataIfNeeded(items: items, store: store)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.applyDataIfNeeded(items: items, store: store)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let store: SkillStore
        weak var tableView: SmoothSkillTableView?
        private var items: [SkillItem] = []
        private var currentHighlightedRow: Int = 0
        private var lastPinnedSnapshot: Set<String> = []
        private var lastMultiSnapshot: [String] = []
        private var lastKeyboardScrollTrigger: Int = -1
        private var hoverStoreSyncWork: DispatchWorkItem?

        init(store: SkillStore) {
            self.store = store
        }

        func applyDataIfNeeded(items newItems: [SkillItem], store: SkillStore) {
            guard let tv = tableView else { return }

            let itemsChanged = (newItems != self.items)
            let pinsChanged = (store.pinnedIDs != lastPinnedSnapshot)
            let multiChanged = (store.multiSelectedIDs != lastMultiSnapshot)

            if itemsChanged || pinsChanged || multiChanged {
                self.items = newItems
                self.lastPinnedSnapshot = store.pinnedIDs
                self.lastMultiSnapshot = store.multiSelectedIDs
                self.currentHighlightedRow = min(max(0, store.selectedIndex), max(0, newItems.count - 1))
                tv.reloadData()
                if itemsChanged && !newItems.isEmpty {
                    tv.scrollRowToVisible(0)
                }
            }

            if lastKeyboardScrollTrigger != store.keyboardScrollTrigger {
                lastKeyboardScrollTrigger = store.keyboardScrollTrigger
                let target = min(max(0, store.selectedIndex), max(0, items.count - 1))
                setHighlightedRowFast(target)
                if target < items.count {
                    tv.scrollRowToVisible(target)
                }
            }
        }

        private func setHighlightedRowFast(_ newRow: Int) {
            guard let tv = tableView, newRow != currentHighlightedRow else { return }
            let oldRow = currentHighlightedRow
            currentHighlightedRow = newRow
            if oldRow >= 0 && oldRow < items.count,
               let oldCell = tv.view(atColumn: 0, row: oldRow, makeIfNecessary: false) as? SkillRowCellView {
                oldCell.setHighlighted(false)
            }
            if newRow >= 0 && newRow < items.count,
               let newCell = tv.view(atColumn: 0, row: newRow, makeIfNecessary: false) as? SkillRowCellView {
                newCell.setHighlighted(true)
            }
        }

        func handleHoverRow(_ row: Int, immediateStoreSync: Bool) {
            guard row >= 0 && row < items.count else { return }
            setHighlightedRowFast(row)

            hoverStoreSyncWork?.cancel()
            let skill = items[row]
            if immediateStoreSync {
                if store.selectedIndex != row { store.selectedIndex = row }
                if store.hoveredSkill?.id != skill.id { store.hoveredSkill = skill }
            } else {
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    if self.store.selectedIndex != row { self.store.selectedIndex = row }
                    if self.store.hoveredSkill?.id != skill.id { self.store.hoveredSkill = skill }
                }
                hoverStoreSyncWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.036, execute: work)
            }
        }

        func handleMouseExited() {
            hoverStoreSyncWork?.cancel()
            if store.hoveredSkill != nil {
                store.hoveredSkill = nil
            }
        }

        func handleRowBodyClick(row: Int, commandHeld: Bool, clickCount: Int) {
            guard row >= 0 && row < items.count else { return }
            let skill = items[row]
            if commandHeld {
                store.toggleMultiSelect(skill.id)
            } else if clickCount >= 2 {
                store.copySingle(skill)
            } else {
                store.inspectedSkill = skill
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            items.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0 && row < items.count else { return nil }
            let skill = items[row]
            let cell: SkillRowCellView
            if let reused = tableView.makeView(withIdentifier: SkillRowCellView.cellID, owner: nil) as? SkillRowCellView {
                cell = reused
            } else {
                cell = SkillRowCellView(frame: NSRect(x: 0, y: 0, width: tableView.bounds.width, height: 34))
                cell.identifier = SkillRowCellView.cellID
            }

            cell.configure(
                skill: skill,
                highlighted: row == currentHighlightedRow,
                pinned: store.pinnedIDs.contains(skill.id),
                multiSelected: store.multiSelectedIDs.contains(skill.id)
            )
            cell.onQuickCopy = { [weak self] in self?.store.copySingle(skill) }
            cell.onToggleMulti = { [weak self] in self?.store.toggleMultiSelect(skill.id) }
            cell.onTogglePin = { [weak self] in self?.store.togglePin(skill.id) }
            return cell
        }

        // Context Menu
        private var contextTargetSkill: SkillItem?

        func buildContextMenu(for row: Int) -> NSMenu? {
            guard row >= 0 && row < items.count else { return nil }
            let skill = items[row]
            contextTargetSkill = skill
            handleHoverRow(row, immediateStoreSync: true)

            let isMulti = store.multiSelectedIDs.contains(skill.id)
            let isPin = store.pinnedIDs.contains(skill.id)

            let menu = NSMenu()
            menu.addItem(makeItem("查看技能详情", #selector(ctxInspect)))
            menu.addItem(makeItem("复制触发指令", #selector(ctxCopy)))
            menu.addItem(makeItem(isMulti ? "移出组合多选" : "加入组合多选", #selector(ctxMulti)))
            menu.addItem(makeItem(isPin ? "取消常用置顶" : "设为常用置顶", #selector(ctxPin)))
            menu.addItem(.separator())
            menu.addItem(makeItem("复制 SKILL.md 路径", #selector(ctxCopyPath)))
            menu.addItem(makeItem("打开 SKILL.md", #selector(ctxOpenFile)))
            return menu
        }

        private func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }

        @objc private func ctxInspect() { if let s = contextTargetSkill { store.inspectedSkill = s } }
        @objc private func ctxCopy() { if let s = contextTargetSkill { store.copySingle(s) } }
        @objc private func ctxMulti() { if let s = contextTargetSkill { store.toggleMultiSelect(s.id) } }
        @objc private func ctxPin() { if let s = contextTargetSkill { store.togglePin(s.id) } }
        @objc private func ctxCopyPath() { if let s = contextTargetSkill { store.copySkillPath(s) } }
        @objc private func ctxOpenFile() { if let s = contextTargetSkill { store.openSkillFile(s) } }
    }
}

// MARK: - Full Clicked Skill Detail View (Inside Popover) & Side Hover Quick-Look Card

struct SkillFullDetailView: View {
    let skill: SkillItem
    let isPinned: Bool
    let format: TriggerFormat
    let onBack: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onUseInOptimizer: () -> Void
    let onOpenFile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top breadcrumb bar
            HStack(spacing: 6) {
                Button(action: onBack) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("返回列表")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(AppleUI.accentBlue)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(skill.harnesses.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundColor(AppleUI.tertiaryLabel)

                Button(action: onTogglePin) {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(.system(size: 12))
                        .foregroundColor(isPinned ? AppleUI.accentGold : AppleUI.tertiaryLabel)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // Title & trigger slug
                    VStack(alignment: .leading, spacing: 4) {
                        Text(skill.displayTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(AppleUI.primaryLabel)

                        Text(format.format(skills: [skill.id]).trimmingCharacters(in: .whitespaces))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(AppleUI.accentBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(AppleUI.accentBlue.opacity(0.09))
                            )
                    }

                    // Full un-truncated description
                    VStack(alignment: .leading, spacing: 4) {
                        Text("触发时机与核心职责")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AppleUI.tertiaryLabel)
                        Text(skill.summary.isEmpty ? "暂无简介" : skill.summary)
                            .font(.system(size: 12))
                            .lineSpacing(2.5)
                            .foregroundColor(AppleUI.primaryLabel)
                            .textSelection(.enabled)
                    }

                    // Key Sections Outline
                    if !skill.sections.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("内置流程与章节")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(AppleUI.tertiaryLabel)
                            VStack(alignment: .leading, spacing: 3.5) {
                                ForEach(skill.sections, id: \.self) { sec in
                                    HStack(alignment: .top, spacing: 6) {
                                        Circle()
                                            .fill(AppleUI.accentBlue.opacity(0.55))
                                            .frame(width: 4.5, height: 4.5)
                                            .padding(.top, 5)
                                        Text(sec)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(AppleUI.secondaryLabel)
                                    }
                                }
                            }
                        }
                    }

                    // Raw SKILL.md Excerpt
                    if !skill.bodyExcerpt.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("SKILL.md 正文速览")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(AppleUI.tertiaryLabel)
                                Spacer()
                                Button("在编辑器中打开 ↗") { onOpenFile() }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(AppleUI.accentBlue)
                            }
                            Text(skill.bodyExcerpt)
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineSpacing(2)
                                .foregroundColor(AppleUI.secondaryLabel)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.black.opacity(0.035))
                                )
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .clipped()

            // Bottom Action Bar
            HStack(spacing: 8) {
                Button(action: onUseInOptimizer) {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 10.5))
                        Text("带入 Prompt 优化")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(AppleUI.primaryLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.black.opacity(0.055))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onCopy) {
                    Text("复制 \(format.shortLabel)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(AppleUI.accentBlue)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SideQuickLookCardView: View {
    @ObservedObject var model: QuickLookModel

    var body: some View {
        if let skill = model.skill {
            ZStack {
                VisualEffectBackdrop(cornerRadius: 14)
                AppleUI.glassTint
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(skill.displayTitle)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(AppleUI.primaryLabel)
                            .lineLimit(1)
                        Spacer()
                        Text(skill.category.rawValue)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(AppleUI.accentBlue)
                    }

                    Text("/\(skill.id)  ·  \(skill.harnesses.joined(separator: " / "))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(AppleUI.tertiaryLabel)
                        .lineLimit(1)

                    Rectangle().fill(AppleUI.hairline).frame(height: 0.5)

                    Text(skill.summary.isEmpty ? "暂无简介" : skill.summary)
                        .font(.system(size: 11.5))
                        .lineSpacing(2)
                        .foregroundColor(AppleUI.primaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(6)

                    if !skill.sections.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("核心章节")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(AppleUI.tertiaryLabel)
                            ForEach(Array(skill.sections.prefix(4)), id: \.self) { sec in
                                Text("· \(sec)")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(AppleUI.secondaryLabel)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.top, 2)
                    }

                    Spacer(minLength: 0)

                    Text("单击该行看完整正文 · 双击或点「复制」直接使用")
                        .font(.system(size: 9.5))
                        .foregroundColor(AppleUI.tertiaryLabel)
                }
                .padding(12)
            }
            .frame(width: 264, height: 256)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.6)
                    .allowsHitTesting(false)
            )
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
    var onUnfocusedPaste: (() -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private func normalizedCommandKey(for event: NSEvent) -> String {
        if let chars = event.charactersIgnoringModifiers?.lowercased(),
           let scalar = chars.unicodeScalars.first,
           scalar.isASCII {
            return String(scalar)
        }
        // Fallback when non-Latin IME returns non-ASCII characters while Command is held
        switch Int(event.keyCode) {
        case kVK_ANSI_A: return "a"
        case kVK_ANSI_C: return "c"
        case kVK_ANSI_V: return "v"
        case kVK_ANSI_X: return "x"
        case kVK_ANSI_Z: return "z"
        default: return ""
        }
    }

    private func dispatchToFirstResponder(_ action: Selector, requireEditable: Bool = false) -> Bool {
        var responder: NSResponder? = self.firstResponder
        while let current = responder {
            if current.responds(to: action) {
                if requireEditable, let textResp = current as? NSText, !textResp.isEditable {
                    responder = current.nextResponder
                    continue
                }
                _ = current.perform(action, with: self)
                return true
            }
            responder = current.nextResponder
        }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        // Ignore CapsLock / Function / NumericPad flags so ⌘V always works even with CapsLock ON
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = normalizedCommandKey(for: event)

        if mods == [.command] {
            switch key {
            case "v":
                if let tv = firstResponder as? NSTextView, tv.isEditable {
                    tv.pasteAsPlainText(self)
                    return true
                }
                if dispatchToFirstResponder(#selector(NSText.paste(_:)), requireEditable: true) {
                    return true
                }
                if onUnfocusedPaste?() == true {
                    return true
                }
            case "c":
                if dispatchToFirstResponder(#selector(NSText.copy(_:))) { return true }
            case "x":
                if dispatchToFirstResponder(#selector(NSText.cut(_:)), requireEditable: true) { return true }
            case "a":
                if dispatchToFirstResponder(#selector(NSText.selectAll(_:))) { return true }
            case "z":
                if let undo = firstResponder?.undoManager, undo.canUndo {
                    undo.undo()
                    return true
                }
                if dispatchToFirstResponder(Selector(("undo:")), requireEditable: true) { return true }
            default:
                break
            }
        } else if mods == [.command, .shift] && key == "z" {
            if let undo = firstResponder?.undoManager, undo.canRedo {
                undo.redo()
                return true
            }
            if dispatchToFirstResponder(Selector(("redo:")), requireEditable: true) { return true }
        } else if (mods == [.command, .option, .shift] || mods == [.command, .shift]) && key == "v" {
            if let tv = firstResponder as? NSTextView, tv.isEditable {
                tv.pasteAsPlainText(self)
                return true
            }
            if onUnfocusedPaste?() == true { return true }
        }

        return super.performKeyEquivalent(with: event)
    }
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
    var quickLookPanel: PetFloatingPanel!
    var petPanel: PetFloatingPanel!
    weak var petHostView: InteractivePetHostView?
    let hotkeyManager = GlobalHotkeyManager()
    var globalClickMonitor: Any?
    private var clipboardWatchTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var isSyncingWindowMove: Bool = false
    private var isDockedLeftOfPet: Bool = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        setupStatusItem()
        setupPickerPanel()
        setupQuickLookPanel()
        setupPetPanel()
        setupHotkeys()
        setupOutsideClickMonitor()
        setupQuickLookBindings()
        setupClipboardWatcher()

        store.onRequestClosePanel = { [weak self] in self?.hidePickerPanel() }
        store.onPetVisibilityChanged = { [weak self] visible in
            guard let self = self else { return }
            self.petHostView?.setAnimationPaused(!visible)
            if visible { self.petPanel.orderFrontRegardless() } else { self.petPanel.orderOut(nil) }
        }
        store.onPetScaleChanged = { [weak self] newScale in
            guard let self = self else { return }
            var frame = self.petPanel.frame
            frame.size = newScale.windowSize
            self.petPanel.setFrame(frame, display: true, animate: true)
            self.petHostView?.frame = NSRect(origin: .zero, size: newScale.windowSize)
            if self.pickerPanel.isVisible {
                self.syncPickerToPet(preserveDockSide: true)
            }
        }
        store.onHotkeyChanged = { [weak self] preset in self?.hotkeyManager.register(preset: preset) }

        if CommandLine.arguments.contains("--open-on-launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                self?.showPickerPanel(anchorToPet: true)
            }
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "关闭面板", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 SkillFloat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        let pastePlainItem = NSMenuItem(title: "粘贴并匹配样式", action: #selector(NSTextView.pasteAsPlainText(_:)), keyEquivalent: "V")
        pastePlainItem.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(pastePlainItem)
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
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
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "逗一下奶龙 · 摸臀耍帅", action: #selector(pokeMascotFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "墨镜大佬 · 拍臀比枪秀", action: #selector(celebrateMascotFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "犯困揉眼 · 打个大哈欠", action: #selector(sleepyMascotFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "气鼓鼓暴走 · 叉腰跺脚", action: #selector(angryMascotFromMenu), keyEquivalent: ""))
        menu.addItem(.separator())
        let clipSenseItem = NSMenuItem(title: "剪贴板灵光搭话 (复制口语自动弹窗)", action: #selector(toggleClipSenseFromMenu), keyEquivalent: "")
        clipSenseItem.state = store.clipboardSenseEnabled ? .on : .off
        menu.addItem(clipSenseItem)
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
    @objc private func pokeMascotFromMenu() { store.triggerSassyPoke() }
    @objc private func celebrateMascotFromMenu() { store.triggerCelebration(speech: "墨镜一戴，Prompt 我最帅") }
    @objc private func sleepyMascotFromMenu() { store.triggerSleepyYawn() }
    @objc private func angryMascotFromMenu() { store.triggerAngryTantrum() }
    @objc private func toggleClipSenseFromMenu() { store.clipboardSenseEnabled.toggle() }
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
        panel.onUnfocusedPaste = { [weak self] in
            self?.store.pasteClipboardIntoCurrentInput(replaceAll: false) ?? false
        }
        let hosting = NSHostingView(rootView: SkillPickerView(store: store))
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 16
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true
        panel.contentView = hosting
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.updateQuickLookVisibility()
            if !self.isSyncingWindowMove && !self.store.petAnimator.isDragging && self.store.showFloatingPet && self.petPanel.isVisible {
                self.syncPetToPicker()
            }
        }
        self.pickerPanel = panel
    }

    private func setupQuickLookPanel() {
        let panel = PetFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 264, height: 256),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .aqua)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        let qlHosting = NSHostingView(rootView: SideQuickLookCardView(model: store.quickLookModel))
        qlHosting.wantsLayer = true
        qlHosting.layer?.cornerRadius = 14
        qlHosting.layer?.cornerCurve = .continuous
        qlHosting.layer?.masksToBounds = true
        panel.contentView = qlHosting
        self.quickLookPanel = panel
    }

    private func setupQuickLookBindings() {
        Publishers.CombineLatest4(
            store.$hoveredSkill,
            store.$inspectedSkill,
            store.$panelMode,
            store.$isPanelOpen
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateQuickLookVisibility()
        }
        .store(in: &cancellables)
    }

    private func updateQuickLookVisibility() {
        guard store.isPanelOpen,
              pickerPanel.isVisible,
              store.panelMode == .local,
              store.inspectedSkill == nil,
              let hovered = store.hoveredSkill else {
            if quickLookPanel?.isVisible == true {
                quickLookPanel?.orderOut(nil)
            }
            if store.quickLookModel.skill != nil {
                store.quickLookModel.skill = nil
            }
            return
        }
        if store.quickLookModel.skill?.id != hovered.id {
            store.quickLookModel.skill = hovered
        }
        let pf = pickerPanel.frame
        let activeScreen = NSScreen.screens.first(where: { $0.frame.intersects(pf) }) ?? NSScreen.main
        let vf = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let qw: CGFloat = 264
        let qh: CGFloat = 256

        var qx = pf.minX - qw - 8
        if qx < vf.minX + 8 {
            qx = pf.maxX + 8
        }
        let qy = min(max(vf.minY + 12, pf.maxY - qh - 44), vf.maxY - qh - 12)
        quickLookPanel.setFrameOrigin(NSPoint(x: qx, y: qy))
        if !quickLookPanel.isVisible {
            quickLookPanel.orderFrontRegardless()
        }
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
        hostView.onDragged = { [weak self] in
            guard let self = self, self.pickerPanel.isVisible else { return }
            self.syncPickerToPet(preserveDockSide: true)
        }
        hostView.onFeedText = { [weak self] droppedText in
            guard let self = self else { return }
            self.store.promptRawInput = droppedText
            self.store.switchMode(.optimizer)
            self.showPickerPanel(anchorToPet: true)
            self.store.triggerCelebration(speech: "收到投喂！精修中…")
        }
        hostView.onAcceptClipboardOffer = { [weak self] copiedText in
            guard let self = self else { return }
            self.store.promptRawInput = copiedText
            self.store.switchMode(.optimizer)
            self.showPickerPanel(anchorToPet: true)
            self.store.triggerCelebration(speech: "秒接活！正在精修…")
        }
        hostView.autoresizingMask = [.width, .height]
        panel.contentView = hostView
        self.petHostView = hostView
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

    static func isNaturalLanguageClipboardCandidate(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 10 && s.count <= 600 else { return false }
        let blockedPrefixes = ["/", "~", "http://", "https://", "git@", "sk-", "ghp_", "{", "[", "<", "export ", "cd ", "python", "$"]
        for p in blockedPrefixes where s.lowercased().hasPrefix(p) { return false }
        if s.contains("【执行约束】") || s.contains("SELF_TEST_OK") || PromptOptimizerService.shared.isLikelyAlreadyOptimized(s) {
            return false
        }
        let cjkCount = s.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        if cjkCount >= 4 { return true }
        let words = s.split(whereSeparator: { $0.isWhitespace })
        return words.count >= 4
    }

    private func setupClipboardWatcher() {
        store.lastInternalClipboardCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 1.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let pb = NSPasteboard.general
            let current = pb.changeCount
            guard current != self.store.lastInternalClipboardCount else { return }
            self.store.lastInternalClipboardCount = current
            guard self.store.clipboardSenseEnabled,
                  self.store.showFloatingPet,
                  !self.store.isPanelOpen,
                  let text = pb.string(forType: .string),
                  Self.isNaturalLanguageClipboardCandidate(text) else { return }
            self.store.offerClipboardForOptimizer(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        timer.tolerance = 0.35
        RunLoop.main.add(timer, forMode: .common)
        clipboardWatchTimer = timer
    }

    private func setupOutsideClickMonitor() {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.pickerPanel.isVisible, !self.store.isPanelPinned else { return }
            let mouseLoc = NSEvent.mouseLocation
            if NSMouseInRect(mouseLoc, self.pickerPanel.frame, false) || NSMouseInRect(mouseLoc, self.petPanel.frame, false) {
                return
            }
            self.hidePickerPanel()
        }
    }

    func togglePickerPanel(anchorToPet: Bool = true) {
        if pickerPanel.isVisible { hidePickerPanel() } else { showPickerPanel(anchorToPet: anchorToPet) }
    }

    func showPickerPanel(anchorToPet: Bool = true) {
        if anchorToPet {
            petHostView?.snapOutFromEdgePeekIfNeeded()
        }
        positionPickerPanel(anchorToPet: anchorToPet)
        store.isPanelOpen = true
        pickerPanel.makeKeyAndOrderFront(nil)
        if store.panelMode == .optimizer {
            store.focusPromptTrigger += 1
        } else {
            store.focusSearchTrigger += 1
        }
        // Incremental stat()-cached scan in background so opening panel is 0ms instant!
        store.reloadSkillsAsync()
    }

    func hidePickerPanel() {
        store.isPanelOpen = false
        store.hoveredSkill = nil
        quickLookPanel?.orderOut(nil)
        pickerPanel.orderOut(nil)
    }

    private func positionPickerPanel(anchorToPet: Bool) {
        if anchorToPet && petPanel.isVisible {
            syncPickerToPet(preserveDockSide: false)
            return
        }
        let mouseLoc = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        let vf = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pw = SkillPickerView.panelWidth
        let ph = SkillPickerView.panelHeight
        let targetX = min(max(vf.minX + 12, vf.midX - pw / 2), vf.maxX - pw - 12)
        let targetY = min(max(vf.minY + 12, vf.minY + vf.height * 0.56 - ph / 2), vf.maxY - ph - 12)
        isSyncingWindowMove = true
        pickerPanel.setFrameOrigin(NSPoint(x: targetX, y: targetY))
        isSyncingWindowMove = false
        updateQuickLookVisibility()
    }

    /// Smoothly docks & moves `pickerPanel` (+ `quickLookPanel`) alongside `petPanel` with edge-aware side hysteresis
    func syncPickerToPet(preserveDockSide: Bool) {
        let pf = petPanel.frame
        let petCenter = NSPoint(x: pf.midX, y: pf.midY)
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(petCenter, $0.frame, false) })
            ?? NSScreen.screens.first(where: { $0.frame.intersects(pf) })
            ?? NSScreen.main
        let vf = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pw = SkillPickerView.panelWidth
        let ph = SkillPickerView.panelHeight
        let gap: CGFloat = 6

        let leftCandidate = pf.minX - pw - gap
        let rightCandidate = pf.maxX + gap
        let fitsLeft = (leftCandidate >= vf.minX + 10)
        let fitsRight = (rightCandidate + pw <= vf.maxX - 10)

        if !preserveDockSide {
            if pf.midX > vf.midX {
                isDockedLeftOfPet = fitsLeft || !fitsRight
            } else {
                isDockedLeftOfPet = !fitsRight && fitsLeft
            }
        } else {
            // Hysteresis: keep current side during drag unless pushed off-screen while opposite side fits!
            if isDockedLeftOfPet && !fitsLeft && fitsRight {
                isDockedLeftOfPet = false
            } else if !isDockedLeftOfPet && !fitsRight && fitsLeft {
                isDockedLeftOfPet = true
            }
        }

        var targetX = isDockedLeftOfPet ? leftCandidate : rightCandidate
        var targetY = pf.minY - 6
        targetX = min(max(vf.minX + 10, targetX), vf.maxX - pw - 10)
        targetY = min(max(vf.minY + 10, targetY), vf.maxY - ph - 10)

        isSyncingWindowMove = true
        pickerPanel.setFrameOrigin(NSPoint(x: targetX, y: targetY))
        isSyncingWindowMove = false
        updateQuickLookVisibility()
    }

    /// Smoothly brings `petPanel` along when the user directly drags `pickerPanel` by its chrome
    func syncPetToPicker() {
        let pk = pickerPanel.frame
        let pkCenter = NSPoint(x: pk.midX, y: pk.midY)
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(pkCenter, $0.frame, false) })
            ?? NSScreen.screens.first(where: { $0.frame.intersects(pk) })
            ?? NSScreen.main
        let vf = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let petSize = petPanel.frame.size
        let gap: CGFloat = 6

        // If picker is docked left of pet, pet sits on picker's right (pk.maxX + gap); otherwise on picker's left
        let petRightOfPicker = pk.maxX + gap
        let petLeftOfPicker = pk.minX - petSize.width - gap
        let fitsPetOnRight = (petRightOfPicker + petSize.width <= vf.maxX - 6)
        let fitsPetOnLeft = (petLeftOfPicker >= vf.minX + 6)

        if isDockedLeftOfPet && !fitsPetOnRight && fitsPetOnLeft {
            isDockedLeftOfPet = false
        } else if !isDockedLeftOfPet && !fitsPetOnLeft && fitsPetOnRight {
            isDockedLeftOfPet = true
        }

        var petX = isDockedLeftOfPet ? petRightOfPicker : petLeftOfPicker
        var petY = pk.minY + 6
        petX = min(max(vf.minX + 6, petX), vf.maxX - petSize.width - 6)
        petY = min(max(vf.minY + 6, petY), vf.maxY - petSize.height - 6)

        isSyncingWindowMove = true
        petPanel.setFrameOrigin(NSPoint(x: petX, y: petY))
        isSyncingWindowMove = false
        UserDefaults.standard.set(petX, forKey: "sf_pill_x")
        UserDefaults.standard.set(petY, forKey: "sf_pill_y")
    }
}

// MARK: - CLI Self-Test

if CommandLine.arguments.contains("--self-test") {
    let t0 = CFAbsoluteTimeGetCurrent()
    let skills = SkillScanner.scanAll()
    let t1 = CFAbsoluteTimeGetCurrent()
    _ = SkillScanner.scanAll()
    let t2 = CFAbsoluteTimeGetCurrent()
    let coldMs = String(format: "%.2f", (t1 - t0) * 1000)
    let hotMs = String(format: "%.2f", (t2 - t1) * 1000)
    let nonBuiltin = skills.filter { !$0.isSystemBuiltin }
    let emptyDesc = skills.filter { $0.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    print("SELF_TEST_OK total=\(skills.count) user_skills=\(nonBuiltin.count) empty_summaries=\(emptyDesc.count) scan_cold_ms=\(coldMs) scan_cached_ms=\(hotMs) custom_mascot=\(MascotSprites.shared.hasCustomMascot) tracks=[\(MascotSprites.shared.trackSummary)]")
    if CommandLine.arguments.contains("--test-optimizer") {
        let cases: [(String, PromptOutputStyle, Set<PromptModifierChip>)] = [
            ("我脑子里有个做AI小工具的想法但很乱，帮我理出最核心的MVP切入点、取舍和第一步怎么做", .agentContract, []),
            ("帮我给新产品做一个硅谷风发布片，用我现有的真实页面，不要太AI，配个大片音乐", .agentContract, []),
            ("这个弹窗向下滑动的时候还是有点卡，查一下原因修好，其他逻辑别动", .agentContract, [.keepLocal]),
            ("用seed dream和happy wan做个5秒年轻人在阴天窗边抬头看雨停的电影感镜头，先给我看首帧", .agentContract, []),
            ("用seed dream和happy wan做个5秒年轻人在阴天窗边抬头看雨停的电影感镜头", .modelDirect, [])
        ]
        for (idx, item) in cases.enumerated() {
            let res = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
                rawInput: item.0,
                selectedScene: .auto,
                outputStyle: item.1,
                chips: item.2,
                format: .slash,
                allSkills: skills
            )
            print("=== CASE \(idx + 1) [\(res.resolvedScene.rawValue) · \(res.polarity.rawValue) · \(res.outputStyle.rawValue)] guards=\(res.guards) skills=\(res.activeSkills.map(\.id)) ===")
            print(res.prompt)
        }

        // Deterministic v2.0 assertions
        let aigcAgent = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: "用seed dream和happy wan做个5秒角色挥手镜头",
            selectedScene: .auto,
            outputStyle: .agentContract,
            chips: [.englishUI],
            format: .slash,
            allSkills: skills
        )
        let aigcDirect = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: "用seed dream和happy wan做个5秒角色挥手镜头",
            selectedScene: .auto,
            outputStyle: .modelDirect,
            chips: [],
            format: .slash,
            allSkills: skills
        )
        let launchRes = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: "帮我给新产品做一个硅谷风发布片",
            selectedScene: .auto,
            outputStyle: .agentContract,
            chips: [],
            format: .slash,
            allSkills: skills
        )
        guard aigcAgent.resolvedScene == .aigc,
              aigcAgent.prompt.contains("Seedream 5.0 Pro"),
              aigcAgent.prompt.contains("HappyWan"),
              aigcAgent.prompt.contains("纯英文"),
              aigcDirect.prompt.contains("Stage 1 · Seedream 5.0 Pro"),
              aigcDirect.prompt.contains("Stage 2 · HappyWan"),
              launchRes.prompt.contains("style_lookbook.py"),
              launchRes.prompt.contains("清爽浅白底/毛玻璃 2D") else {
            print("OPTIMIZER_V2_ASSERTION_FAILED")
            exit(1)
        }

        // Recursive Re-Entry Idempotence Test: f(f(x)) == f(x) and f(f(f(x))) == f(x) (ZERO prompt inflation!)
        let p1Agent = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: "用seed dream和happy wan做个5秒角色挥手镜头",
            selectedScene: .auto,
            outputStyle: .agentContract,
            chips: [],
            format: .slash,
            allSkills: skills
        )
        let p2Agent = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: p1Agent.prompt,
            selectedScene: .auto,
            outputStyle: .agentContract,
            chips: [],
            format: .slash,
            allSkills: skills
        )
        let p3Agent = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: p2Agent.prompt,
            selectedScene: .auto,
            outputStyle: .agentContract,
            chips: [],
            format: .slash,
            allSkills: skills
        )

        let p2Direct = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: aigcDirect.prompt,
            selectedScene: .auto,
            outputStyle: .modelDirect,
            chips: [],
            format: .slash,
            allSkills: skills
        )

        let fakePolishedLLM = """
        /ai-video-prompt-director /ai-video-prompt-preflight 请按导演分镜流程，采用 Seedream 5.0 Pro（首帧）+ HappyWan（视频生成）双模管线完成一个 5 秒潮玩风镜头：蓝金奶龙在办公桌上揉眼打哈欠。先只出首帧，不要直接开视频；首帧必须让人一眼看出蓄势状态。

        请先交付镜头表和 5 项零歧义镜头契约，再给 Seedream 5.0 Pro 首帧总览图。

        首帧美术与光线要去 AI 味：用单一有源主光配 4:1 负补光滚降暗部。

        等首帧确认后，再写 HappyWan 的视频稿：删掉首帧静态复述，只写 80–140 词动作因果链。

        严格去 AI 味：禁用发光状态圆点药丸、全大写等宽眉标、赛博斜杠编号。
        """
        let unwrappedLLM = PromptOptimizerService.shared.unwrapOptimizedEnvelope(fakePolishedLLM)
        print("IDEMPOTENCE_TEST agent_len=(\(p1Agent.prompt.count) -> \(p2Agent.prompt.count) -> \(p3Agent.prompt.count)) direct_len=(\(aigcDirect.prompt.count) -> \(p2Direct.prompt.count)) unwrapped_llm=[\(unwrappedLLM.coreIntent)]")
        guard p1Agent.prompt == p2Agent.prompt,
              p2Agent.prompt == p3Agent.prompt,
              p2Agent.wasReoptimizedIdempotently,
              aigcDirect.prompt == p2Direct.prompt,
              unwrappedLLM.wasAlreadyOptimized,
              unwrappedLLM.coreIntent.count < 80 else {
            print("IDEMPOTENCE_TEST_FAILED")
            exit(1)
        }
        // Meta-Requirement Guard Test: even when outputStyle == .modelDirect, a model-tiering requirement MUST route to .daily (NOT .aigc) and NEVER hallucinate a camera shot!
        let reqSample = "但是也需要帮我做一个分级吧 我可以选 根据不同需求的视频内容 选择目前的模型来制作 视频和图片 都需要 也不是固定 seedream/什么的 我有的 api 就是 nanobanana 和 gpt 这几个要善用一下 不要浪费"
        let reqCompiled = PromptOptimizerService.shared.buildLocalOptimizedPrompt(
            rawInput: reqSample,
            selectedScene: .auto,
            outputStyle: .modelDirect,
            chips: [],
            format: .slash,
            allSkills: skills
        )
        print("META_REQ_TEST scene=\(reqCompiled.resolvedScene.rawValue) guards=\(reqCompiled.guards) hasStage1=\(reqCompiled.prompt.contains("Stage 1"))")
        guard reqCompiled.resolvedScene == .daily,
              !reqCompiled.prompt.contains("Stage 1"),
              reqCompiled.guards.contains("需求规格"),
              reqCompiled.guards.contains("自动切Agent") else {
            print("META_REQ_TEST_FAILED")
            exit(1)
        }
        print("OPTIMIZER_V2_ALL_ASSERTIONS_PASSED")

        if CommandLine.arguments.contains("--test-llm") {
            let sem = DispatchSemaphore(value: 0)
            let sample = reqSample
            let local = reqCompiled
            let prefix = local.activeSkills.isEmpty ? "" : TriggerFormat.slash.format(skills: local.activeSkills.map(\.id)).trimmingCharacters(in: .whitespaces)
            PromptOptimizerService.shared.deepPolishWithLLM(
                rawInput: sample,
                draft: local,
                chips: [],
                skillPrefix: prefix
            ) { result in
                print("=== LIVE SKILL-DRIVEN LLM REWRITE (v3.0 Requirement Prompt) ===")
                switch result {
                case .success(let text): print(text)
                case .failure(let err): print("ERR:", err.localizedDescription)
                }
                sem.signal()
            }
            // Spin the main run loop (completion is delivered on the main queue) instead of hard-blocking it.
            let deadline = Date().addingTimeInterval(100)
            while sem.wait(timeout: .now()) == .timedOut && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
        }
    }
    if CommandLine.arguments.contains("--test-paste") {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let store = SkillStore()
            store.autoAIPolishEnabled = false
            let panel = PickerFloatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: SkillPickerView.panelWidth, height: SkillPickerView.panelHeight),
                styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.onUnfocusedPaste = { store.pasteClipboardIntoCurrentInput(replaceAll: false) }
            let hosting = NSHostingView(rootView: SkillPickerView(store: store))
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 16
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true
        panel.contentView = hosting
            panel.contentView?.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))

            let pb = NSPasteboard.general
            let savedClip = pb.string(forType: .string)

            // 1. Test ⌘V in Prompt Optimizer while focused (including CapsLock ON + Chinese IME simulation)
            store.switchMode(.optimizer)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            pb.clearContents()
            pb.setString("测试粘贴第一段口语Prompt内容", forType: .string)
            let cmdVEvent1 = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [.command, .capsLock],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                characters: "Ｖ",
                charactersIgnoringModifiers: "Ｖ",
                isARepeat: false,
                keyCode: UInt16(kVK_ANSI_V)
            )!
            let handled1 = panel.performKeyEquivalent(with: cmdVEvent1)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let result1 = store.promptRawInput

            // 2. Test ⌘V when no text view is firstResponder (unfocused fallback)
            panel.makeFirstResponder(nil)
            pb.clearContents()
            pb.setString("追加粘贴第二段", forType: .string)
            let cmdVEvent2 = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [.command],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                characters: "v",
                charactersIgnoringModifiers: "v",
                isARepeat: false,
                keyCode: UInt16(kVK_ANSI_V)
            )!
            let handled2 = panel.performKeyEquivalent(with: cmdVEvent2)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let result2 = store.promptRawInput

            // 3. Test ⌘V in Search bar (.local mode)
            store.switchMode(.local)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            pb.clearContents()
            pb.setString("apple-product-image", forType: .string)
            let handled3 = panel.performKeyEquivalent(with: cmdVEvent2)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let result3 = store.searchText

            // Restore user's original clipboard!
            pb.clearContents()
            if let savedClip = savedClip {
                pb.setString(savedClip, forType: .string)
            }

            print("PASTE_TEST handled1=\(handled1) input1=[\(result1)] handled2=\(handled2) input2=[\(result2)] handled3=\(handled3) search=[\(result3)]")
            guard handled1, result1 == "测试粘贴第一段口语Prompt内容",
                  handled2, result2.contains("追加粘贴第二段"),
                  handled3, result3 == "apple-product-image" else {
                print("PASTE_TEST_FAILED")
                exit(1)
            }
            print("PASTE_TEST_ALL_PASSED")
        }
    }
    if CommandLine.arguments.contains("--test-follow") {
        MainActor.assumeIsolated {
            let savedX = UserDefaults.standard.object(forKey: "sf_pill_x")
            let savedY = UserDefaults.standard.object(forKey: "sf_pill_y")
            defer {
                if let sx = savedX { UserDefaults.standard.set(sx, forKey: "sf_pill_x") }
                else { UserDefaults.standard.removeObject(forKey: "sf_pill_x") }
                if let sy = savedY { UserDefaults.standard.set(sy, forKey: "sf_pill_y") }
                else { UserDefaults.standard.removeObject(forKey: "sf_pill_y") }
            }

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let del = AppDelegate()
            del.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

            // 1. Place pet at (900, 220), open picker anchored to pet
            del.petPanel.setFrameOrigin(NSPoint(x: 900, y: 220))
            del.showPickerPanel(anchorToPet: true)
            let p0 = del.pickerPanel.frame.origin

            // 2. Drag pet by (-180, +90) -> picker must follow 1:1!
            del.petPanel.setFrameOrigin(NSPoint(x: 720, y: 310))
            del.petHostView?.onDragged?()
            let p1 = del.pickerPanel.frame.origin
            let dxPet = p1.x - p0.x
            let dyPet = p1.y - p0.y

            // 3. Drag picker directly by (+80, -40) -> pet must follow 1:1!
            let petBefore = del.petPanel.frame.origin
            del.pickerPanel.setFrameOrigin(NSPoint(x: p1.x + 80, y: p1.y - 40))
            NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: del.pickerPanel)
            let petAfter = del.petPanel.frame.origin
            let dxPicker = petAfter.x - petBefore.x
            let dyPicker = petAfter.y - petBefore.y

            print("FOLLOW_TEST pet_drag_picker_delta=(\(dxPet), \(dyPet)) picker_drag_pet_delta=(\(dxPicker), \(dyPicker))")
            guard abs(dxPet - (-180)) <= 2, abs(dyPet - 90) <= 2,
                  abs(dxPicker - 80) <= 2, abs(dyPicker - (-40)) <= 2 else {
                print("FOLLOW_TEST_FAILED")
                exit(1)
            }
            print("FOLLOW_TEST_ALL_PASSED")
        }
    }
    if CommandLine.arguments.contains("--test-interactions") {
        MainActor.assumeIsolated {
            let store = SkillStore()
            let now = Date().timeIntervalSinceReferenceDate

            // 1. Test 3-zone poke & 5-hit angry combo
            store.triggerSassyPoke(zone: .head)
            let headActive = (Date().timeIntervalSinceReferenceDate - store.petAnimator.headSquishStartTime) < 0.2
            store.triggerSassyPoke(zone: .belly)
            let bellyActive = (Date().timeIntervalSinceReferenceDate - store.petAnimator.jellyBellyStartTime) < 0.2
            store.triggerSassyPoke(zone: .butt)
            store.triggerSassyPoke(zone: .butt)
            store.triggerSassyPoke(zone: .butt) // 5th poke within 2.5s -> angry tantrum!
            let angryTriggered = (Date().timeIntervalSinceReferenceDate - store.petAnimator.angryStartTime) < 0.2

            // 2. Test scroll-wheel rubbing -> sleepy yawn after >155pt rub
            store.handleScrollRub(deltaY: 90)
            store.handleScrollRub(deltaY: 80)
            let sleepyTriggered = (Date().timeIntervalSinceReferenceDate - store.petAnimator.sleepyStartTime) < 0.2

            // 3. Test Edge-Peek pose orientation & Clipboard Natural Language Offer
            store.petAnimator.edgePeekSide = .left
            store.petAnimator.edgePeekProgress = 1.0
            let leftSample = DisneyPetRig.evaluate(now: now + 10, pet: store.petAnimator)
            let natOK = AppDelegate.isNaturalLanguageClipboardCandidate("帮我把这个页面的按钮动效改得像苹果原生一样丝滑，不要乱改其他地方")
            let urlRejected = !AppDelegate.isNaturalLanguageClipboardCandidate("https://github.com/example/demo-repo")
            store.offerClipboardForOptimizer("测试剪贴板接活")
            let bubbleOK = (store.petAnimator.activeBubbleText == "✦ 点我转高精 Prompt")

            print("INTERACTION_TEST head=\(headActive) belly=\(bellyActive) angryCombo5=\(angryTriggered) scrollSleepy=\(sleepyTriggered) leftEdgeTilt=\(leftSample.rotationDeg) natFilter=\(natOK && urlRejected) offerBubble=\(bubbleOK)")
            guard headActive, bellyActive, angryTriggered, sleepyTriggered,
                  leftSample.rotationDeg > 15.0, natOK, urlRejected, bubbleOK else {
                print("INTERACTION_TEST_FAILED")
                exit(1)
            }
            print("INTERACTION_TEST_ALL_PASSED")
        }
    }
    exit(0)
}

if let idx = CommandLine.arguments.firstIndex(of: "--render-detail-preview"),
   idx + 1 < CommandLine.arguments.count {
    let outPath = CommandLine.arguments[idx + 1]
        let clicked = CommandLine.arguments.contains("--clicked")
        let optMode = CommandLine.arguments.contains("--optimizer-ui")
        let directMode = CommandLine.arguments.contains("--direct")
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let store = SkillStore()
        store.autoAIPolishEnabled = false
        let target = store.allSkills.first(where: { $0.id == "im2-clean-image" }) ?? store.allSkills.first
        if optMode {
            store.panelMode = .optimizer
            store.promptOutputStyle = directMode ? .modelDirect : .agentContract
            store.promptRawInput = "用seed dream和happy wan做个5秒年轻人在阴天窗边抬头看雨停的电影感镜头，先给我看首帧"
            store.rebuildLocalPromptImmediately()
        } else if clicked {
            store.inspectedSkill = target
        } else {
            store.hoveredSkill = target
            store.quickLookModel.skill = target
            if let t = target, let i = store.filteredSkills.firstIndex(of: t) {
                store.selectedIndex = i
            }
        }

        let root: AnyView
        let size: NSSize
        if clicked || optMode {
            root = AnyView(
                SkillPickerView(store: store)
                    .shadow(color: Color.black.opacity(0.14), radius: 18, y: 8)
                    .padding(20)
                    .background(Color(red: 0.92, green: 0.93, blue: 0.95))
                    .environment(\.colorScheme, .light)
            )
            size = NSSize(width: 400, height: 456)
        } else {
            root = AnyView(
                HStack(alignment: .top, spacing: 10) {
                    SideQuickLookCardView(model: store.quickLookModel)
                        .shadow(color: Color.black.opacity(0.12), radius: 14, y: 6)
                        .padding(.top, 44)
                    SkillPickerView(store: store)
                        .shadow(color: Color.black.opacity(0.14), radius: 18, y: 8)
                }
                .padding(20)
                .background(Color(red: 0.92, green: 0.93, blue: 0.95))
                .environment(\.colorScheme, .light)
            )
            size = NSSize(width: 676, height: 456)
        }

        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        win.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hosting.layoutSubtreeIfNeeded()
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outPath))
                print("DETAIL_PREVIEW_RENDERED \(outPath)")
            }
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
