-- 原版河洛客栈的韦大宝服务。保留两个实际菜单，只跳过对话和转场动画。
CONFIG.NewEventPath=CONFIG.ScriptPath.."newevent/"
Talk=function() end
TalkEx=Talk
SetD(1,19,2,1)
local inns={{3,21,50},{40,26,43},{60,26,42},{61,23,49}}
local box,rows,keys
function DrawBox(x,y,right,bottom)
    assert(x>=0 and y>=0 and right<CC.ScreenW and bottom<CC.ScreenH,
        ("inn menu (%d,%d)-(%d,%d) outside %dx%d"):format(x,y,right,bottom,CC.ScreenW,CC.ScreenH))
    box={x,y,right,bottom}
    rows={}
end
function lib.DrawStr(x,y,text,color,size)
    -- 场景名称来自原始双字节存档，沿用 ShowMenu 的半角宽度。
    for i,inn in ipairs(inns) do
        if text==JY.Scene[inn[1]]["名称"] then
            assert(x>=box[1] and x+#text*size/2<=box[3])
            assert(y>=box[2] and y+size<=box[4])
            if i>1 then assert(y>=rows[i-1]) end
            rows[i]=y+size
        end
    end
end
function WaitKey()
    return assert(table.remove(keys,1),"unexpected inn menu input")
end
for choice=0,#inns do
    JY.Status,JY.SubScene,JY.CurrentD=GAME_SMAP,1,19
    keys={VK_UP,VK_RETURN} -- 从首项循环到“瞬息千里”
    for i=2,choice do keys[#keys+1]=VK_DOWN end
    keys[#keys+1]=choice==0 and VK_ESCAPE or VK_RETURN
    JY.SceneNewEventFunction[1](1)
    assert(#keys==0 and #rows==#inns)
    if choice==0 then
        assert(JY.SubScene==1)
    else
        local id,x,y=table.unpack(inns[choice])
        assert(JY.SubScene==id and JY.Base["人X1"]==x and JY.Base["人Y1"]==y)
        assert(JY.Base["人X"]==JY.Scene[id]["外景入口X1"] and
               JY.Base["人Y"]==JY.Scene[id]["外景入口Y1"]+1)
    end
end
print("PASS original: inn menu bounds, cancel and all four destinations")
