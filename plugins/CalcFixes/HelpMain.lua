-- Offline illustrated guide. Data and diagrams use the installed renderer,
-- so the signed 1.7.0 plugin channel needs neither a WebView nor image files.
local M = {id="import-help"}
local order = {"import","local","ninja","cn","keep","share","game"}
local function L(zh,en) return ZhCN.active and zh or en end

-- Each frame is a miniature of the control to look for, followed by two
-- lines of instructions. All seven pages also work from the build list.
local zh = {
    import = {"导入流派","收到流派码或链接，怎么打开？",
        {"input","eNrt...","粘贴流派码","打开「导入/导出」，在流派","分享区域下方粘贴完整内容。"},
        {"select","导入为新流派","选择导入方式","首次导入选「新流派」。","保存后也能选「对比流派」。"},
        {"button","导入","确认导入","看到绿色有效提示后点导入。","检查主技能和天赋，再保存。"},
        "输入无效？","只复制长码或支持的分享链接，去掉引号和说明文字。","只有角色页面？切换到上方「国际服」或「国服」查看取码步骤。"},
    ["local"] = {"本地存档","从原版 PoB2 同步，保留本机的战斗配置",
        {"file","Builds / 角色.xml","找到原版存档","在原版保存流派，找到","Builds 文件夹中的 .xml。"},
        {"button","粘贴路径","复制完整路径","Windows 右键复制文件路径。","Mac 用 Option + Cmd + C。"},
        {"button","读取存档","读入后再确认","点「读取本地存档」再粘贴。","读取成功后选择方式，点导入。"},
        "更新同一角色","先保存当前流派的副本，选「导入到当前流派」，勾「仅更新角色」。","勾「记住此路径」可省去下次粘贴。只在点击读取时访问文件。"},
    ninja = {"国际服","在 poe.ninja 找到角色，复制 PoB 码",
        {"input","Name","查找角色","进入 PoE2 的 Builds 榜单。","选赛季，用角色名搜索。"},
        {"copy","PoB Code","打开角色页","找到下方英文提示，","点击它旁边的复制图标。"},
        {"input","eNrt...","回到导入页","用复制的长码替换角色网址，","选「导入为新流派」再导入。"},
        "认准这行字","Import code for Path of Building","缺侍从配装时，在 Squire 区复制英文物品，按 F6 粘贴装备，再点应用。"},
    cn = {"国服","从 WeGame 导入国服角色",
        {"button","一键分享","复制角色链接","在 WeGame 选择角色，","点「一键分享」，复制链接。"},
        {"input","WeGame ...","在编年史转码","点「国服  编年史转码」。","确认愿意公开，再粘贴并提交。"},
        {"copy","PoB Code","回到导入页","复制 PoB Code 或编年史的","公开角色页网址，粘贴并导入。"},
        "关于隐私","打开编年史不会自动提交链接。请勿填写账号密码或登录凭证。","已有编年史 qq_build 公开页，可直接粘贴网址。读取失败时改用 PoB Code。"},
    keep = {"保留设置","要保留剧情奖励，还是保留整套配置？",
        {"select","导入到当前流派","先存一份副本","更新同一个角色，先保存副本","再选择「导入到当前流派」。"},
        {"check","保留当前任务奖励","只保留剧情进度","带入当前天赋树的精魂等","任务奖励。其他内容随导入。"},
        {"check","仅更新角色","保留整套配置","只换等级、装备、技能和天赋。","配置组、奖励和笔记都保留。"},
        "二选一即可","「仅更新角色」已包含任务奖励。只对导入到当前流派生效。","导入同一角色时，可另勾保留侍从装备。仅在来源缺配装时沿用。"},
    share = {"分享流派","把自己的流派发给朋友",
        {"button","生成","生成流派码","在「导入/导出」找到流派分享。","检查笔记等内容，再点生成。"},
        {"copy","eNrt...","直接发长码","点「复制」后粘贴给朋友。","复制后框内清空是正常的。"},
        {"button","分享","也可以发短链接","重新生成，选站点，点分享。","等网址出现，再点「复制」。"},
        "分享前检查","「生成」在本地完成。「分享」会将流派上传到所选的第三方站点。","长码和短链接都可能包含笔记等内容。发送前请先移除私人信息。"},
    game = {"游戏内导出","为游戏内流派规划器导出 .build 文件",
        {"input","流派名称","填写名称","在「导入/导出」页面下方，","找到游戏内流派规划器。"},
        {"select","天赋 / 技能 / 物品","选好三套数据","分别选择一棵天赋树、","一组技能和一套装备。"},
        {"button","导出所选套组","确认保存位置","检查路径后导出 .build。","在游戏内规划器中使用。"},
        "三种格式","给 PoB 玩家发流派码或分享链接。本机完整存档用 .xml。","每个 .build 仅包含一套方案。请勿把它粘贴到 PoB 流派码输入框。"},
}
local en = {
    import = {"Import","How do I open a code or link?",
        {"input","eNrt...","Paste the code","Open Import/Export and paste","the full code in Build Sharing."},
        {"select","Import to a new build","Pick a destination","Choose a new build. Save first","to enable comparison mode."},
        {"button","Import","Check and import","Wait for a valid code or URL.","Check your main skill, then save."},
        "Invalid input?","Copy just the code or supported sharing URL, without quotes or comments.","For a character profile, see poe.ninja or WeGame above."},
    ["local"] = {"Local save","Read a save from the original PoB2",
        {"file","Builds / Hero.xml","Find the save","Save in PoB2. Find the .xml","in the Builds directory."},
        {"button","Paste path","Copy the file path","Right-click on Windows or use","Option + Cmd + C in Finder."},
        {"button","Read save","Load, then import","Open Local PoB save. Paste","the path, read and import."},
        "Same hero?","Save a copy. Choose Import to this build, then check Character only.","Remembering a path is optional. Files are read on demand only."},
    ninja = {"poe.ninja","Copy a character code from poe.ninja",
        {"input","Name","Find a character","Select a league in PoE2 Builds","and search by name."},
        {"copy","PoB Code","Open the profile","Click the copy icon beside","the text shown below."},
        {"input","eNrt...","Return to PoB","Replace the URL with the code.","Import it to a new build."},
        "Look for","Import code for Path of Building","Missing gear? Copy each Squire item, paste in F6, then apply to the build."},
    cn = {"WeGame","Import a China realm character",
        {"button","Share","Copy a link","Select your character in","WeGame and copy its share link."},
        {"input","WeGame ...","Use PoE2DB","Open the converter. Submit","only links you can make public."},
        {"copy","PoB Code","Return to PoB","Paste the code or the public","PoE2DB character URL. Import."},
        "Privacy","Links are never submitted automatically. Never share login credentials.","Paste a public qq_build URL directly. If this fails, use its PoB Code."},
    keep = {"Settings","Choose what to keep",
        {"select","Import to this build","Save a copy","Use the current build when","updating the same character."},
        {"check","Keep quest rewards","Rewards only","Copy your active tree's rewards.","Other settings are replaced."},
        {"check","Character only","Keep all settings","Replace level, gear, skills and","trees. Keep settings and notes."},
        "Choose one","Character only includes quest rewards and applies to current builds only.","For the same hero, opt in to reuse Squire gear if the source lacks it."},
    share = {"Share","Send someone your build",
        {"button","Generate","Make a code","Open Build Sharing. Check","your notes before generating."},
        {"copy","eNrt...","Send the code","Copy and paste it to a friend.","Copy clears the field."},
        {"button","Share","Or send a link","Generate again, select a site,","share, then copy the URL."},
        "Before sharing","Generate runs locally. Share uploads to the selected third party.","Both codes and links can include notes. Remove private information first."},
    game = {"In-game","Export a .build file for the in-game planner",
        {"input","Build name","Name the build","Scroll to the in-game planner","section in Import/Export."},
        {"select","Tree / Skill / Item","Select sets","Choose one passive tree,","one skill set and one item set."},
        {"button","Export Selected Sets","Check the path","Export the .build file for","the in-game planner."},
        "File formats","Send PoB users a code or link. Keep full local builds as .xml files.","Each .build holds one loadout. It cannot be pasted into the PoB code field."},
}

local gold, mint, white, grey = "^xEBC982","^x94DFC9","^xF7F1E8","^xC7CCCE"
local function block(x,y,w,h,color)
    SetDrawColor(color)
    DrawImage(nil,x,y,w,h)
end
local function frame(x,y,w,h,line,bg)
    block(x,y,w,h,line)
    block(x+1,y+1,w-2,h-2,bg)
end
local function label(x,y,size,text,limit,color,align)
    while size>12 and DrawStringWidth(size,"VAR",text)>limit do size=size-1 end
    SetDrawColor(1,1,1)
    DrawString(x,y,align or "LEFT",size,"VAR",color..text)
end
local function miniature(x,y,s)
    local kind, text = s[1], s[2]
    local ink,edge = "^x101619","^x69716E"
    if kind=="button" then
        frame(x+20,y,160,32,gold,"^x352F25")
        label(x+100,y+7,17,text,146,white,"CENTER_X")
    elseif kind=="check" then
        frame(x+7,y+4,23,23,mint,ink)
        for i=0,4 do block(x+11+i,y+14+i,3,3,mint) end
        for i=0,9 do block(x+15+i,y+18-i,3,3,mint) end
        label(x+39,y+7,17,text,156,white)
    elseif kind=="file" then
        frame(x+6,y,24,31,mint,ink)
        for i=0,2 do block(x+11,y+8+i*6,13,2,mint) end
        label(x+41,y+7,16,text,155,white)
    else
        frame(x+2,y,196,32,kind=="input" and mint or edge,ink)
        label(x+12,y+7,17,text,kind=="copy" and 106 or 150,white)
        if kind=="copy" then
            frame(x+124,y+3,71,26,gold,"^x352F25")
            label(x+159,y+8,15,L("复制","Copy"),63,gold,"CENTER_X")
        elseif kind=="select" then
            for i=0,6 do block(x+173+i,y+13+i,14-i*2,1,gold) end
        else
            block(x+17+math.min(150,DrawStringWidth(17,"VAR",text)),y+6,2,20,mint)
        end
    end
end

local function draw(x,y,page,number)
    label(x+2,y,23,page[2],625,white)
    label(x+717,y+5,16,string.format("%02d  /  %02d",number,#order),85,gold,"RIGHT_X")
    for i=1,3 do
        local left, step=x+244*(i-1),page[i+2]
        block(left,y+45,232,157,"^x20272A")
        block(left,y+45,232,2,"^x6F634D")
        label(left+14,y+60,18,string.format("%02d",i),28,gold)
        label(left+48,y+59,19,step[3],176,white)
        miniature(left+16,y+94,step)
        label(left+13,y+145,15,step[4],208,grey)
        label(left+13,y+167,15,step[5],208,grey)
    end
    block(x,y+219,720,66,"^x192B2B")
    block(x,y+219,3,66,mint)
    label(x+16,y+242,17,page[6],104,mint)
    label(x+130,y+231,15,page[7],579,white)
    label(x+130,y+255,15,page[8],579,grey)
    SetDrawColor(1,1,1)
end

function M:init(app,manager) self.app,self.manager=app,manager end
function M:open(topic)
    local app,c,index=self.app,{},1
    local function pages() return ZhCN.active and zh or en end
    local function button(key,x,y,width,title,action)
        local control=new("ButtonControl"):ButtonControl({"TOPLEFT",nil,"TOPLEFT"},{x,y,width,28},title,action)
        c[key]=control
        return control
    end
    for i,key in ipairs(order) do
        if key==topic then index=i end
        local tab=button(key,20+(i-1)*104,30,96,function()
            return (i==index and gold or "^7")..pages()[key][1]
        end,function() index=i end)
        tab.locked=function() return index==i end
    end
    c.guide=new("Control"):Control({"TOPLEFT",nil,"TOPLEFT"},{20,81,720,285})
    function c.guide:Draw()
        local x,y=self:GetPos()
        draw(x,y,pages()[order[index]],index)
    end
    local function close() app:ClosePopup() end
    c.disabled=new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{216,392,0,15},function()
        return "^8"..L("F8 可启用「角色同步」","Enable Character sync in F8")
    end)
    c.disabled.shown=function() return not self.manager:enabled("character-sync") end
    button("prev",20,386,88,function() return L("上一页","Back") end,
        function() index=math.max(1,index-1) end).enabled=function() return index>1 end
    button("next",116,386,88,function() return L("下一页","Next") end,
        function() index=math.min(#order,index+1) end).enabled=function() return index<#order end
    button("go",426,386,198,function()
        if order[index]=="cn" then return L("打开编年史转码页","Open PoE2DB") end
        if order[index]=="ninja" then return L("打开 poe.ninja","Open poe.ninja") end
        if order[index]=="local" and self.manager:enabled("character-sync") then return L("读取本地存档","Local PoB save") end
        return L("前往导入/导出","Go to Import/Export")
    end,function()
        local key=order[index]
        close()
        if key=="cn" then OpenURL("https://poe2db.tw/cn/account")
        elseif key=="ninja" then OpenURL("https://poe.ninja/poe2/builds")
        elseif key=="local" and self.manager:enabled("character-sync") then self.manager:open("character-sync")
        elseif app.mode=="BUILD" then app.modes.BUILD.viewMode="IMPORT" end
    end).shown=function() return app.mode=="BUILD" or order[index]=="cn" or order[index]=="ninja" end
    button("close",632,386,108,function() return L("关闭","Close") end,close)
    self.manager:popup(self.id,760,434,function()
        return L("PoB2  ·  导入导出图解","PoB2  ·  Import & export guide")
    end,c,nil,nil,"close")
end
return M
