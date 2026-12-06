-- 旧版 50/26 读取主角当前贴图号，50/48 显示变量 x0。
-- Lua 引擎按图像索引绘制，旧版事件以索引的两倍表示贴图号。
local picture = JY.MyPic * 2
DrawStrBoxWaitKey(string.format("x0=%d", picture), C_WHITE, CC.DefaultFont)
