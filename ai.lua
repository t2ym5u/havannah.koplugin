-- ---------------------------------------------------------------------------
-- HavannahAI — computer opponent for Havannah.
--
-- The method of ygame's AI (and hex's before it): Monte Carlo tree search
-- with RAVE (all-moves-as-first) statistics. A playout fills the empty
-- cells at random, alternating colours, and stops at the first ring,
-- bridge or fork (board.lua's incremental test); a full board with none is
-- half a win for each side.
--
-- The search itself is hex's (ported 2026-12-09): each node keeps dense
-- arrays over its legal moves instead of tables indexed by cell, RAVE is
-- weighted by hex's schedule with a prior, and Hard keeps the subtree of
-- the moves actually played for its next search.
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
local INF = math.huge
local random, sqrt, log, clock = math.random, math.sqrt, math.log, os.clock
local find = Board.find

-- Bitwise or of two 6-bit masks: LuaJIT's bit library, else a table.
local bor
do
    local ok, bit = pcall(require, "bit")
    if ok and type(bit) == "table" and bit.bor then
        bor = bit.bor
    else
        local OR = {}
        for a = 0, 63 do
            for b = 0, 63 do
                local r, k, x, y = 0, 1, a, b
                while x > 0 or y > 0 do
                    if x % 2 == 1 or y % 2 == 1 then r = r + k end
                    x, y, k = math.floor(x / 2), math.floor(y / 2), k * 2
                end
                OR[a * 64 + b] = r
            end
        end
        bor = function(a, b) return OR[a * 64 + b] end
    end
end

local POP = {}
for v = 0, 63 do
    local k, x = 0, v
    while x > 0 do k = k + x % 2; x = math.floor(x / 2) end
    POP[v] = k
end

-- board.lua's Board.place, step for step, on scratch arrays instead of the
-- four tables it makes per stone: playouts place a stone per step, and
-- those allocations were most of their time. Same arguments, same result
-- ("ring", "bridge", "fork" or nil), same S afterwards (a spec checks it).
local own, arc_root, gap_has = {}, {}, {}

-- Would `player`'s stone on the cell whose neighbours are `nb` close a
-- ring? Read before the stone joins its groups.
local function closesRing(cells, nb, parent, player)
    local start = 0
    for d = 1, 6 do
        local j = nb[d]
        local o = (j and cells[j] == player) and true or false
        own[d] = o
        if start == 0 and not o then start = d end
    end
    local ring = false
    if start ~= 0 then
        local arcs, cur, cell_in_gap = 0, 0, false
        for k = 1, 6 do
            local d = (start + k - 1) % 6 + 1
            if own[d] then
                if cur == 0 then
                    arcs = arcs + 1
                    cur = arcs
                    arc_root[cur] = find(parent, nb[d])
                    gap_has[cur] = cell_in_gap      -- the gap before this arc
                    cell_in_gap = false
                end
            else
                cur = 0
                if nb[d] then cell_in_gap = true end
            end
        end
        if arcs >= 2 then
            gap_has[1] = gap_has[1] or cell_in_gap
            for a = 1, arcs do
                for b = a + 1, arcs do
                    if arc_root[a] == arc_root[b] then
                        for k = a + 1, b do if gap_has[k] then ring = true end end
                        for k = b + 1, arcs + a do
                            if gap_has[(k - 1) % arcs + 1] then ring = true end
                        end
                    end
                end
            end
        end
    end
    return ring
end

local function place(cells, g, S, i, player)
    local parent, cmask, smask = S.parent, S.cmask, S.smask
    local nb = g.nb[i]
    -- Ring test first, on the groups as they were.
    local ring = closesRing(cells, nb, parent, player)
    cells[i] = player
    parent[i] = i
    local cm, sm = g.corner[i], g.side[i]
    for d = 1, 6 do
        local j = nb[d]
        if j and cells[j] == player then
            local rj = find(parent, j)
            if rj ~= i then
                parent[rj] = i
                cm = bor(cm, cmask[rj])
                sm = bor(sm, smask[rj])
            end
        end
    end
    cmask[i], smask[i] = cm, sm
    if ring then return "ring" end
    if POP[cm] >= 2 then return "bridge" end
    if POP[sm] >= 3 then return "fork" end
    return nil
end

-- Would `player` win with a stone on empty cell i? Like place, without
-- placing it: only find's path compression writes to S.
local function wouldWin(cells, g, S, i, player)
    local parent, cmask, smask = S.parent, S.cmask, S.smask
    local nb = g.nb[i]
    if closesRing(cells, nb, parent, player) then return true end
    local cm, sm = g.corner[i], g.side[i]
    for d = 1, 6 do
        local j = nb[d]
        if j and cells[j] == player then
            local r = find(parent, j)
            cm = bor(cm, cmask[r])
            sm = bor(sm, smask[r])
        end
    end
    return POP[cm] >= 2 or POP[sm] >= 3
end

local AI = {}
AI._place = place

--   explore  overrides EXPLORE below. hex's 0.05 pays at Hard's budget
--            but made Medium weaker than before the port (91-119 against
--            the old Medium); with these, Easy and Medium play as before
--            (measured 2026-12-09 on side 6: 207-213 and 220-200), only
--            faster.
--   reuse    keep the search tree between moves: the subtree under the
--            moves played since (ours, then the opponent's reply) still
--            holds its playouts, so the next search starts with them. Hard
--            only.
AI.LEVELS = {
    easy   = { playouts = 60,   max_time = 1.0, explore = 0.25 },
    medium = { playouts = 500,  max_time = 2.0, explore = 0.4 },
    hard   = { playouts = 6000, max_time = 2.5, reuse = true },
}
AI.time_scale = 1

-- Measured 2026-11-30 on side 6 at Kobo speed (time_scale 1/25): Medium
-- beats Easy 10/10, Hard beats Medium 8/10 (with Medium at 1500 playouts,
-- Hard won only 6/10 even at full Mac speed). Hard's moves take about
-- 2.5 s there, its time cap.

-- hex's tuning: RAVE weighs as much as a move's own stats at RAVE_K
-- visits; a move gets a node of its own once tried EXPAND_AT times.
local RAVE_K    = 600
local EXPLORE   = 0.05
local EXPAND_AT = 3
-- The tree stops growing once its nodes hold MAX_ENTRIES moves in all
-- (five numbers each): about 8 MB of Lua heap, kept between Hard's moves.
local MAX_ENTRIES = 150000
-- The clock is read every CHECK_EVERY playouts.
local CHECK_EVERY = 32

local ok_tnew, tnew = pcall(require, "table.new")
if not ok_tnew then tnew = function() return {} end end

local function newNode(cells, count, to_move)
    local m = 0
    for i = 1, count do
        if cells[i] == EMPTY then m = m + 1 end
    end
    local moves = tnew(m, 0)
    local N, W, AN, AW = tnew(m, 0), tnew(m, 0), tnew(m, 0), tnew(m, 0)
    m = 0
    for i = 1, count do
        if cells[i] == EMPTY then
            m = m + 1
            moves[m], N[m], W[m], AN[m], AW[m] = i, 0, 0, 0, 0
        end
    end
    return { moves = moves, N = N, W = W, AN = AN, AW = AW, kids = {},
             total = 0, to_move = to_move }
end

-- hex's selection: real and RAVE values both start from a 0.5 prior, and
-- RAVE's weight fades as the move's own visits grow.
local function selectMove(node, rave_k, explore)
    local N, W, AN, AW = node.N, node.W, node.AN, node.AW
    local logt = log(node.total + 1)
    local best, best_v = 1, -INF
    for k = 1, #node.moves do
        local nk, an = N[k], AN[k]
        local q  = (W[k] + 0.5) / (nk + 1)
        local qa = (AW[k] + 0.5) / (an + 1)
        local beta = an / (an + nk + an * nk / rave_k + 1)
        local v = (1 - beta) * q + beta * qa + explore * sqrt(logt / (nk + 1))
        if v > best_v then best, best_v = k, v end
    end
    return best
end

-- Copies the groups S0 into S. The board's arrays have no entry for an
-- empty cell; S gets one (never read before a stone is placed there), so
-- its arrays stay dense: holes made them hash tables, and slower.
local function copyGroups(S0, S, count)
    local p0, c0, s0 = S0.parent, S0.cmask, S0.smask
    local p, c, s = S.parent, S.cmask, S.smask
    for i = 1, count do p[i], c[i], s[i] = p0[i] or i, c0[i] or 0, s0[i] or 0 end
end

-- A cell where `player` wins at once in (cells, S0), or nil.
local function winningCell(cells, g, S0, player)
    local S = { parent = {}, cmask = {}, smask = {} }
    copyGroups(S0, S, g.count)
    for c = 1, g.count do
        if cells[c] == EMPTY and wouldWin(cells, g, S, c, player) then return c end
    end
    return nil
end
AI.winningCell = winningCell

-- The tree of the last search with reuse on, and the position at its root.
local last_tree = nil
-- For the specs only.
AI._lastTree = function() return last_tree end

-- The node of the last tree for the position cells0 (to_move to play), or
-- nil. Only stones added since are allowed: an undo or a new game changes
-- or empties a cell, and the old tree no longer applies.
local function reusableNode(cells0, count, to_move)
    local lt = last_tree
    if not lt or lt.count ~= count then return nil end
    local added, left = {}, 0
    for i = 1, count do
        local was, now = lt.cells[i], cells0[i]
        if was ~= now then
            if was ~= EMPTY then return nil end
            added[i] = now
            left = left + 1
        end
    end
    local node = lt.root
    while left > 0 do
        local nxt = nil
        for k = 1, #node.moves do
            local c = node.moves[k]
            if added[c] == node.to_move then
                nxt = node.kids[k]
                added[c], left = nil, left - 1
                break
            end
        end
        if not nxt then return nil end
        node = nxt
    end
    if node.to_move ~= to_move then return nil end
    return node
end

-- The moves held by the nodes of the tree under `node`.
local function treeEntries(node)
    local total = #node.moves
    for _, kid in pairs(node.kids) do total = total + treeEntries(kid) end
    return total
end

-- MCTS from (cells0, S0, to_move). Returns the chosen cell and the
-- playouts run.
function AI.mcts(cells0, S0, n, to_move, cfg)
    local g = Board.geometry(n)
    local count = g.count
    local budget   = cfg.playouts or 1500
    local deadline = clock() + (cfg.max_time or 2) * AI.time_scale
    local rave_k   = cfg.rave_k or RAVE_K
    local explore  = cfg.explore or EXPLORE

    local root = cfg.reuse and reusableNode(cells0, count, to_move) or nil
    local entries = root and treeEntries(root) or 0
    root = root or newNode(cells0, count, to_move)
    local max_entries = cfg.max_entries or MAX_ENTRIES
    local expand_at = cfg.expand_at or EXPAND_AT
    if cfg.reuse then
        local snap = {}
        for i = 1, count do snap[i] = cells0[i] end
        last_tree = { count = count, cells = snap, root = root }
    else
        last_tree = nil
    end
    if #root.moves == 0 then return nil, 0 end
    if #root.moves == 1 then return root.moves[1], 0 end

    local cells, empt = {}, {}
    local S = { parent = {}, cmask = {}, smask = {} }
    local path_nodes, path_k = {}, {}
    local iter = 0
    while iter < budget do
        iter = iter + 1
        if iter % CHECK_EVERY == 0 and clock() > deadline then break end

        for i = 1, count do cells[i] = cells0[i] end
        copyGroups(S0, S, count)
        -- Descend. A node is never made below a winning move, so the
        -- descent stops at the first win.
        local node, depth = root, 0
        local mover = to_move
        local winner = nil
        while true do
            local k = selectMove(node, rave_k, explore)
            depth = depth + 1
            path_nodes[depth], path_k[depth] = node, k
            if place(cells, g, S, node.moves[k], mover) then winner = mover; break end
            mover = 3 - mover
            local kid = node.kids[k]
            if not kid then
                if node.N[k] + 1 >= expand_at and #node.moves > 1
                   and entries < max_entries then
                    kid = newNode(cells, count, mover)
                    node.kids[k] = kid
                    entries = entries + #kid.moves
                end
                break
            end
            node = kid
        end
        -- Play out until a win or a full board (a draw).
        if not winner then
            local m = 0
            for i = 1, count do
                if cells[i] == EMPTY then m = m + 1; empt[m] = i end
            end
            for t = m, 1, -1 do
                local j = random(t)
                local c = empt[j]
                empt[j] = empt[t]
                empt[t] = c
                if place(cells, g, S, c, mover) then winner = mover; break end
                mover = 3 - mover
            end
        end
        -- Back up real and all-moves-as-first statistics: every move of the
        -- node that its side ended up owning. A draw counts half.
        for d = 1, depth do
            local nd, k = path_nodes[d], path_k[d]
            local me = nd.to_move
            local win = (winner == me) and 1 or (winner == nil and 0.5 or 0)
            nd.total = nd.total + 1
            nd.N[k] = nd.N[k] + 1
            nd.W[k] = nd.W[k] + win
            local moves, AN, AW = nd.moves, nd.AN, nd.AW
            for j = 1, #moves do
                if cells[moves[j]] == me then
                    AN[j] = AN[j] + 1
                    AW[j] = AW[j] + win
                end
            end
        end
    end

    -- Most visited move; RAVE value breaks ties (it matters on tiny budgets).
    local best, bn, bq = nil, -1, -1
    for k = 1, #root.moves do
        local nk = root.N[k]
        local qa = (root.AW[k] + 0.5) / (root.AN[k] + 1)
        if nk > bn or (nk == bn and qa > bq) then
            best, bn, bq = root.moves[k], nk, qa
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

-- The tree kept between Hard's moves (several MB on a large board) is only
-- worth keeping while the game is open: the screen drops it when it closes,
-- or it would stay in memory, the module staying loaded, until the next game.
function AI.releaseTree()
    last_tree = nil
end

return AI
