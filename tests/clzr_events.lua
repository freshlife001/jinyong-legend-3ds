-- Execute staged Lua scripts against the original little-endian KDEF instruction stream.
local source, scripts = assert(arg[1]), assert(arg[2])
local function read(path)
    local file = assert(io.open(path, "rb"))
    local bytes = file:read("*a")
    file:close()
    return bytes
end

local index = read(source .. "/kdef.idx")
local data = read(source .. "/kdef.grp")
local function uint16(bytes, pos)
    local lo, hi = bytes:byte(pos, pos + 1)
    return lo + hi * 256
end

-- Operand counts for the standard instructions used by Canglong.
local widths = {
    [0]=0,[1]=3,[2]=2,[3]=13,[4]=3,[5]=2,[6]=4,[7]=0,[9]=2,[10]=1,
    [11]=2,[12]=0,[13]=0,[14]=0,[15]=1,[16]=3,[17]=5,[18]=3,[19]=2,
    [20]=2,[21]=1,[22]=0,[25]=4,[26]=5,[27]=3,[28]=5,[29]=5,[30]=4,
    [31]=3,[32]=2,[33]=3,[34]=2,[35]=4,[37]=1,[39]=1,[40]=1,[41]=3,
    [42]=2,[43]=3,[44]=6,[45]=2,[46]=2,[47]=2,[48]=2,[50]=7,[52]=0,
    [57]=0,[60]=5,[62]=6,[64]=0,[66]=1,[67]=1
}
-- Index of the true jump operand (the false jump follows it).
local jumps = {
    [4]=2,[5]=1,[6]=2,[9]=1,[11]=1,[16]=2,[18]=2,[20]=1,
    [28]=4,[29]=4,[31]=2,[42]=1,[43]=2,[50]=6,[60]=4
}

local dispatch
for opcode in pairs(widths) do
    local op = opcode
    _G["instruct_" .. op] = function(...) return dispatch(op, ...) end
end

local runs, branches = 0, 0
local function testEvent(id, words)
    local script = assert(loadfile(scripts .. "/oldevent_" .. id .. ".lua"))
    if id == 1086 then
        -- The port implements the two extended debug instructions in native Lua.
        assert(table.concat(words, ",") == "50,26,0,0,3064,28,0,0,50,48,0,1,0,0,0,0,0,-1")
        CC, C_WHITE = {DefaultFont=16}, 255
        for _, picture in ipairs({0, 3445, 3700}) do
            JY = {MyPic=picture}
            local calls = 0
            DrawStrBoxWaitKey = function(message, color, size)
                calls = calls + 1
                assert(message == "x0=" .. picture * 2 and color == C_WHITE and size == CC.DefaultFont)
            end
            script()
            assert(calls == 1)
            runs = runs + 1
        end
        return
    end

    local pending, explored = {""}, {}
    while #pending > 0 do
        local prefix = table.remove(pending)
        local path, pc = "", 1
        local function check(ok, message)
            if not ok then
                error(string.format("event %d, word %d, choices '%s': %s", id, pc-1, path, message))
            end
        end
        dispatch = function(op, ...)
            check(words[pc] == op, string.format("expected opcode %s, got %d", tostring(words[pc]), op))
            local n = widths[op]
            check(select("#", ...) == n, "incorrect operand count")
            for i = 1, n do
                check(select(i, ...) == words[pc+i], "incorrect operand " .. i)
            end
            local nextPC = pc + n + 1
            local jump = jumps[op]
            if jump then
                local take = prefix:sub(#path+1, #path+1) == "1"
                if not explored[pc] then
                    -- Replay the prefix to this branch once for its other outcome.
                    explored[pc] = {}
                    pending[#pending+1] = path .. (take and "0" or "1")
                    branches = branches + 1
                end
                explored[pc][take] = true
                path = path .. (take and "1" or "0")
                local delta = words[pc+jump+(take and 0 or 1)]
                check(delta >= 0, "backward jumps require a bounded loop test")
                pc = nextPC + delta
                return take
            end
            pc = nextPC
        end
        script()
        check(words[pc] == 7 or words[pc] == -1, "Lua returned before KDEF")
        runs = runs + 1
    end
    for pc, seen in pairs(explored) do
        assert(seen[true] and seen[false], "uncovered branch in event " .. id .. " at word " .. (pc-1))
    end
end

assert(#index == 1087 * 4)
local start = 0
for id = 0, #index/4-1 do
    local pos = 1 + id*4
    local stop = uint16(index, pos) + 65536 * uint16(index, pos+2)
    assert(stop > start and stop <= #data and stop % 2 == 0)
    local words = {}
    for byte = start+1, stop, 2 do
        local word = uint16(data, byte)
        words[#words+1] = word >= 32768 and word-65536 or word
    end
    testEvent(id, words)
    start = stop
end
assert(start == #data)
print(string.format("通过：%d 个事件，%d 个双向覆盖的判断，%d 次脚本执行", #index/4, branches, runs))
