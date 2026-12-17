-- Bundled or signed plugin modules only. Never take module names from profile data or a word pack.
-- API 1 modules return a fresh table with :open() and optional :init(app, manager),
-- :tick() and :shutdown(). Register each module once, in display order.
return {
    {
        id = "gear-advisor",
        version = "2.2.2",
        api = 1,
        engines = { ["0.26.0"] = true },
        module = "Adapter/GearAdvisor/Main",
        default = true,
        title = { "装备升级顾问", "Gear Advisor" },
        summary = {
            "按低分优先查看现装、各部位传奇榜和稀有装备六词缀建议。",
            "Rate your gear, rank uniques and plan rare affixes by slot.",
        },
    },
    {
        id = "calc-fixes",
        version = "1.2.0",
        api = 1,
        engines = { ["0.26.0"] = true },
        module = "Adapter/CalcFixes/Main",
        default = true,
        autoStart = true,
        title = { "计算修复", "Calculation fixes" },
        summary = {
            "补齐近战判定，按战斗配置计算条件天赋。",
            "Melee flags and conditional passives for combat scenarios.",
        },
    },
    {
        id = "tree-planner",
        version = "1.0.0",
        api = 1,
        engines = { ["0.26.0"] = true },
        module = "Adapter/CalcFixes/TreeMain",
        default = true,
        autoStart = true,
        title = { "天赋规划", "Passive planner" },
        summary = {
            "按武器组加点、比较伤害与生存，查看隐藏天赋和解锁条件。",
            "Compare weapon sets, edit passives and reveal locked nodes.",
        },
    },
    {
        id = "character-sync",
        version = "1.0.0",
        api = 1,
        engines = { ["0.26.0"] = true },
        module = "Adapter/CalcFixes/SyncMain",
        default = true,
        autoStart = true,
        title = { "角色同步", "Character sync" },
        summary = {
            "读取本地存档，识别角色链接。可只更新角色，保留配置和笔记。",
            "Read local saves and character links. Optionally keep your settings.",
        },
    },
    {
        id = "import-help",
        version = "1.0.0",
        api = 1,
        engines = { ["0.26.0"] = true },
        module = "Adapter/CalcFixes/HelpMain",
        default = true,
        title = { "导入导出图解", "Import & export guide" },
        summary = {
            "从问号打开对应图解，查看国服、国际服、流派分享和游戏内导出。",
            "Use the ? buttons for illustrated import and sharing instructions.",
        },
    },
}
