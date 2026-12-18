-- 此文件由 test_fox_walk.py 追加到测试 ROM，路线清单见 tools/story_routes.py。
-- 批量加速模式保留逐格按键、场景、音乐、AI 和战斗，省去显示等待。
local delay=lib.Delay
if fast then
    local function skip() end
    lib.Delay,lib.ShowSlow,lib.ShowSurface=skip,skip,skip
    lib.DrawMMap,lib.DrawSMap,lib.DrawWarMap=skip,skip,skip
    lib.DrawStr,lib.DrawRect,lib.PicLoadCache=skip,skip,skip
end
local keys, trace, wins = {}, {}, {}
local pending, steps, world = -1, 0, 0
local function log(s)
    trace[#trace+1]=s
    lib.Debug("walk "..s)
end
-- 只观察游戏实际调用的脚本。踩格事件可能在进门时就触发，不能再去踩一次。
local answers,seen={},{}
local originalEvent=oldCallEvent
function oldCallEvent(id)
    log("event "..id.." scene "..JY.SubScene)
    seen[id]=(seen[id] or 0)+1
    return originalEvent(id)
end
-- 对话默认确认。选择分支时按游戏菜单的初始光标（默认否）发送按键。
function WaitKey()
    return table.remove(keys,1) or VK_RETURN
end
local horizontal=ShowMenu2
function ShowMenu2(items,...)
    if items[1][1]=="是 " then keys={VK_LEFT,VK_RETURN} end
    return horizontal(items,...)
end
local leave=Menu_PersonExit
function Menu_PersonExit()
    local result=leave()
    keys={VK_ESCAPE}
    return result
end
local dismiss
local menu=ShowMenu
function ShowMenu(items,n,...)
    local label=items[1][1]
    if label=="确定/是" then
        keys=(table.remove(answers,1)=="n") and {VK_RETURN} or {VK_UP,VK_RETURN}
    elseif label=="医疗" and dismiss then
        -- 大地图主菜单第五项为离队。选完队友后按取消返回地图。
        keys={VK_UP,VK_UP,VK_RETURN}
    elseif dismiss and label==JY.Person[0]["姓名"] then
        keys={}
        for i=2,CC.TeamNum do
            keys[#keys+1]=VK_DOWN
            if JY.Base["队伍"..i]==dismiss then break end
        end
        keys[#keys+1]=VK_RETURN
    elseif label=="医疗" then
        keys={VK_DOWN,VK_DOWN,VK_RETURN}
    elseif label=="移动" then
        keys={VK_UP,VK_RETURN}
    elseif items[n][1]==" 结束" then
        keys={VK_RETURN,VK_UP,VK_RETURN}
    end
    return menu(items,n,...)
end
-- 在真实背包中寻找物品，按行列移动光标。
local item, selectItem=nil,SelectThing
function SelectThing(list,...)
    local idx=0
    while idx<CC.MyThingNum and list[idx]~=item do idx=idx+1 end
    assert(idx<CC.MyThingNum,"missing item "..tostring(item))
    keys={}
    for i=1,math.floor(idx/CC.MenuThingXnum) do keys[#keys+1]=VK_DOWN end
    for i=1,idx%CC.MenuThingXnum do keys[#keys+1]=VK_RIGHT end
    keys[#keys+1]=VK_RETURN
    return selectItem(list,...)
end
-- 按敌方编号去重，防止左右互搏重复统计。
local areaSkill=112 -- 犽月流空
local attack,hurt=War_Fight_Sub,War_WugongHurtLife
local targets
function War_WugongHurtLife(enemy,skill,level)
    local damage=hurt(enemy,skill,level)
    if targets and skill==areaSkill and damage>0 then targets[enemy]=true end
    return damage
end
function War_Fight_Sub(id,slot,...)
    if WAR.Person[id]["人物编号"]~=0 then return attack(id,slot,...) end
    targets={}
    local result=attack(id,slot,...)
    local count=0
    for _ in pairs(targets) do count=count+1 end
    targets=nil
    log("hero skill "..JY.Person[0]["武功"..slot].." targets "..count)
    return result
end
local fight=WarMain
function WarMain(id,...)
    log("battle "..id.." MP "..JY.Person[0]["内力"])
    local start=lib.GetTime()
    local result=fight(id,...)
    log("battle "..id.." "..tostring(result).." ms "..(lib.GetTime()-start))
    -- 武当三次切磋均须落败才传授秘籍，不改战斗返回值。
    if routeName=="wudang" and id==22 then
        assert(result==false,"unexpected victory")
        return result
    end
    assert(result,"lost battle "..id)
    wins[#wins+1]=id
    return result
end
local function has(id)
    for i=1,CC.MyThingNum do
        if JY.Base["物品"..i]==id and JY.Base["物品数量"..i]>0 then return true end
    end
    return false
end
local function position()
    if JY.Status==GAME_MMAP then return JY.Base["人X"],JY.Base["人Y"] end
    return JY.Base["人X1"],JY.Base["人Y1"]
end
-- 主循环每帧只送一个键，交由原版地图逻辑执行移动和事件。
local function press(key)
    pending=key
    if JY.Status==GAME_MMAP then Game_MMap() else
        assert(JY.Status==GAME_SMAP)
        Game_SMap()
    end
    pending=-1
    if not host then collectgarbage("step",0) end
end
local function move(k)
    local x,y=position()
    local status=JY.Status
    press(({VK_UP,VK_RIGHT,VK_LEFT,VK_DOWN})[k])
    if JY.Status==status then
        local a,b=position()
        assert(a==x+CC.DirectX[k] and b==y+CC.DirectY[k],"blocked "..x..","..y.." dir "..k)
        if status==GAME_MMAP then world=world+1 else steps=steps+1 end
    end
end
-- 场景内按实时碰撞做 BFS。对话要停在邻格，路过事件要站上目标格。
local function walk(tx,ty,face)
    local x,y=position()
    local start=x+y*64
    local prev,queue,head={[start]=0},{start},1
    local sc=JY.Scene[JY.SubScene]
    local exits={}
    for i=1,3 do exits[sc["出口X"..i]+64*sc["出口Y"..i]]=true end
    exits[sc["跳转口X1"]+64*sc["跳转口Y1"]]=true
    while queue[head] do
        local p=queue[head]
        head=head+1
        local a,b=p%64,math.floor(p/64)
        local dist=math.abs(a-tx)+math.abs(b-ty)
        if dist==(face and 1 or 0) then
            local route={}
            while p~=start do
                local k=prev[p]
                route[#route+1]=k
                p=p-CC.DirectX[k]-64*CC.DirectY[k]
            end
            for i=#route,1,-1 do
                move(route[i])
                local u,v=position()
                local slot=GetS(JY.SubScene,u,v,3)
                if slot>=0 and GetD(JY.SubScene,slot,4)>0 and slot~=JY.OldDPass and i>1 then
                    -- 路过剧情可能移动 NPC 或打开通道，处理完再按新地图重新寻路。
                    press(-1)
                    return walk(tx,ty,face)
                end
            end
            if face then
                for k=1,4 do
                    if a+CC.DirectX[k]==tx and b+CC.DirectY[k]==ty then
                        press(({VK_UP,VK_RIGHT,VK_LEFT,VK_DOWN})[k])
                        local u,v=position()
                        assert(u==a and v==b,"target not solid")
                    end
                end
            end
            return
        end
        for k=1,4 do
            local u,v=a+CC.DirectX[k],b+CC.DirectY[k]
            local q=u+64*v
            if not prev[q] and u>=1 and u<=62 and v>=1 and v<=62 and
                (not exits[q] or (u==tx and v==ty)) and SceneCanPass(u,v) then
                prev[q]=k
                queue[#queue+1]=q
            end
        end
    end
    local near,dist={},1000
    for cell in pairs(prev) do
        local a,b=cell%64,math.floor(cell/64)
        dist=math.min(dist,math.abs(tx-a)+math.abs(ty-b))
        for k=1,4 do
            local d=GetS(JY.SubScene,a+CC.DirectX[k],b+CC.DirectY[k],3)
            if d>=0 then
                for f=2,4 do
                    local e=GetD(JY.SubScene,d,f)
                    if e>0 then near[e]=true end
                end
            end
        end
    end
    local avail=""
    for id in pairs(near) do avail=avail.." "..id end
    error("no path "..tx..","..ty.." dist "..dist.." reachable"..avail)
end
-- 子地图通过跳转口通行。明教地道（13）有自己的大地图出口。
local function portal(id)
    local s=JY.Scene[JY.SubScene]
    assert(s["跳转场景"]==id,"wrong portal "..id)
    walk(s["跳转口X1"],s["跳转口Y1"])
    press(-1)
    assert(JY.SubScene==id,"portal blocked "..id)
    press(-1)
end
local releases={}
local function visit(id)
    if id==JY.SubScene then return end
    if parents[JY.SubScene] and JY.SubScene~=13 then
        portal(parents[JY.SubScene])
        if id==JY.SubScene then return end
    end
    local dest=parents[id] or id
    if JY.SubScene~=dest then
        if JY.Status==GAME_SMAP then
            local s=JY.Scene[JY.SubScene]
            local exit=({[94]=2,[56]=3})[JY.SubScene] or 1
            walk(s["出口X"..exit],s["出口Y"..exit])
            press(-1)
        end
        assert(JY.Status==GAME_MMAP,"exit blocked")
        for _,id in ipairs(releases) do
            assert(instruct_16(id),"absent "..id)
            dismiss=id
            press(VK_ESCAPE)
            dismiss=nil
            assert(not instruct_16(id),"still in team "..id)
        end
        releases={}
        local x,y=position()
        local path=assert(roads[(y*480+x)*128+dest],"unknown start "..x..","..y)
        for i=1,#path do
            assert(JY.Status==GAME_MMAP)
            move(tonumber(path:sub(i,i)))
        end
        assert(JY.Status==GAME_SMAP and JY.SubScene==dest,"entrance closed "..dest)
        log("entered "..dest)
        press(-1)
    end
    if dest~=id then portal(id) end
end
-- 读取事件表的对话、用物、路过三个槽，核对地图格仍指向同一事件。
local function trigger(event,thing)
    local scene=JY.SubScene
    for _,field in ipairs(thing and {3} or {2,4}) do
        for d=0,CC.DNum-1 do
            if GetD(scene,d,field)==event then
                local x,y=GetD(scene,d,9),GetD(scene,d,10)
                if GetS(scene,x,y,3)==d and (scene~=0 or event~=1 or d==4) then
                    walk(x,y,field~=4)
                    if field==4 then press(-1) else
                        item=thing
                        press(thing and VK_ESCAPE or VK_RETURN)
                        item=nil
                    end
                    return
                end
            end
        end
    end
    error("inactive event "..event.." scene "..scene)
end
local function run()
    -- 只强化测试主角。其他人物、任务物品、开门条件和胜负由游戏处理。
    local p=JY.Person[0]
    p["生命最大值"],p["生命"]=999,999
    p["内力最大值"],p["内力"]=9999,9999
    p["攻击力"],p["防御力"],p["轻功"]=500,500,150
    assert(JY.Wugong[areaSkill]["攻击范围"]==3 and JY.Wugong[areaSkill]["杀伤范围10"]==3)
    p["武功1"],p["武功等级1"]=areaSkill,900
    p["左右互搏"]=1
    -- 仅高品德支线调整主角品德，不改 NPC 和剧情标志。
    if routeName=="wudang" or routeName=="xuzhu" then p["品德"]=100 end
    if routeName=="wudang" then
        p["生命最大值"],p["生命"]=5,5
        p["攻击力"],p["防御力"],p["轻功"]=150,0,1
    end
    lib.GetKey=function() local k=pending pending=-1 return k end
    log(routeName)
    assert(has(234) and seen[691])
    for step in itinerary:gmatch("%S+") do
        log("step "..step)
        local op,n=step:match("^([+pqd%-])(%d+)$")
        if op then
            n=tonumber(n)
            if op=="d" then releases[#releases+1]=n
            elseif op=="p" or op=="q" then assert(instruct_16(n)==(op=="p"),step)
            else assert(has(n)==(op=="+"),step) end
        else
            local scene=tonumber(step:match("^%d+"))
            local event=tonumber(step:match(":(%d+)"))
            local thing=tonumber(step:match("@(%d+)"))
            local before=seen[event] or 0
            answers={}
            for answer in step:gmatch("[yn]") do answers[#answers+1]=answer end
            visit(scene)
            if event and (seen[event] or 0)==before then trigger(event,thing) end
            assert(not event or (seen[event] or 0)>before,"missed "..step)
            assert(#answers==0,"unused choice "..step)
        end
    end
    if book==0 then assert(JY.Status==GAME_END,"ending not reached")
    elseif book>0 then assert(has(book),"missing book "..book) end
    if book==144 then
        assert(has(225) or has(226) or has(227))
        assert(table.concat(wins,",")==(routeName=="fox-good" and "3,1,2,4" or "0"))
    end
    log("world "..world.." local "..steps.." wins "..table.concat(wins,","))
    log("PASS")
end
function Game_Cycle()
    local ok,err=pcall(run)
    if not ok then log(tostring(err)) end
    local f=assert(io.open(SavePath.."result.txt","wb"))
    f:write(table.concat(trace,"\n"))
    f:close()
    lib.CommitSave()
    if not host then while true do delay(100) end end
end
