local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
package.path = DIR .. "?.lua;" .. package.path

-- Havannah rules: the hexagon's cells, corners and sides; the three wins
-- (the ring test checked against a flood fill on random games); draw,
-- undo and saves.
describe("Havannah board", function()
    local Board

    setup(function()
        Board = dofile(DIR .. "board.lua")
    end)

    local function at(b, q, r) return Board.geometry(b.n).id[q * 100 + r] end

    -- Plays the listed cells for one colour (the other passes on far cells).
    local function stones(b, list, filler)
        local k = 1
        for _, qr in ipairs(list) do
            b.turn = Board.BLACK
            local res = b:playIndex(at(b, qr[1], qr[2]))
            if res ~= "placed" then return res end
            b.turn = Board.WHITE
            b:playIndex(at(b, filler[k][1], filler[k][2]))
            k = k + 1
        end
        return "placed"
    end

    it("a side-n hexagon: 3n(n-1)+1 cells, 6 corners, 6 sides of n-2 cells", function()
        for _, n in ipairs(Board.SIZES) do
            local g = Board.geometry(n)
            assert.are.equal(3 * n * (n - 1) + 1, g.count)
            assert.are.equal(6, #g.corners)
            local per = {}
            for i = 1, g.count do
                if g.side[i] ~= 0 then per[g.side[i]] = (per[g.side[i]] or 0) + 1 end
            end
            local sides = 0
            for _, k in pairs(per) do sides = sides + 1; assert.are.equal(n - 2, k) end
            assert.are.equal(6, sides)
        end
    end)

    -- White's replies: cells that never touch each other, so White never
    -- makes a shape.
    local far = { { -3, 4 }, { -1, 4 }, { 1, 3 }, { -4, 3 }, { -2, 2 }, { 0, 2 }, { 3, -3 },
                  { -2, -2 }, { 4, -2 }, { 2, -4 }, { 0, -4 }, { -3, 1 } }

    it("a ring round one cell wins", function()
        local b = Board:new{ n = 5 }
        -- The six neighbours of the centre.
        local ring = { { 1, 0 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { 0, -1 } }
        assert.are.equal("placed", stones(b, ring, far))
        b.turn = Board.BLACK
        assert.are.equal("won", b:playIndex(at(b, 1, -1)))
        assert.are.equal("ring", b.win_kind)
    end)

    it("a bridge between two corners wins", function()
        local b = Board:new{ n = 5 }
        -- Along the top side, corner (0,-4) to corner (4,-4).
        local line = { { 0, -4 }, { 1, -4 }, { 2, -4 }, { 3, -4 } }
        assert.are.equal("placed", stones(b, line, far))
        b.turn = Board.BLACK
        assert.are.equal("won", b:playIndex(at(b, 4, -4)))
        assert.are.equal("bridge", b.win_kind)
    end)

    it("a fork touching three sides wins; corners are on no side", function()
        local b = Board:new{ n = 5 }
        -- From the top side (r = -4) through the middle to the bottom-right
        -- side (q + r = 4), then out to the left side (q = -4). (-4, 0)
        -- would be a corner, which is on no side.
        local g = Board.geometry(5)
        assert.are_not.equal(0, g.corner[at(b, -4, 0)])
        local path = { { 1, -4 }, { 1, -3 }, { 1, -2 }, { 1, -1 }, { 0, 0 }, { -1, 0 }, { -2, 0 },
                       { -3, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 3, 1 } }
        assert.are.equal("placed", stones(b, path, far))
        b.turn = Board.BLACK
        assert.are.equal("won", b:playIndex(at(b, -4, 1)))
        assert.are.equal("fork", b.win_kind)
        assert.is_true(b:isChainCell(at(b, 0, 0)))
    end)

    it("the ring test agrees with a flood fill on random games", function()
        local function hasRing(cells, g, p)
            local seen, stack = {}, {}
            for i = 1, g.count do
                if cells[i] ~= p then
                    for d = 1, 6 do
                        if not g.nb[i][d] and not seen[i] then seen[i] = true; stack[#stack + 1] = i end
                    end
                end
            end
            while #stack > 0 do
                local i = table.remove(stack)
                for d = 1, 6 do
                    local j = g.nb[i][d]
                    if j and not seen[j] and cells[j] ~= p then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            for i = 1, g.count do if cells[i] ~= p and not seen[i] then return true end end
            return false
        end
        local rings = 0
        for seed = 1, 120 do
            math.randomseed(seed)
            local b = Board:new{ n = 5 }
            local g = Board.geometry(5)
            while b.status == "playing" do
                local e = {}
                for i = 1, g.count do if b.cells[i] == 0 then e[#e + 1] = i end end
                local p = b.turn
                local res = b:playIndex(e[math.random(#e)])
                local ref = hasRing(b.cells, g, p)
                local got = res == "won" and b.win_kind == "ring"
                if got then rings = rings + 1 end
                assert.are.equal(ref, got or (ref and res == "won"), "seed " .. seed)
            end
        end
        assert.is_true(rings > 5)
    end)

    it("undo replays to the position before; saves round-trip", function()
        math.randomseed(3)
        local b = Board:new{ n = 6 }
        for _ = 1, 12 do
            local e = {}
            for i = 1, b:count() do if b.cells[i] == 0 then e[#e + 1] = i end end
            b:playIndex(e[math.random(#e)])
        end
        local before = table.concat(b.cells, "")
        local turn = b.turn
        b:playIndex(1)
        assert.is_true(b:undo())
        assert.are.equal(before, table.concat(b.cells, ""))
        assert.are.equal(turn, b.turn)
        local b2 = Board:new()
        assert.is_true(b2:load(b:serialize()))
        assert.are.equal(before, table.concat(b2.cells, ""))
        assert.are.equal(6, b2.n)
        assert.is_false(Board:new():load({ n = 6, history = "1,1" }))
    end)
end)
