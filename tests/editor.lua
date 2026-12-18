-- lua tests/editor.lua
-- 以界面中的可选操作驱动两版修改器，不读写玩家存档。
SavePath=""
dofile("config.lua")
dofile("script/jymain.lua")
local edit=dofile("script/editor.lua")

local function tap(...)
    local actions={...}
    local closed=false
    lib.EditorPanel=function(rows)
        if not rows then closed=true; return end
        local action=table.remove(actions,1)
        if action=="B" then return 0 end
        for i,row in ipairs(rows) do
            if row[8] and (row[8]==action or row[6]==action) then return i end
        end
        error("找不到操作 "..tostring(action))
    end
    edit()
    assert(closed and #actions==0)
end

for _,source in ipairs({"script/","mods/clzr/script/"}) do
    lib={}
    dofile(source.."jyconst.lua")
    SetGlobalConst()
    SetGlobal()
    JY.Status=GAME_SMAP
    for i=1,CC.MyThingNum do JY.Base["物品"..i]=-1 end
    for i=1,CC.TeamNum do JY.Base["队伍"..i]=i<=2 and i-1 or -1 end
    for i=0,1 do
        local p={["姓名"]="队员"..i,["生命"]=35,["内力"]=24}
        for key in pairs(CC.PersonAttribMax) do p[key]=50 end
        JY.Person[i]=p
    end
    local hero,other=JY.Person[0],JY.Person[1]
    tap("攻击力","+10","B","B")
    assert(hero["攻击力"]==50)
    tap("next","攻击力","设为上限","应用","返回游戏")
    assert(other["攻击力"]==CC.PersonAttribMax["攻击力"] and hero["攻击力"]==50)
    tap("生命最大值","-100","应用","内力最大值","设为上限","应用","B")
    assert(hero["生命"]==1 and hero["生命最大值"]==1)
    assert(hero["内力最大值"]==CC.PersonAttribMax["内力最大值"])
    tap("forward","资质","+1","应用","forward","御剑能力","+10","应用",
        "forward","医疗能力","-1","应用","B")
    assert(hero["资质"]==51 and hero["御剑能力"]==60 and hero["医疗能力"]==49)
    tap("全队恢复","取消","B")
    assert(hero["体力"]==50)
    WarSetGlobal()
    WAR.PersonNum,WAR.CurID=2,1
    JY.Status=GAME_WMAP
    WAR.Person[0]["人物编号"]=0
    WAR.Person[1]["人物编号"]=1
    WAR.Person[1]["死亡"]=false
    tap("防御力","+1","应用","全队恢复","确认恢复","返回游戏")
    assert(other["防御力"]==51 and other["生命"]==50 and other["体力"]==100)
    assert(hero["体力"]==50 and hero["防御力"]==50)
    JY.Status=GAME_MMAP
    tap("全队恢复","确认恢复","返回游戏")
    assert(hero["内力"]==hero["内力最大值"] and hero["受伤程度"]==0 and hero["中毒程度"]==0)
    tap("加银两","+100","B","B")
    assert(JY.Base["物品1"]==-1)
    tap("加银两","+1000","确认增加","返回游戏")
    assert(JY.Base["物品1"]==CC.MoneyID and JY.Base["物品数量1"]==1000)
    tap("加银两","+10000","+10000","+10000","+10000","确认增加","返回游戏")
    assert(JY.Base["物品数量1"]==32767 and JY.Base["物品2"]==-1)
    for i=1,CC.MyThingNum do JY.Base["物品"..i]=1 end
    tap("加银两","B","B")
    assert(not instruct_31(1))
    print("PASS",source)
end

-- 体力不足时打开修改器，恢复后应重建指令列表，且不消耗行动。
CONFIG.ScriptPath="script/"
local choices={"全队恢复","确认恢复","返回游戏"}
function lib.EditorPanel(rows)
    if not rows then return end
    local label=table.remove(choices,1)
    for i,row in ipairs(rows) do if row[6]==label then return i end end
    error("找不到 "..tostring(label))
end
IncludeFile()
SetGlobalConst()
SetGlobal()
WarSetGlobal()
JY.Status=GAME_WMAP
for i=1,CC.TeamNum do JY.Base["队伍"..i]=i==1 and 0 or -1 end
for i=1,CC.MyThingNum do JY.Base["物品"..i]=-1 end
JY.Person[0]={["姓名"]="队员",["内力"]=1,["体力"]=1}
for key in pairs(CC.PersonAttribMax) do JY.Person[0][key]=1 end
WAR.PersonNum,WAR.CurID=1,0
local unit=WAR.Person[0]
unit["人物编号"],unit["死亡"],unit["移动步数"]=0,false,2
local function noop() end
lib.EnableKeyRepeat,DrawString,ShowScreen,Cls,DrawBox=noop,noop,noop,noop,noop
function War_GetMinNeiLi() return 1 end
function War_MoveMenu() error("移动不能自动执行") end
function War_FightMenu() return 1 end
local keys={-2,VK_DOWN,VK_RETURN}
function lib.GetKey(allowed)
    if not allowed then return -1 end
    return assert(table.remove(keys,1))
end
assert(War_Manual()==-2 and #choices==0 and unit["移动步数"]==2)
print("PASS battle menu refresh")
