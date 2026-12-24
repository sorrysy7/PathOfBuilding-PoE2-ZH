local pack=LoadModule("ZhCN/WordPack")
local request=LoadModule("ZhCN/WordRequest")
local update={}
local messages={
    idle="仅更新中文显示和搜索，不改变构筑或计算。",
    waiting="正在从 Gitee 检查词库…",
    checkingSource="正在通过 GitHub 核对词库…",
    mirrorSame="Gitee 词库与本机一致，未能核对 GitHub。",
    missing="两个来源均无适用的词库，当前译文不变。",
    network="未能完成词库检查，已保留当前词库。",
    invalid="词库格式、版本或校验值不符，已拒绝。",
    old="远端版本较旧，已保留本机词库。",
    conflict="同一修订号的内容不同，已拒绝。",
    same="未发现更新的词库。",
    disk="无法保存，请检查目录权限和可用空间。",
    applied="词库已更新，无需重启。按 F7 可切换语言。",
    builtin="已恢复内置词库，并关闭自动更新。",
    example="试用中。左下角的“选项”已改为“偏好设置”。",
    auto="已启用启动检查，运行期间每 12 小时检查一次。",
    manual="已关闭自动更新。仍可手动检查。",
}
function update.new(path,hasGlyph,apply)
    local store=pack.open(path,hasGlyph)
    local self={store=store,status="idle",busy=false}
    local panel=LoadModule("ZhCN/VersionPanel").new(request)
    local sample=pack.parse(pack.read("ZhCN/WordSample.txt"),hasGlyph)
    local function reload()
        self.preview=false
        apply(store.mode=="builtin" and {} or store.latest.words)
    end
    if store.latest.rev>0 and store.mode~="builtin" then reload() end

    function self:check(background)
        if self.busy or self.preview or panel:busy() or (background and store.mode~="auto") then return end
        if launch.versionNumber~=pack.client:match("^(%d+%.%d+%.%d+)%-") then self.status="invalid" return end
        self.busy,self.status=true,"waiting"
        -- Decide before writing. A stale mirror must not hide a newer GitHub
        -- revision, or turn a failed download into a spurious "up to date".
        local function inspect(raw,err)
            if err then return (err=="invalid" or err=="missing") and err or "network" end
            local ok,data=pcall(pack.parse,raw,hasGlyph)
            if not ok or not data then return "invalid" end
            if data.rev<store.latest.rev then return "old" end
            if data.rev>store.latest.rev then return "new" end
            return data.digest==store.latest.digest and "same" or "conflict"
        end
        local function finish(status,raw)
            self.busy=false
            if status~="new" and status~="same" then self.status=status return end
            local ok,accepted,msg=pcall(store.accept,store,raw)
            self.status=ok and msg or "invalid"
            if ok and accepted then reload() end
        end
        request.mirror(pack,function(first,err)
            local primary=inspect(first,err)
            if primary=="new" or primary=="conflict" then return finish(primary,first) end
            self.status="checkingSource"
            request.start(pack,function(raw,failed)
                local status=inspect(raw,failed)
                if status=="new" or status=="same" or status=="conflict" then
                    return finish(status,raw)
                end
                if primary=="same" then
                    -- An explicit check in built-in mode can reactivate a
                    -- verified cached revision even while GitHub is offline.
                    if store.mode=="builtin" then return finish(primary,first) end
                    return finish("mirrorSame")
                end
                if primary=="invalid" or status=="invalid" then return finish("invalid") end
                if primary=="old" or status=="old" then return finish("old") end
                finish(primary=="missing" and status=="missing" and "missing" or "network")
            end)
        end)
    end

    function self:summary()
        if self.preview then return "本地示例 · 仅本次试用" end
        if store.mode=="builtin" or store.latest.rev==0 then return "内置词库" end
        return "词库 r"..store.latest.rev.." · "..store.latest.count.." 条修订"
    end

    function self:show()
        if not main or not main.popups or main.popups[1] then return end
        local c={}
        local confirming
        local function available()
            return not self.busy and not panel:busy() and not (confirming and confirming())
        end
        local function label(y,text)
            return new("LabelControl"):LabelControl(nil,{0,y,0,16},text)
        end
        local function button(x,y,w,text,action)
            local b=new("ButtonControl"):ButtonControl(nil,{x,y,w,25},text,action)
            b.enabled=function() return available() and not self.preview end
            return b
        end
        confirming=panel:attach(c,label,button)
        c.version=label(146,function() return "^7简中词库    ·    "..self:summary() end)
        c.info=label(169,function() return "^xD7C599"..messages[self.status] end)
        c.check=button(-119,192,226,"检查并应用词库更新",function() self:check(false) end)
        c.auto=button(119,192,226,function()
            return store.mode=="auto" and "自动更新 · 已开启" or "自动更新 · 已关闭"
        end,function()
            local mode=store.mode=="auto" and "manual" or "auto"
            if not store:setMode(mode) then self.status="disk" return end
            self.status=mode
            reload()
        end)
        c.auto.tooltipText="启动时和每隔 12 小时先查 Gitee，必要时再查 GitHub。\n启用时恢复上次验证的缓存。不会上传构筑。"
        c.reset=button(-119,225,226,"恢复内置词库",function()
            if not store:setMode("builtin") then self.status="disk" return end
            reload()
            self.status="builtin"
        end)
        if sample then
            c.sample=button(119,225,226,function() return self.preview and "退出试用" or "试用示例" end,function()
                if self.preview then
                    reload()
                    self.status="idle"
                else
                    self.preview=true
                    self.status="example"
                    apply(sample.words)
                end
            end)
            c.sample.enabled=available
            c.sample.tooltipText="仅在内存中试用示例词条，退出试用或重启后恢复。"
        end
        c.close=button(158,489,148,"关闭",function() main:ClosePopup() end)
        c.close.enabled=true
        main:OpenPopup(532,534,"更新管理",c,nil,nil,"close")
    end
    return self
end
return update
