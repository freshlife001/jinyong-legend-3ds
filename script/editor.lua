-- 修改只影响当前进度，仍由原来的存档菜单保存。
local pages = {
    {"基础", "生命最大值", "内力最大值", "攻击力", "防御力", "轻功"},
    {"修养", "资质", "品德", "武学常识", "体力", "攻击带毒"},
    {"武艺", "拳掌功夫", "御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧"},
    {"医毒", "医疗能力", "用毒能力", "解毒能力", "抗毒能力", "中毒程度"}
}
local current = {["生命最大值"]="生命", ["内力最大值"]="内力"}
local moneyLimit = 32767 -- 背包物品数量是有符号的 16 位整数。

local function wallet()
    local empty
    for i=1,CC.MyThingNum do
        local id=JY.Base["物品"..i]
        if id==CC.MoneyID then return i,JY.Base["物品数量"..i] end
        if id==-1 and not empty then empty=i end
    end
    return empty,0
end

local function recover(team)
    local defeated={}
    if JY.Status==GAME_WMAP then
        for i=0,WAR.PersonNum-1 do
            local unit=WAR.Person[i]
            if unit["我方"] and unit["死亡"] then defeated[unit["人物编号"]]=true end
        end
    end
    local count=0
    for _,id in ipairs(team) do
        if not defeated[id] then
            local p=JY.Person[id]
            p["生命"],p["内力"]=p["生命最大值"],p["内力最大值"]
            p["体力"]=CC.PersonAttribMax["体力"]
            p["受伤程度"],p["中毒程度"]=0,0
            count=count+1
        end
    end
    return count
end

local function run()
    local team,member,page={},1,1
    for i=1,CC.TeamNum do
        local id=JY.Base["队伍"..i]
        if id>=0 and JY.Person[id] then
            team[#team+1]=id
            if JY.Status==GAME_WMAP and id==WAR.Person[WAR.CurID]["人物编号"] then
                member=#team
            end
        end
    end
    if #team==0 then return end
    local slot,money=wallet()
    local screen,field,draft,notice="list"
    while true do
        local p=JY.Person[team[member]]
        local controls={}
        -- 下屏控件依次包含边界、样式、标题、右侧数值和点击动作。
        local function add(x,y,w,h,style,label,action,value)
            controls[#controls+1]={x,y,w,h,style,label,value,action}
        end
        local function line(y,text,style)
            add(16,y,201,25,style or "note",text)
        end
        local function button(x,y,text,action,style)
            add(x,y,84,30,action and (style or "jade") or "off",text,action)
        end
        local function arrows(y,label,prev,nextAction)
            add(16,y,37,30,"arrow","<",prev)
            add(54,y,125,30,"title",label)
            add(180,y,37,30,"arrow",">",nextAction)
        end

        add(234,22,84,19,"side","修改器")
        button(234,44,"队员属性","list",screen=="list" and "red" or nil)
        button(234,84,"全队恢复","heal",screen=="heal" and "red" or nil)
        button(234,124,"加银两","money",screen=="money" and "red" or nil)
        button(234,164,"复刻版优化","options",screen=="options" and "red" or nil)
        button(234,204,"返回游戏","exit")

        if screen=="list" then
            local name=p["姓名"].." "..member.."/"..#team
            if #team>1 then arrows(9,name,"prev","next") else line(12,name,"title") end
            for i=1,5 do
                local key=pages[page][i+1]
                add(16,44+(i-1)*32,201,29,"row",key,"edit",p[key].."  >")
            end
            arrows(204,pages[page][1].." "..page.."/"..#pages,"back","forward")
        elseif screen=="options" then
            local enabled=RemakeEnabled()
            line(12,"复刻版优化","title")
            add(16,45,201,34,"row","点击切换","toggle",enabled and "已开启" or "已关闭")
            line(91,enabled and "遇水自动乘船" or "需到停船处上船")
            line(117,enabled and "罗盘只显示人物位置" or "罗盘显示人物和船位")
            line(143,enabled and "洞穴视野不受限" or "洞穴仅照亮主角周围")
            line(192,"手动存档后保留设置")
        elseif screen=="edit" then
            local max=CC.PersonAttribMax[field]
            line(9,p["姓名"].." · "..field,"title")
            line(36,"原值 "..p[field].."   上限 "..max)
            line(61,"调整为 "..draft,"title")
            for i,step in ipairs({1,10,100}) do
                button(22,88+(i-1)*36,"-"..step,-step)
                button(126,88+(i-1)*36,"+"..step,step)
            end
            button(22,199,"设为上限","max")
            button(126,199,"应用",draft~=p[field] and "apply" or nil,"red")
        elseif screen=="heal" then
            line(24,"全队恢复","title")
            line(66,"补满生命、内力和体力")
            line(95,"治愈受伤，解除中毒")
            if JY.Status==GAME_WMAP then line(124,"已退场的队员除外") end
            button(22,180,"取消","list")
            button(126,180,"确认恢复","restore","red")
        elseif screen=="money" then
            line(14,"增加银两","title")
            line(45,"现有 "..money.."   上限 "..moneyLimit)
            if not slot then
                line(94,"背包已满，无法添加")
            elseif money>=moneyLimit then
                line(94,"银两已达上限")
            else
                line(78,"增加后 "..draft,"title")
                button(22,112,"+100",100)
                button(126,112,"+1000",1000)
                button(22,149,"+10000",10000)
                button(126,149,"设为上限","max")
                button(22,191,"重置","money")
                button(126,191,"确认增加",draft>money and "apply" or nil,"red")
            end
        elseif screen=="done" then
            line(62,notice,"title")
            line(101,"手动存档后保留修改")
            button(74,154,"继续修改","list")
        end

        local index=lib.EditorPanel(controls)
        local item=controls[index]
        local action=item and item[8]
        if index==0 then action=screen=="list" and "exit" or "list" end
        if action=="exit" then return
        elseif action=="prev" then member=(member-2)%#team+1
        elseif action=="next" then member=member%#team+1
        elseif action=="back" then page=(page-2)%#pages+1
        elseif action=="forward" then page=page%#pages+1
        elseif action=="edit" then
            field=item[6]
            screen,draft="edit",p[field]
        elseif action=="money" then screen,draft="money",money
        elseif action=="list" or action=="heal" or action=="options" then screen=action
        elseif action=="toggle" then SetRemakeEnabled(not RemakeEnabled())
        elseif action=="restore" then
            notice="已恢复 "..recover(team).." 名队员"
            screen="done"
        elseif action=="apply" then
            if screen=="money" then
                JY.Base["物品"..slot]=CC.MoneyID
                JY.Base["物品数量"..slot]=draft
                money=draft
                notice="现有银两 "..money
                screen="done"
            else
                p[field]=draft
                local stat=current[field]
                if stat then p[stat]=math.min(p[stat],draft) end
                screen="list"
            end
        elseif action=="max" or type(action)=="number" then
            local cash=screen=="money"
            local min=cash and money or (current[field] and 1 or 0)
            local max=cash and moneyLimit or CC.PersonAttribMax[field]
            draft=action=="max" and max or limitX(draft+action,min,max)
        end
    end
end

return function()
    run()
    lib.EditorPanel() -- 还原原来的地图缩放、位置和显示状态。
end
