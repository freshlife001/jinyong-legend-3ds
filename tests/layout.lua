-- test_game.py 把此文件和游戏脚本一起转成 GBK。用正式字节宽度检查每次绘制。
local keys,boxes,lines={}, {}, {}
local section,errors="",{}
local function check(ok,what)
    if not ok then
        local key=section.." "..what
        errors[key]=(errors[key] or 0)+1
    end
end
local pages
function WaitKey()
    if pages then pages=pages+1; return VK_RETURN end
    return assert(table.remove(keys,1),"unexpected input: "..section)
end
function DrawBox(x,y,r,b)
    check(x>=0 and y>=0 and r<CC.ScreenW and b<CC.ScreenH,"box")
    boxes[#boxes+1]={x,y,r,b}
end
function lib.DrawStr(x,y,s,color,size)
    local right,bottom=x+#s*size/2,y+size
    check(x>=0 and y>=0 and right<=CC.ScreenW and bottom<=CC.ScreenH,"screen")
    lines[#lines+1]=s
    if pages then
        local box=boxes[#boxes]
        check(x>=box[1] and y>=box[2] and right<=box[3] and bottom<=box[4],"dialogue box")
    elseif #boxes>0 then
        for i=#boxes,1,-1 do
            local box=boxes[i]
            if x>=box[1] and y>=box[2] and right<=box[3] and bottom<=box[4] then return end
        end
        check(false,"text outside box")
    end
end
local function begin(name,...)
    section,keys,boxes,lines=name,{...},{},{}
end

begin("new game",VK_LEFT,VK_RETURN)
NewGame()
local itemCount,statusCount=JY.ThingNum,JY.PersonNum*2
assert(itemCount>0 and statusCount>0)
JY.Status=GAME_SMAP
DrawSMap=function() end
local count=0
local function content(text) return text:gsub("[%s*]",""):gsub("　","") end
local function dialogue(s,flag)
    begin("dialogue "..count.." position "..flag)
    pages=0
    TalkEx(s,0,flag)
    assert(pages==math.ceil(#lines/3))
    pages=nil
    assert(content(table.concat(lines))==content(s), "talk "..count)
end
for s in io.lines(CC.TalkGrpFile) do
    for flag=0,5 do dialogue(s,flag) end
    count=count+1
end
for flag=0,5 do dialogue("A"..("测试"):rep(35).."*第二行**B",flag) end

local items,qty={},{}
local wearer=0
for i=1,JY.PersonNum-1 do
    if #JY.Person[i]["姓名"]>#JY.Person[wearer]["姓名"] then wearer=i end
end
for i=0,CC.MyThingNum-1 do items[i]=-1 end
for i=0,JY.ThingNum-1 do
    begin("inventory "..i,VK_ESCAPE)
    local owner=JY.Thing[i]["使用人"]
    JY.Thing[i]["使用人"]=wearer
    items[0],qty[0]=i,32767
    SelectThing(items,qty)
    JY.Thing[i]["使用人"]=owner
    assert(lines[2]==JY.Thing[i]["物品说明"])
end
for id=0,JY.ShopNum-1 do
    begin("shop "..id,VK_RETURN,VK_ESCAPE)
    JY.SubScene=CC.ShopScene[id].sceneid
    instruct_64()
end
for id=0,JY.PersonNum-1 do
    for page=1,2 do
        begin("status")
        ShowPersonStatus_sub(id,page)
    end
end
for i=1,CC.TeamNum do
    JY.Base["队伍"..i]=i
    JY.Person[i]["医疗能力"],JY.Person[i]["解毒能力"]=100,100
end
for _,menu in ipairs({MMenu,Menu_System,Menu_Status,Menu_PersonExit,Menu_Thing,Menu_Doctor,Menu_DecPoison,Menu_SaveRecord}) do
    begin("team",VK_ESCAPE)
    menu()
end
local p=JY.Person[1]
for i=1,10 do p["武功"..i]=i end
p["生命"],p["生命最大值"],p["内力"],p["体力"]=100,100,9999,100
p["用毒能力"],p["解毒能力"],p["医疗能力"]=100,100,100
if JY.ThingUseFunction[0] then
    begin("forget skill",VK_UP,VK_RETURN,VK_RETURN,VK_UP,VK_ESCAPE)
    newThing_0(0)
    assert(#keys==0 and lines[#lines]==JY.Wugong[10]["名称"])
end
WarSetGlobal()
for i=1,6 do WAR.Data["自动选择参战人"..i]=-1 end
begin("battle team",VK_RETURN,VK_UP,VK_RETURN)
WarSelectTeam()
WAR.CurID=0
WAR.Person[0]["移动步数"]=5
begin("battle commands",VK_UP,VK_RETURN)
WarShowHead()
assert(War_Manual_Sub()==-10)
begin("battle skills",VK_ESCAPE)
assert(War_FightMenu()==0)
begin("scroll",VK_DOWN,VK_UP,VK_RETURN)
local menu={}
for i=1,20 do menu[i]={tostring(i),nil,i==20 and 2 or 1} end
assert(ShowMenu(menu,#menu,0,390,41,0,0,1,1,CC.DefaultFont,C_ORANGE,C_WHITE)==20)
assert(lines[#lines]=="20")
begin("wide menu",VK_RETURN)
local wide="A"..("大侠"):rep(16)
assert(ShowMenu({{wide,nil,1}},1,0,50,50,0,0,1,1,16,C_ORANGE,C_WHITE)==1)
assert(table.concat(lines)==wide and #lines==2 and #lines[1]==47)
begin("confirm",VK_RETURN)
assert(not DrawStrBoxYesNo(-1,-1,"是否真的要离开游戏？",C_WHITE,CC.DefaultFont))
begin("long prompt",VK_UP,VK_RETURN)
assert(DrawStrBoxYesNo(-1,-1,("测试"):rep(16),C_WHITE,CC.DefaultFont))
begin("multi-page",VK_RETURN,VK_RETURN)
local text=("长提示A"):rep(140)
DrawStrBoxWaitKey(text,C_WHITE,16)
assert(table.concat(lines)==text and #boxes==2)
begin("game over",VK_UP,VK_RETURN)
instruct_15()
assert(JY.Status==GAME_END)
begin("title and feedback",VK_UP,VK_UP,VK_RETURN,VK_ESCAPE,VK_DOWN,VK_RETURN)
JY_Main_sub()
assert(#keys==0)
for name,n in pairs(errors) do print("FAIL",name,n) end
assert(not next(errors))
print(("PASS %s: %d dialogues, %d items, %d status pages and menus"):format(
    arg[2],count,itemCount,statusCount))
