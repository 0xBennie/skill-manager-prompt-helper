# 个人 Skills 管理助手 + Prompt Helper

一款遵循 **Apple 第一性原理（macOS Spotlight 减法 + 原生通透磨砂）** 打造的纯原生 Swift macOS 轻量悬浮桌宠与 Prompt 优化工具（零 Electron 依赖，单二进制 ~1MB），内置 **动态蓝金奶龙桌宠**，专为高频 Vibe Coding、AI 视频创作与多 Agent 协作设计。

## 核心特性

1. **跨 Harness 统一扫描与去重（100% 只读不改软链）**
   - 自动扫描 `~/.agents/skills`、`~/.claude/skills`、`~/.codex/skills`、`~/.gemini/config/plugins/*/skills`、`~/.cursor/skills` 及自定义工作区技能目录；
   - 按真实路径去重并智能归类（`全部` · `常用` · `视频` · `动效` · `声音` · `工程`），支持中英文即时模糊搜索、置顶收藏、多选组合复制与 `/skill` · `$skill` · `中文` · `纯名` 一键切换格式。
2. **口语 → 高精 Prompt 优化工坊 v2.0（Prompt Helper）**
   - 点击顶栏 `✨` 切入优化工坊，直接粘贴、拖拽文本投喂奶龙或语音听写普通话想法（支持 `⌘↩` 一键复制与顶部 `🕘` 最近 10 条历史回溯）；
   - **双输出形态一键切换（`Agent指令` ｜ `模型直出`）**：既可编译为发给 Claude Code / Codex / Antigravity 的五维执行契约（自动识别 `新建创作` / `局部微创` / `根因排错` / `只读拆解` 四类任务极性，支持点击开关命中的 `/skill` 胶囊），也可一键切换为直喂生图/生视频 API 的 **`Seedream 5.0 Pro`（2K 16:9 首帧蓄势 + 4:1 负补光）+ `HappyWan`（I2V 增量动作因果链 + 防磨皮锁纹理）** 双联模型稿；
   - **0 延迟本地编译 + Skill 驱动 LLM 精修**：静默纠偏语音同音词（如 `seed dream` → `Seedream 5.0 Pro`、`happy wan` → `HappyWan`），覆盖 9 大赛道（`自动` · `日常` · `代码` · `调研` · `写作` · `发布` · `AIGC` · `剪辑` · `出图`）与五大高频修饰芯片（`只改局部` · `12x看板` · `先看首帧` · `去AI味` · `全英文`），芯片约束 100% 透传至后台 LLM 精修；
   - **完全可定制**：通过本机 `~/.config/skill-prompt-helper/prompt-profile.json` 扩展你的个人语音词典与工作流铁律。
3. **内置 GitHub 联网搜 Skills & 一键安全同步**
   - 点击 `🌐` 按 Star 实时检索 GitHub 上的 `SKILL.md` / Agent Skill 仓库，一键 **`拉取`** 浅克隆至 `~/.agents/skills/_github/` 并自动软链生效；
   - 点击 `↻` 对本地配置的技能 Git 仓库执行 `--ff-only` 安全快进拉取（自动保护未提交改动，绝不覆盖或自动 stash）。
4. **120Hz 原生丝滑表格 + 多状态高互动蓝金奶龙桌宠**
   - 基于 Carbon `RegisterEventHotKey` 全局热键（默认 `⌥Space`）与纯 `CALayer` 硬件加速渲染（桌面待机 CPU `< 0.2%`），面板与桌宠双向 1:1 磁吸跟随；
   - 内置多轨透明通道动态奶龙（日常挥手 / 悬停回眸搓臀眨眼 / 戳它偷挠被抓包耍帅 / 复制成功墨镜比枪庆祝），支持**头/肚/臀三分区物理触感、双指触控板滚轮“撸龙”、5 连戳暴走、推到屏幕边缘歪头“扒窗偷看”、惯性抛掷软胶回弹、拖拽文本投喂及外部复制口语自动弹出 `✦ 点我转高精 Prompt` 灵光接活气泡**。

---

## 快速编译与安装（macOS 14+）

```bash
git clone https://github.com/0xBennie/skill-manager-prompt-helper.git
cd skill-manager-prompt-helper
chmod +x build.sh
./build.sh
open ~/Applications/SkillFloat.app
```

---

## DIY 指南：如何定制你自己的桌宠与插件样式

### 1. 三步把任意角色 / 5 秒短视频做成你的专属动态桌宠（无需改代码）

App 启动时会**优先加载 `~/.config/skill-prompt-helper/mascot/`** 中的自定义素材，覆盖默认内置的奶龙：

1. **准备一段 3–5 秒纯白/纯色底的角色动画视频**（可以用任意图生视频模型或 Blender 渲染一段固定机位、首尾回归同姿态的循环视频 `my_pet.mp4`）。
2. **用仓库自带的 Apple Neural Engine 原生抠图工具一键生成透明序列帧**：
   ```bash
   mkdir -p /tmp/pet_raw ~/.config/skill-prompt-helper/mascot/loop
   # 1) 抽帧并居中裁切为正方形（按需调整 crop 参数）
   ffmpeg -i my_pet.mp4 -vf "fps=20,crop=ih:ih:(iw-ih)/2:0" /tmp/pet_raw/f_%03d.png
   # 2) 用 macOS 原生 Vision 框架逐帧精抠透明底（360x360 Retina PNG）
   swiftc -O -framework AppKit -framework Vision -framework CoreImage scripts/matte_video_to_frames.swift -o /tmp/matte_frames
   /tmp/matte_frames /tmp/pet_raw ~/.config/skill-prompt-helper/mascot/loop
   ```
3. **可选：放入静态表情图**（`pose_idle.png`、`pose_laugh.png` 复制庆祝图、`menubar_color.png` 菜单栏小图标）到 `~/.config/skill-prompt-helper/mascot/`，重启 `SkillFloat.app` 即刻生效！

> 只需要静态角色？直接放一张透明底 `pose_idle.png` 到 `~/.config/skill-prompt-helper/mascot/` 即可，内置的 Disney 软体物理引擎会自动驱动呼吸、悬停、拖拽与落地回弹。

### 2. 自定义你的个人 Prompt 规则库与 GitHub 同步仓库

```bash
mkdir -p ~/.config/skill-prompt-helper
cp config.example.json ~/.config/skill-prompt-helper/config.json
cp prompt-profile.example.json ~/.config/skill-prompt-helper/prompt-profile.json
```

- 编辑 `config.json`：添加你想一键 `↻` 同步的本地技能 Git 仓库（`sync_repos`）、额外工作区目录（`extra_skill_roots`）及可选 `OPENAI_API_KEY` 文件路径；
- 编辑 `prompt-profile.json`：自定义你的语音错词纠偏词典（`voice_corrections`）、口语抽象词展开规则（`oral_expansions`）以及 7 大场景的专属约束模板（`scene_templates`）。

### 3. 自定义面板配色、尺寸与磨砂质感

在 [Sources/main.swift](Sources/main.swift) 中可一键微调所有视觉 Token，改完运行 `./build.sh`（约 3 秒）即热更新：
- **面板宽高**：修改 `SkillPickerView.panelWidth`（默认 `360`）与 `panelHeight`（默认 `416`）；
- **主色与磨砂透明度**：修改 `enum AppleUI` 中的 `accentBlue`、`accentGold` 与 `glassTint`；
- **桌宠默认尺寸**：修改 `enum PetScalePreset` 中的 `spriteHeight`（默认 `88 / 108 / 136pt`）。

## License

MIT
