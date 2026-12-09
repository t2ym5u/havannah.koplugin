local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"

-- The search's own parts: its allocation-free stone placing agrees with
-- board.lua's, Hard keeps its tree between moves only while stones were
-- just added, and the tree stops growing at its memory cap.
describe("Havannah AI engine", function()
    local Board, AI

    setup(function()
        Board = dofile(DIR .. "board.lua")
        package.loaded[DIR .. "board"] = Board
        AI = dofile(DIR .. "ai.lua")
    end)

    it("places stones as board.lua does: same wins, same groups", function()
        math.randomseed(17)
        local kinds = {}
        for _, n in ipairs(Board.SIZES) do
            local g = Board.geometry(n)
            for _ = 1, 60 do
                local c1, c2 = {}, {}
                for i = 1, g.count do c1[i], c2[i] = 0, 0 end
                local S1 = { parent = {}, cmask = {}, smask = {} }
                local S2 = { parent = {}, cmask = {}, smask = {} }
                local order = {}
                for i = 1, g.count do order[i] = i end
                for i = g.count, 2, -1 do
                    local j = math.random(i)
                    order[i], order[j] = order[j], order[i]
                end
                local p = Board.BLACK
                for t = 1, g.count do
                    local i = order[t]
                    local a = Board.place(c1, g, S1, i, p)
                    assert.are.equal(a, AI._place(c2, g, S2, i, p))
                    if a then kinds[a] = true end
                    p = 3 - p
                end
                for i = 1, g.count do
                    assert.are.equal(S1.parent[i], S2.parent[i])
                    assert.are.equal(S1.cmask[i], S2.cmask[i])
                    assert.are.equal(S1.smask[i], S2.smask[i])
                end
            end
        end
        -- The boards went on past their first win: every kind came up.
        assert.is_true(kinds.ring and kinds.bridge and kinds.fork)
    end)

    it("finds the same immediate wins as placing each stone for real", function()
        math.randomseed(23)
        local found = 0
        for _, n in ipairs(Board.SIZES) do
            local g = Board.geometry(n)
            for _ = 1, 40 do
                local b = Board:new{ n = n }
                local stop = math.random(math.floor(g.count / 3), g.count - 1)
                while b.status == "playing" and #b.history < stop do
                    local e = {}
                    for i = 1, g.count do if b.cells[i] == 0 then e[#e + 1] = i end end
                    b:playIndex(e[math.random(#e)])
                end
                if b.status == "playing" then
                    for p = Board.BLACK, Board.WHITE do
                        -- The first cell where a real stone wins.
                        local want
                        for c = 1, g.count do
                            if not want and b.cells[c] == 0 then
                                local cells = {}
                                for i = 1, g.count do cells[i] = b.cells[i] end
                                local S = Board.groupsOf(cells, g)
                                if Board.place(cells, g, S, c, p) then want = c end
                            end
                        end
                        assert.are.equal(want, AI.winningCell(b.cells, g, b.groups, p))
                        if want then found = found + 1 end
                    end
                end
            end
        end
        assert.is_true(found > 10)
    end)

    it("Hard reuses its tree after two moves, not after an undo", function()
        local b = Board:new{ n = 5 }
        b:playIndex(20); b:playIndex(31)
        math.randomseed(3)
        local cfg = { playouts = 3000, max_time = 100, reuse = true }
        local m = AI.mcts(b.cells, b.groups, b.n, b.turn, cfg)
        b:playIndex(m)
        local root = AI._lastTree().root
        local kid
        for k = 1, #root.moves do if root.moves[k] == m then kid = root.kids[k] end end
        assert.is_truthy(kid)
        local best, bn = nil, -1
        for k = 1, #kid.moves do
            if kid.N[k] > bn then best, bn = k, kid.N[k] end
        end
        local reply_node = kid.kids[best]
        assert.is_truthy(reply_node)
        local held = reply_node.total
        b:playIndex(kid.moves[best])
        AI.mcts(b.cells, b.groups, b.n, b.turn, cfg)
        assert.are.equal(reply_node, AI._lastTree().root)
        assert.is_true(reply_node.total > held)
        -- An undo empties a cell: a fresh tree.
        b:undo(); b:undo(); b:undo()
        AI.mcts(b.cells, b.groups, b.n, b.turn, cfg)
        assert.are_not.equal(reply_node, AI._lastTree().root)
    end)

    it("stops growing the tree at its cap", function()
        local b = Board:new{ n = 8 }
        b:playIndex(1)
        math.randomseed(4)
        AI.mcts(b.cells, b.groups, b.n, b.turn, { playouts = 3000, max_time = 100,
                                                  reuse = true, max_entries = 2000 })
        local function entries(node)
            local t = #node.moves
            for _, kid in pairs(node.kids) do t = t + entries(kid) end
            return t
        end
        local root = AI._lastTree().root
        assert.is_true(entries(root) <= 2000 + 2 * #root.moves)
    end)
end)
