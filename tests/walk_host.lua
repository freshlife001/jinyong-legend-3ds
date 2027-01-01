-- 无画面回归后端（Lua 5.4）。用内存模拟 3DS 的 Byte 和地图 API。
-- 沿用正式 Lua 的移动、菜单、事件、战斗 AI、伤害和奖励逻辑，不预置剧情标志。
local scenes=arg[1]=="--scenes"
local layout=arg[1]=="--layout"
local original=(scenes or layout) and arg[2]=="original"
local root=original and "" or "mods/clzr/"
SavePath=(scenes or layout) and "" or arg[2].."/"
CONFIG={Type=0,Rotate=0,Width=400,Height=240,XScale=18,YScale=9,FastShowScreen=0,
    OSCharSet=0,ScriptPath=root.."script/",OldEventPath=root.."script/oldevent/",
    DataPath=root.."data/",SoundPath="",PicturePath="",SkipLegacyImport=true}
local function read(path)
    local f=assert(io.open(path,"rb"))
    local s=f:read("a")
    f:close()
    return s
end
local function noop() end
lib={}
for name in ("Background Delay DrawMMap DrawRect DrawSMap DrawStr DrawWarMap EnableKeyRepeat FillColor LoadMMap LoadPicture LoadSMap LoadWarMap PicInit PicLoadCache PicLoadFile PlayMIDI PlayMPEG PlayWAV SetClip ShowSlow ShowSurface UnloadMMap CommitSave"):gmatch("%w+") do lib[name]=noop end
function lib.GetKey() return -1 end
function lib.GetTime() return math.floor(os.clock()*1000) end
function lib.PicGetXY() return 32,32,0,0 end
function lib.CharSet(s) return s end
function lib.Debug(s) print(s) end
Byte={}
function Byte.create() return {} end
function Byte.loadfile(buf,path,offset,n)
    local f=assert(io.open(path,"rb"))
    f:seek("set",offset)
    buf.raw=assert(f:read(n))
    f:close()
end
-- 与 src/luafun.c 一样，先截断为 16 位，再按读取接口解释符号。
-- 写入值只存于本次进程的覆盖表，原始地图和开局存档保持只读。
function Byte.getu16(t,i)
    return t[i] or (string.unpack("<I2",t.raw,i+1))
end
function Byte.get16(t,i)
    local v=Byte.getu16(t,i)
    return v>=32768 and v-65536 or v
end
function Byte.get32(t,i) return (string.unpack("<i4",t.raw,i+1)) end
function Byte.set16(t,i,v) t[i]=math.modf(v+0.0)%65536 end
Byte.setu16=Byte.set16
function Byte.getstr(t,i,n) return t[i] or t.raw:sub(i+1,i+n):match("^[^%z]*") end
function Byte.setstr(t,i,n,v) t[i]=v:sub(1,n) end
local data=CONFIG.DataPath
local template=original and data or data.."save/"
local S={raw=read(template.."allsin.grp")}
local D={raw=read(template.."alldef.grp")}
local M={}
for i,name in ipairs({"earth","surface","building","buildx","buildy"}) do
    M[i-1]={raw=read(data..name..".002")}
end
function lib.GetMMap(x,y,l) return Byte.get16(M[l],2*(480*y+x)) end
function lib.GetD(s,id,i) return Byte.get16(D,2*((s*200+id)*11+i)) end
function lib.SetD(s,id,i,v) D[2*((s*200+id)*11+i)]=v end
function lib.GetS(s,x,y,l) return Byte.get16(S,2*((s*6+l)*4096+y*64+x)) end
function lib.SetS(s,x,y,l,v) S[2*((s*6+l)*4096+y*64+x)]=v end
local war
function lib.LoadWarMap(idx,grp,id)
    local start=id==0 and 0 or string.unpack("<I4",read(idx),4*id-3)
    war={}
    local raw=read(grp)
    for l=0,5 do
        lib.CleanWarMap(l,0)
        if l<2 then
            for i=0,4095 do war[l][i]=string.unpack("<i2",raw,start+2*(l*4096+i)+1) end
        end
    end
end
function lib.CleanWarMap(l,v) war[l]=setmetatable({},{__index=function() return v end}) end
function lib.GetWarMap(x,y,l)
    if x<0 or y<0 or x>=64 or y>=64 then return 0 end
    return war[l][y*64+x]
end
function lib.SetWarMap(x,y,l,v)
    if x>=0 and y>=0 and x<64 and y<64 then war[l][y*64+x]=v end
end
if layout then CONFIG.ScriptPath=arg[3].."/script/" end
dofile(layout and CONFIG.ScriptPath.."jymain.lua" or "script/jymain.lua")
-- Lua 5.1 的 random 会将实数上界截断为整数。
function Rnd(i) return math.random(math.modf(i)+0)-1 end
IncludeFile()
SetGlobalConst()
SetGlobal()
SetModify()
CC.R_IDXFilename[0]=template.."ranger.idx"
CONFIG.DataPath=template
if layout then
    for i=1,3 do CC.R_IDXFilename[i]=template.."r"..i..".idx" end
    SavePath=arg[3].."/"
    CONFIG.Version="0.0.0"
    CONFIG.PicturePath="pic/"
    dofile(arg[4])
    return
end
-- 源文件对白未生成运行时字节索引。跳过纯显示，不跳过选择和事件分支。
ReadTalk=function(id) return tostring(id) end
DrawSMap=noop
WarDrawMap=noop
if scenes then
    LoadRecord(0)
    dofile("tests/scene_transitions.lua")
    if original then dofile("tests/inn_travel.lua") end
    return
end
dofile(arg[1])
math.randomseed(42)
NewGame()
JY.SubScene=CC.NewGameSceneID
JY.Base["人X1"],JY.Base["人Y1"]=CC.NewGameSceneX,CC.NewGameSceneY
JY.MyPic=CC.NewPersonPic
JY.Status=GAME_SMAP
JY.MMAPMusic=-1
Init_SMap(0)
oldCallEvent(CC.NewGameEvent)
Game_Cycle()
