local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
package.path = DIR .. "?.lua;" .. package.path

-- Computer player: takes a win at once, blocks one, answers within a
-- Kobo-scale budget, and the levels are ordered.
describe("Havannah AI", function()
    local Board, AI

    setup(function()
        Board = dofile(DIR .. "board.lua")
        package.loaded[DIR .. "board"] = Board
        AI = dofile(DIR .. "ai.lua")
    end)

    local function at(n, q, r) return Board.geometry(n).id[q * 100 + r] end

    -- Black owns the top side but its last cell; White to move or Black.
    local function nearBridge(turn)
        local b = Board:new{ n = 5 }
        for q = 0, 3 do
            b.turn = Board.BLACK
            b:playIndex(at(5, q, -4))
            b.turn = Board.WHITE
            b:playIndex(at(5, ({ -3, -1, 1, -4 })[q + 1], ({ 4, 4, 3, 3 })[q + 1]))
        end
        b.turn = turn
        return b, at(5, 4, -4)
    end

    it("takes a win at once", function()
        local b, cell = nearBridge(Board.BLACK)
        assert.are.equal(cell, AI.chooseMove(b, "easy"))
    end)

    it("blocks the opponent's win", function()
        local b, cell = nearBridge(Board.WHITE)
        assert.are.equal(cell, AI.chooseMove(b, "easy"))
    end)

    local function game(lvB, lvW, seed)
        math.randomseed(seed)
        local b = Board:new{ n = 5 }
        while b.status == "playing" do
            b:playIndex(AI.chooseMove(b, b.turn == Board.BLACK and lvB or lvW))
        end
        return b.winner
    end

    it("Medium beats Easy", function()
        local saved = AI.time_scale
        AI.time_scale = 1 / 25
        local wins = 0
        for seed = 1, 4 do
            local w = (seed % 2 == 1) and game("medium", "easy", seed) or game("easy", "medium", seed)
            if (seed % 2 == 1 and w == Board.BLACK) or (seed % 2 == 0 and w == Board.WHITE) then
                wins = wins + 1
            end
        end
        AI.time_scale = saved
        assert.is_true(wins >= 3, "medium won " .. wins .. "/4")
    end)

    it("a Hard move stays within its time cap at Kobo speed", function()
        local saved = AI.time_scale
        AI.time_scale = 1 / 25
        local b = Board:new{ n = 8 }
        b:playIndex(1)
        local t = os.clock()
        AI.chooseMove(b, "hard")
        AI.time_scale = saved
        assert.is_true(os.clock() - t < 2.5 / 25 + 0.3)
    end)
end)
