-- Changes specific to the 0.26.0 entry points. UI behavior is hooked after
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
    return source
end
function ui.attach(app)
    local init,title,wrap,about,options=app.Init,app.SetWindowTitleSubtext,app.WrapString,app.OpenAboutPopup,app.OpenOptionsPopup
    function app:Init()
        init(self)
        ZhCN.init(self.userPath)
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
        c.forkLabel.label="^8PoB2 ZH · "..(os.getenv("POB2_PLUGIN") or "1.0.0")
        self.betaTest=false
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
