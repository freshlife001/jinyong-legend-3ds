-- Append to the test RomFS copy of jymain.lua (GBK) for either edition.
-- Use an isolated SD. Require display.ok and no ERROR or crash.log.
function JY_Main_sub()
    IncludeFile()
    SetGlobalConst()
    SetGlobal()
    lib.PicInit(CC.PaletteFile)
    LoadRecord(0)
    local maps = {1, 0, 13, 24, 2}
    for round = 1, 25 do
        lib.SetClip()
        lib.LoadPicture(CC.FirstFile, -1, -1)
        lib.LoadPicture("", 0, 0)
        lib.LoadPicture(CC.FirstFile, -1, -1)
        lib.ShowSurface(0)
        lib.LoadPicture(CONFIG.PicturePath .. "end.png", -1, -1)
        lib.LoadPicture("", 0, 0)

        lib.PicInit()
        lib.PicLoadFile(CC.SMAPPicFile[1], CC.SMAPPicFile[2], 0)
        lib.PlayMIDI(string.format(CC.MIDIFile, round))
        lib.PicInit()
        WarLoadMap(maps[(round - 1) % #maps + 1])
        CleanWarMap(2, -1)
        CleanWarMap(3, 0)
        lib.PicLoadFile(CC.WMAPPicFile[1], CC.WMAPPicFile[2], 0)
        lib.PlayWAV(string.format(CC.ATKFile, 0))
        for frame = 1, 48 do
            lib.SetClip()
            local partial = frame % 2
            if partial == 1 then lib.SetClip(frame, 20, 380, 220) end
            lib.DrawWarMap(frame % 3, 24 + frame % 12, 30, 32, 30, -1)
            lib.ShowSurface(partial, round, frame)
            lib.GetKey()
        end
    end
    local marker = assert(io.open(SavePath .. "display.ok", "wb"))
    marker:write("25 music tracks and 1200 battle frames")
    assert(marker:close())
    lib.CommitSave()
    lib.Delay(1000)
end
