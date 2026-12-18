-- lua tests/auto_cancel.lua [游戏资源目录]
-- 用虚拟时钟在战斗中短按 32 毫秒。沿用正式回合、移动和出招动画逻辑。
local root=(arg[1] or ".").."/"
SavePath=""
dofile(root.."config.lua")
dofile(root.."script/jymain.lua")
dofile(root.."script/jyconst.lua")
SetGlobalConst()
SetGlobal()
CONFIG.FastShowScreen=0
local now,pressAt,button,attacks,manual
local function noop() end
lib={Debug=noop, PicInit=noop, PicLoadFile=noop, ShowSlow=noop, DrawWarMap=noop,
     ShowSurface=noop, SetClip=noop, SetWarMap=noop, CleanWarMap=noop, DrawStr=noop}
function lib.GetTime() return now end
function lib.Delay(ms) now=now+ms end
function lib.GetKey()
    if now>=pressAt and now<pressAt+32 then return button end
    return -1
end
WarSelectTeam,WarSelectEnemy,WarLoadMap,WarPersonSort,WarShowHead=noop,noop,noop,noop,noop
PlayMIDI,PlayWavE,DrawStrBoxWaitKey,War_EndPersonData=noop,noop,noop,noop
JY.Scene[0]={["进门音乐"]=0}
JY.SubScene=0
function WarLoad()
    WarSetGlobal()
    WAR.PersonNum=3
    for i=0,2 do
        local p=WAR.Person[i]
        p["人物编号"],p["我方"],p["死亡"]=i,i~=1,false
        p["坐标X"],p["坐标Y"],p["轻功"]=0,i,60
        JY.Person[i]={["头像代号"]=0,["受伤程度"]=0}
    end
end
function War_Manual()
    assert(WAR.AutoFight==0)
    if not manual then
        manual=1
        return War_AutoMenu()
    end
    manual=2
    return 0
end
function War_isEnd()
    assert(WAR.CurID<2 or manual==2,"漏掉取消按键")
    return manual==2 and 1 or 0
end
function War_Think() return 1 end
function War_AutoSelectWugong() return 1 end
function lib.GetWarMap(x,y,layer)
    if layer==3 then return x end
    if layer==4 and y==1 then return 2 end
    return 0
end
function War_AutoMove()
    if WAR.CurID==0 then War_MovePerson(3,0,true) end
    return 1
end
function War_AutoExecuteFight()
    War_ShowFight(WAR.CurID,0,-1,1,0,0,0)
    attacks=attacks+1
end

local function check(at,key,steps,completed)
    now,pressAt,button,attacks,manual=0,at,key,0,nil
    assert(WarMain(0,true))
    assert(WAR.CurID==completed and attacks==completed,"取消后丢失或重复行动")
    assert(WAR.Person[0]["坐标X"]==steps and WAR.Person[0]["移动步数"]==4-steps)
end
check(80,VK_ESCAPE,0,0)       -- 头像显示
check(80,VK_RETURN,0,0)       -- 保留 A 键
check(330,VK_ESCAPE,1,0)      -- 移动第一步后
check(560,VK_ESCAPE,3,2)      -- 出招后完成本招，敌方正常行动
check(1020,VK_ESCAPE,3,2)     -- 命中停顿
check(1600,VK_ESCAPE,3,2)     -- 伤害数字
check(2200,VK_ESCAPE,3,2)     -- 敌方回合
check(2600,VK_ESCAPE,3,2)     -- 敌方出招
print("PASS auto cancel",root)
