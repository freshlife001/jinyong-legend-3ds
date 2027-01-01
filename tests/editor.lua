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
        for _,row in ipairs(rows) do
            local x,y,w,h=table.unpack(row,1,4)
            assert(x>=0 and y>=0 and x+w<=320 and y+h<=240,row[6])
            -- 下屏 DrawControl 的字体和左右边距。测试源码是 UTF-8。
            local size=({title=17,note=14,side=14})[row[5]] or 15
            local text=row[6]..(row[7] or "")
            local _,ascii=text:gsub("[ -~]","")
            assert((utf8.len(text)-ascii/2)*size+(row[7] and 18 or 0)<=w,text)
        end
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

-- 在两版实际海岸上验证开关、船位、罗盘和场景绘制参数。
local function checkExploration(source)
    local root=source=="script/" and "data/" or "mods/clzr/data/"
    local function read(file)
        local f=assert(io.open(root..file,"rb"))
        local data=f:read("*a")
        f:close()
        return data
    end
    local layers={[0]=read("earth.002"),[3]=read("buildx.002"),[4]=read("buildy.002")}
    local header=read(source=="script/" and "ranger.grp" or "save/ranger.grp")
    local b=JY.Base
    for _,key in ipairs({"船X","船Y","船方向","乘船","原版探索"}) do
        b[key]=string.unpack("<i2",header,CC.Base_S[key][1]+1)
    end
    assert(RemakeEnabled() and b["船X"]==109 and b["船Y"]==100)
    dofile(source.."jymodify.lua")
    SetModify()
    local key,world,dark,compass,bottom
    function lib.GetKey() return key end
    function lib.GetMMap(x,y,l) return (string.unpack("<i2",layers[l],2*(480*y+x)+1)) end
    function lib.SetClip() end
    function lib.PicGetXY() return 32,40,16,36 end
    function lib.ShowSurface(...) bottom={...} end
    function lib.DrawMMap(...) world={...} end
    function lib.DrawSMap(s,x,y,dx,dy,pic,mask) dark=mask end
    local originalBox=DrawStrBoxWaitKey
    function DrawStrBoxWaitKey(text) compass=text end
    local function step(input,x,y,aboard)
        key=input
        Game_MMap()
        assert(b["人X"]==x and b["人Y"]==y and b["乘船"]==aboard)
        assert(bottom[2]==x and bottom[3]==y)
        if RemakeEnabled() then
            assert(bottom[4]==nil and bottom[5]==nil)
        else
            assert(bottom[4]==b["船X"] and bottom[5]==b["船Y"])
            assert(world[4]==bottom[4] and world[5]==bottom[5])
        end
    end
    local function toggle() tap("复刻版优化","点击切换","返回游戏") end
    JY.Status=GAME_MMAP
    b["人X"],b["人Y"]=108,99
    step(VK_RIGHT,109,99,1)
    assert(#world==3 and UseThing(182)==1 and not compass:find("船位"))
    step(VK_LEFT,108,99,0)
    toggle()
    step(VK_RIGHT,108,99,0)
    assert(world[4]==109 and world[5]==100 and world[6]==CC.BoatStartPic*2)
    step(VK_DOWN,108,100,0)
    step(VK_RIGHT,109,100,1)
    assert(world[6]==nil and bottom[4]==109 and bottom[5]==100)
    step(VK_UP,109,99,1)
    step(VK_LEFT,108,99,0)
    assert(world[4]==109 and world[5]==99)
    assert(UseThing(182)==1 and compass=="当前位置(108,99)  船位(109,99)")
    DrawStrBoxWaitKey=originalBox
    step(VK_DOWN,108,100,0)
    step(VK_RIGHT,108,100,0)
    toggle()
    step(VK_RIGHT,109,100,1)
    toggle()
    assert(b["船X"]==109 and b["船Y"]==100)
    step(VK_LEFT,108,100,0)
    JY.Status,JY.SubScene=GAME_SMAP,5
    b["人X1"],b["人Y1"]=12,12
    DrawSMap()
    assert(dark)
    ShowScreen()
    assert(bottom[4]==109 and bottom[5]==100)
    JY.SubScene=70
    DrawSMap()
    assert(not dark)
    JY.SubScene=5
    JY.Status=GAME_MMAP
    toggle()
    JY.Status=GAME_SMAP
    DrawSMap(1)
    assert(not dark and RemakeEnabled())
    ShowScreen()
    assert(bottom[4]==nil and bottom[5]==nil)
end

for _,source in ipairs({"script/","mods/clzr/script/"}) do
    lib={}
    dofile(source.."jyconst.lua")
    SetGlobalConst()
    SetGlobal()
    JY.Status=GAME_MMAP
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
    lib.EditorPanel=function() error("非大地图打开了修改器") end
    for _,status in ipairs({GAME_START,GAME_SMAP,GAME_WMAP,GAME_FIRSTMMAP,GAME_DEAD}) do
        JY.Status=status
        edit()
    end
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
    checkExploration(source)
    print("PASS",source)
end

-- 大地图走路可点击，菜单、场景、战斗等使用普通输入。
CONFIG.ScriptPath="script/"
local opened=false
function lib.EditorPanel(rows)
    if rows then opened=true; return 0 end
end
IncludeFile()
SetGlobalConst()
SetGlobal()
JY.Status=GAME_MMAP
for i=1,CC.TeamNum do JY.Base["队伍"..i]=i==1 and 0 or -1 end
for i=1,CC.MyThingNum do JY.Base["物品"..i]=-1 end
JY.Person[0]={["姓名"]="队员",["内力"]=50}
for key in pairs(CC.PersonAttribMax) do JY.Person[0][key]=50 end
function lib.GetKey(allowed)
    assert(allowed)
    return -2
end
Game_MMap()
assert(opened)
opened=false
local function noop() end
lib.EnableKeyRepeat,DrawString,ShowScreen,Cls,DrawBox=noop,noop,noop,noop,noop
local keys={-1,VK_ESCAPE}
function lib.GetKey(allowed)
    assert(not allowed,"非行走状态不应启用修改器")
    return assert(table.remove(keys,1))
end
MMenu()
assert(#keys==0 and not opened)
JY.Status=GAME_SMAP
JY.SubScene=0
JY.Scene[0]={["跳转场景"]=-1}
JY.Base["人方向"]=0
JY.Base["人X1"],JY.Base["人Y1"]=12,12
DrawSMap,DtoSMap,SceneCanPass=noop,noop,noop
function GetS() return -1 end
keys={-1}
Game_SMap()
assert(#keys==0 and not opened)
WarSetGlobal()
JY.Status=GAME_WMAP
WAR.PersonNum,WAR.CurID=1,0
local unit=WAR.Person[0]
unit["人物编号"],unit["死亡"],unit["移动步数"]=0,false,2
function War_GetMinNeiLi() return 1 end
function War_FightMenu() return 1 end
keys={-1,-1,VK_DOWN,VK_RETURN}
assert(War_Manual()==-2 and #keys==0 and not opened)
print("PASS world-only editor")
