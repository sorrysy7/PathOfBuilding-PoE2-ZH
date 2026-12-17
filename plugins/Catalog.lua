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
}
