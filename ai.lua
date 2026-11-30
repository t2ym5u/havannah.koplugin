-- ---------------------------------------------------------------------------
-- HavannahAI — computer opponent for Havannah.
--
-- The method of ygame's AI (and hex's before it): Monte Carlo tree search
-- with RAVE (all-moves-as-first) statistics. A playout fills the empty
-- cells at random, alternating colours, and stops at the first ring,
-- bridge or fork (board.lua's incremental test); a full board with none is
-- half a win for each side.
--
-- Before searching, a move that wins at once is played, and a cell where
-- the opponent would win at once is blocked.
--
-- Pure Lua, nothing from KOReader. Budgets are playouts, capped by CPU time
-- (os.clock) so a slow e-reader still answers within a few seconds; the
-- time_scale knob lets specs reproduce a Kobo's playout counts.
-- ---------------------------------------------------------------------------

local _dir = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
local Board = (package.loaded[_dir .. "board"]) or dofile(_dir .. "board.lua")

local EMPTY = 0
local random, sqrt, log, clock = math.random, math.sqrt, math.log, os.clock
local place = Board.place

local AI = {}

AI.LEVELS = {
    easy   = { playouts = 60,   max_time = 1.0 },
    medium = { playouts = 500,  max_time = 2.0 },
    hard   = { playouts = 6000, max_time = 2.5 },
}
AI.time_scale = 1

-- Measured 2026-11-30 on side 6 at Kobo speed (time_scale 1/25): Medium
-- beats Easy 10/10, Hard beats Medium 8/10 (with Medium at 1500 playouts,
-- Hard won only 6/10 even at full Mac speed). Hard's moves take about
-- 2.5 s there, its time cap.

local RAVE_K  = 300
local EXPLORE = 0.25
local EXPAND  = 4

local function newNode(to_move)
    return { to_move = to_move, n = 0, N = {}, W = {}, AN = {}, AW = {}, children = {} }
end

local function select(node, cells, count)
    local best, best_v
    local logn = log(node.n + 1)
    for c = 1, count do
        if cells[c] == EMPTY then
            local n, an = node.N[c] or 0, node.AN[c] or 0
            local v
            if n == 0 and an == 0 then
                v = 1.0 + random() * 1e-3
            else
                local q  = n > 0 and ((node.W[c] or 0) / n) or 0
                local aq = an > 0 and ((node.AW[c] or 0) / an) or q
                local beta = sqrt(RAVE_K / (3 * n + RAVE_K))
                v = (1 - beta) * q + beta * aq + EXPLORE * sqrt(logn / (n + 1))
            end
            if not best_v or v > best_v then best, best_v = c, v end
        end
    end
    return best
end

local function copyGroups(S0, S, count)
    local p0, c0, s0 = S0.parent, S0.cmask, S0.smask
    local p, c, s = S.parent, S.cmask, S.smask
    for i = 1, count do p[i], c[i], s[i] = p0[i], c0[i], s0[i] end
end

-- A cell where `player` wins at once in (cells, S0), or nil.
local function winningCell(cells0, g, S0, player)
    local cells, S = {}, { parent = {}, cmask = {}, smask = {} }
    for c = 1, g.count do
        if cells0[c] == EMPTY then
            for i = 1, g.count do cells[i] = cells0[i] end
            copyGroups(S0, S, g.count)
            if place(cells, g, S, c, player) then return c end
        end
    end
    return nil
end
AI.winningCell = winningCell

-- MCTS from (cells0, S0, to_move). Returns the chosen cell and the
-- playouts run.
function AI.mcts(cells0, S0, n, to_move, cfg)
    local g = Board.geometry(n)
    local count = g.count
    local root = newNode(to_move)
    local deadline = clock() + (cfg.max_time or 2) * AI.time_scale
    local iter = 0
    local cells, path, order, empties = {}, {}, {}, {}
    local S = { parent = {}, cmask = {}, smask = {} }
    while iter < (cfg.playouts or 1500) do
        if iter % 32 == 0 and iter > 0 and clock() > deadline then break end
        iter = iter + 1
        for i = 1, count do cells[i] = cells0[i] end
        copyGroups(S0, S, count)
        local node = root
        local depth = 0
        for i = #order, 1, -1 do order[i] = nil end
        local winner
        local to_play = node.to_move
        -- Selection / expansion.
        while true do
            local m = select(node, cells, count)
            if not m then break end
            depth = depth + 1
            path[depth] = node
            order[#order + 1] = m
            if place(cells, g, S, m, node.to_move) then winner = node.to_move; break end
            to_play = 3 - node.to_move
            local child = node.children[m]
            if not child then
                if (node.N[m] or 0) + 1 >= EXPAND then node.children[m] = newNode(to_play) end
                break
            end
            node = child
        end
        for i = #path, depth + 1, -1 do path[i] = nil end
        -- Playout until a win or a full board.
        if not winner then
            local k = 0
            for i = 1, count do
                if cells[i] == EMPTY then k = k + 1; empties[k] = i end
            end
            for i = #empties, k + 1, -1 do empties[i] = nil end
            local p = to_play
            for t = k, 1, -1 do
                local j = random(t)
                empties[t], empties[j] = empties[j], empties[t]
                local c = empties[t]
                order[#order + 1] = c
                if place(cells, g, S, c, p) then winner = p; break end
                p = 3 - p
            end
        end
        -- Back-up (a draw counts half).
        for d = 1, depth do
            local nd = path[d]
            local p = nd.to_move
            local mv = order[d]
            local win = (winner == p) and 1 or (winner == nil and 0.5 or 0)
            nd.n = nd.n + 1
            nd.N[mv] = (nd.N[mv] or 0) + 1
            nd.W[mv] = (nd.W[mv] or 0) + win
            for j = d, #order do
                local c = order[j]
                if cells[c] == p then
                    nd.AN[c] = (nd.AN[c] or 0) + 1
                    nd.AW[c] = (nd.AW[c] or 0) + win
                end
            end
        end
    end
    local best, best_n, best_a = nil, -1, -1
    for c = 1, count do
        if cells0[c] == EMPTY then
            local nn = root.N[c] or 0
            local a = (root.AN[c] or 0) > 0 and (root.AW[c] or 0) / root.AN[c] or 0
            if nn > best_n or (nn == best_n and a > best_a) then best, best_n, best_a = c, nn, a end
        end
    end
    return best, iter
end

-- The cell to play for the side to move.
function AI.chooseMove(board, level)
    local cfg = type(level) == "table" and level or AI.LEVELS[level] or AI.LEVELS.medium
    local g = Board.geometry(board.n)
    local me = board.turn
    local S0 = board.groups
    local win = winningCell(board.cells, g, S0, me)
    if win then return win end
    local block = winningCell(board.cells, g, S0, 3 - me)
    if block then return block end
    -- The first move: next to the centre, without searching.
    if #board.history == 0 then
        return g.id[1 * 100 + 0]
    end
    return (AI.mcts(board.cells, S0, board.n, me, cfg))
end

return AI
