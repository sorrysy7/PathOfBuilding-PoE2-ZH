-- Changes specific to the 0.28.0 entry points. UI behavior is hooked after
-- loading, apart from the early profile selection and credential exclusions.
local ui={}
function ui.transform(source)
    local function find(key)
        local a=assert(source:find(key,1,true),"Unknown Main.lua entry point")
        assert(not source:find(key,a+1,true),"Ambiguous Main.lua entry point")
        return a
    end
    local function swap(start,stop,code)
        local a,b=find(start),find(stop)
        assert(a<b)
        source=source:sub(1,a-1)..code..source:sub(b)
    end
    swap("if launch.devMode or (GetScriptPath()", "self.buildSortMode = \"NAME\"",[[
self.userPath = assert(os.getenv("POB2_PROFILE"),"Use the PoB2-ZH launcher").."/"
    ]])
    swap("self.lastToken = node.attrib.lastToken","for _, child in ipairs(node) do\n\t\t\t\t\tif child.elem == \"Account\"","")
    swap(", lastToken = self.lastToken", "for accountName, account in pairs(self.gameAccounts) do"," } }\n\t")
    -- Cached unsupported modifiers must be handled before the first passive tree.
    local anchor = 'self:LoadTree(latestTreeVersion)'
    local pos = find(anchor)
    source = source:sub(1,pos-1)..[[
    local okGains, gains = pcall(function()
        return LoadModule("Adapter/CalcFixes/ConditionalGains").install(launch.versionNumber)
    end)
    if okGains then self.zhGains = gains else self.zhGainsFailed = true end
    ]]..source:sub(pos)
    return source
end
function ui.attach(app)
    local init,title,wrap,about,options=app.Init,app.SetWindowTitleSubtext,app.WrapString,app.OpenAboutPopup,app.OpenOptionsPopup
    function app:Init()
        init(self)
        ZhCN.init(self.userPath)
        local ok, input = pcall(function() return LoadModule("ZhCN/TreeInput").attach(self) end)
        if ok then self.zhTreeInput = input else self.zhTreeInputFailed = true end
        local c=self.controls
        c.applyUpdate,c.checkUpdate=nil,nil
        local anchor={"BOTTOMLEFT",self.anchorMain,"BOTTOMLEFT"}
        c.language=new("ButtonControl"):ButtonControl(anchor,{0,-24,68,20},function()
            return ZhCN.active and "English" or "简体中文"
        end,ZhCN.switch)
        c.language.tooltipText=ZhCN.label
        c.words=new("ButtonControl"):ButtonControl(anchor,{72,-24,68,20},function()
            if ZhCN.updates.busy then return "检查中…" end
            return ZhCN.active and "更新管理" or "Updates"
        end,function() launch:CheckForUpdate(false) end)
        c.words.tooltipText=function() return ZhCN.updates:summary().."  [Ctrl+U]" end
        -- The two pairs of ambiguous anoints use explicit IDs. Their save
        -- names must resolve even if the user disables the editing panel.
        local okCraft = pcall(function() LoadModule("Adapter/CalcFixes/CraftAnoint").compat(self) end)
        if not okCraft then self.zhAnointCompatFailed = true end
        self.pluginManager=LoadModule("Adapter/Manager").new(self,self.userPath)
        local manager=self.pluginManager
        -- Install below the optional calc-fix hooks. They can then be
        -- switched independently in any order. Only the enabled Squire
        -- plugin supplies a callback, including for throwaway previews.
        local calcs=require("Modules.CalcBase")
        require("Modules.CalcPerform")
        local perform=assert(calcs.perform)
        calcs.perform=function(env,...)
            local result=perform(env,...)
            if calcs.zhSquire then calcs.zhSquire(env) end
            return result
        end
        manager:start()
        c.forkLabel=nil
        c.versionLabel.x=144
        c.versionLabel.label="^8ZH "..(os.getenv("POB2_PLUGIN") or "1.8.0").."  /  PoB "..launch.versionNumber
        c.plugins=new("ButtonControl"):ButtonControl(anchor,{144,-24,64,20},function()
            return ZhCN.active and "插件" or "Plugins"
        end,function() manager:show() end)
        c.plugins.tooltipText=function() return ZhCN.active and "管理功能插件  [F8]" or "Plugin manager  [F8]" end
        c.gearAdvisor=new("ButtonControl"):ButtonControl(anchor,{212,-24,88,20},function()
            return ZhCN.active and "装备顾问" or "Upgrades"
        end,function() manager:open("gear-advisor") end)
        c.gearAdvisor.shown=function() return self.mode=="BUILD" and manager:enabled("gear-advisor") end
        c.gearAdvisor.tooltipText=function() return ZhCN.active and "装备升级顾问  [F9]" or "Gear advisor  [F9]" end
        local lastSavers
        self.onFrameFuncs.ZHPlugins=function()
            -- Upstream discards unknown XML sections on the next save. Preserve
            -- existing gear snapshots even if the editor is disabled or fails.
            local b=self.mode=="BUILD" and self.modes.BUILD
            local savers=b and b.savers
            if savers and savers~=lastSavers and not savers.SquirePlan then
                for _,node in ipairs(b.xmlSectionList or {}) do
                    if node.elem=="SquirePlan" and node.attrib then
                        local snapshot=node.attrib
                        savers.SquirePlan={snapshot=snapshot,Save=function(_,dst) dst.attrib=snapshot end}
                        break
                    end
                end
            end
            lastSavers=savers
            manager:tick()
        end
        self.betaTest=false
    end
    local keyDown,shutdown=app.OnKeyDown,app.Shutdown
    function app:OnKeyDown(key,...)
        if self.pluginManager and not self.popups[1] then
            if key=="F8" then return self.pluginManager:show() end
            if key=="F6" and self.mode=="BUILD" and self.pluginManager:enabled("squire-dps") then
                return self.pluginManager:open("squire-dps")
            end
            if key=="F9" and self.mode=="BUILD" and self.pluginManager:enabled("gear-advisor") then
                return self.pluginManager:open("gear-advisor")
            end
        end
        return keyDown(self,key,...)
    end
    function app:Shutdown(...)
        if self.zhTreeInput then pcall(self.zhTreeInput.detach, self.zhTreeInput) end
        if self.pluginManager then self.pluginManager:shutdown() end
        return shutdown(self,...)
    end
    function app:SetManifestBranch() end
    function app:OpenOptionsPopup(...)
        options(self,...)
        local popup=self.popups[1]
        if popup and popup.controls.betaTest then
            popup.controls.betaTest.enabled=false
            popup.controls.betaTest.tooltipText="原版升级由独立启动器管理。"
        end
    end
    function app:OpenAboutPopup(...)
        about(self,...)
        local c=self.popups[1].controls
        c.version.label="^7PoB2 ZH (Unofficial) | Openarl & PoB Community v"..launch.versionNumber
        c.forum.label="^7This product isn't affiliated with or endorsed by Grinding Gear Games in any way."
        c.forum.height=14
    end
    function app:OpenUpdatePopup() launch:CheckForUpdate(false) end
    function app:SetWindowTitleSubtext(s)
        self.zhOriginalTitle=s
        if s and ZhCN.active then
            s=s:gsub("%(([^()]*)%)$",function(name) return "("..ZhCN.translate(name)..")" end)
        end
        return title(self,s)
    end
    function app:WrapString(str,height,width)
        return ZhCN.wrapped(str,height,width) or wrap(self,str,height,width)
    end
    return app
end
return ui
