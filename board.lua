-- ---------------------------------------------------------------------------
-- HavannahBoard — rules of Havannah on a hexagon of side n.
--
-- Cells are the hexagons of a hexagonal board, in axial coordinates (q, r)
-- with |q|, |r| and |q + r| at most m = n - 1, kept in one flat array (the
-- AI copies positions thousands of times a second), row by row (r), then
-- left to right (q). Each cell touches up to six others; the neighbour list
-- keeps the six directions in turn round the cell (false off the board),
-- which the ring test needs.
--
-- Black (1) and White (2) take turns placing a stone; Black starts. A
-- player wins at once with one of three shapes made of their stones:
--   ring    a loop of stones round at least one cell (of any colour, or
--           empty);
--   bridge  a group touching two of the six corners;
--   fork    a group touching three of the six sides (corner cells belong
--           to no side).
-- A full board with no winner is a draw (rare).
--
-- Groups are kept in a union-find with, per group, the corners and sides it
-- touches as bit masks, so bridge and fork are tested as a stone joins its
-- neighbours. A ring can only be closed by the stone just played, and is
-- seen locally: round that stone, the player's neighbours make up "arcs"
-- (runs of own stones in the circular order); when two different arcs
-- already belong to one group, the new stone closes a loop through it, and
-- the loop encloses a cell as soon as one of the two gaps between those arcs
-- holds a cell of the board (not one of the player's stones): the two gaps
-- lie on opposite sides of the loop, and the side reaching off the board is
-- the outside. The specs check this against a flood fill.
-- ---------------------------------------------------------------------------

local EMPTY, BLACK, WHITE = 0, 1, 2

local SIZES = { 5, 6, 8 }
local DEFAULT_N = 6

-- The six directions, in turn round a cell.
local DIRS = { { 1, 0 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { 0, -1 }, { 1, -1 } }

local Board = {}
Board.__index = Board

local band, bor = nil, nil
do
    local ok, bit = pcall(require, "bit")
    if ok then band, bor = bit.band, bit.bor end
end
-- Plain-Lua fallback (masks stay below 64).
if not band then
    band = function(a, b)
        local r, k = 0, 1
        while a > 0 and b > 0 do
            if a % 2 == 1 and b % 2 == 1 then r = r + k end
            a, b, k = math.floor(a / 2), math.floor(b / 2), k * 2
        end
        return r
    end
    bor = function(a, b)
        local r, k = 0, 1
        while a > 0 or b > 0 do
            if a % 2 == 1 or b % 2 == 1 then r = r + k end
            a, b, k = math.floor(a / 2), math.floor(b / 2), k * 2
        end
        return r
    end
end

local POP = {}
for v = 0, 63 do
    local k, x = 0, v
    while x > 0 do k = k + x % 2; x = math.floor(x / 2) end
    POP[v] = k
end

-- Per size: coordinates, circular neighbour lists, corner and side bits.
local geo_cache = {}
local function geometry(n)
    local g = geo_cache[n]
    if g then return g end
    local m = n - 1
    local qr, id = {}, {}
    for r = -m, m do
        for q = -m, m do
            if math.abs(q + r) <= m then
                qr[#qr + 1] = { q, r }
                id[q * 100 + r] = #qr
            end
        end
    end
    local count = #qr
    local ring_nb, corner, side = {}, {}, {}
    local corner_ids = {}
    for i, p in ipairs(qr) do
        local q, r = p[1], p[2]
        local list = {}
        for d, v in ipairs(DIRS) do list[d] = id[(q + v[1]) * 100 + (r + v[2])] or false end
        ring_nb[i] = list
        local s = -q - r
        local onq, onr, ons = math.abs(q) == m, math.abs(r) == m, math.abs(s) == m
        local k = (onq and 1 or 0) + (onr and 1 or 0) + (ons and 1 or 0)
        corner[i], side[i] = 0, 0
        if k >= 2 then
            corner_ids[#corner_ids + 1] = i
            corner[i] = 2 ^ (#corner_ids - 1)
        elseif k == 1 then
            local which
            if onq then which = q > 0 and 0 or 1
            elseif onr then which = r > 0 and 2 or 3
            else which = s > 0 and 4 or 5 end
            side[i] = 2 ^ which
        end
    end
    g = { n = n, m = m, count = count, qr = qr, id = id, nb = ring_nb,
          corner = corner, side = side, corners = corner_ids }
    geo_cache[n] = g
    return g
end
Board.geometry = geometry

-- ---------------------------------------------------------------------------
-- Groups: a union-find over the cells, with each root's corner and side
-- masks. `S` is { parent = {}, cmask = {}, smask = {} }.
-- ---------------------------------------------------------------------------

local function find(parent, i)
    while parent[i] ~= i do
        parent[i] = parent[parent[i]]
        i = parent[i]
    end
    return i
end
Board.find = find

-- Places `player` on cell i of `cells` and updates S. Returns the win kind
-- ("ring", "bridge", "fork") or nil.
local function place(cells, g, S, i, player)
    local parent, cmask, smask = S.parent, S.cmask, S.smask
    local nb = g.nb[i]
    -- Ring test first, on the groups as they were.
    local own = {}
    for d = 1, 6 do
        local j = nb[d]
        own[d] = j and cells[j] == player or false
    end
    local arcs, arc_of = 0, {}
    -- Start just after a non-own position so arcs are not split at d = 1.
    local start
    for d = 1, 6 do
        if not own[d] then start = d; break end
    end
    local ring = false
    if start then
        local arc_root, gap_has_cell = {}, {}
        local cur, cell_in_gap = nil, false
        for k = 1, 6 do
            local d = (start + k - 1) % 6 + 1
            if own[d] then
                if not cur then
                    arcs = arcs + 1
                    cur = arcs
                    arc_root[cur] = find(parent, nb[d])
                    gap_has_cell[cur] = cell_in_gap      -- the gap before this arc
                    cell_in_gap = false
                end
            else
                cur = nil
                if nb[d] then cell_in_gap = true end
            end
        end
        -- The gap after the last arc runs into the one before the first.
        if arcs >= 2 then
            gap_has_cell[1] = gap_has_cell[1] or cell_in_gap
            -- gaps[a] = the gap just before arc a (circularly).
            for a = 1, arcs do
                for b = a + 1, arcs do
                    if arc_root[a] == arc_root[b] then
                        -- The gaps between arcs a and b, going each way.
                        local one, other = false, false
                        for k = a + 1, b do if gap_has_cell[k] then one = true end end
                        for k = b + 1, arcs + a do
                            local kk = (k - 1) % arcs + 1
                            if gap_has_cell[kk] then other = true end
                        end
                        if one or other then ring = true end
                    end
                end
            end
        end
    end
    cells[i] = player
    parent[i] = i
    cmask[i], smask[i] = g.corner[i], g.side[i]
    local root = i
    for d = 1, 6 do
        local j = nb[d]
        if j and cells[j] == player then
            local rj = find(parent, j)
            if rj ~= root then
                parent[rj] = root
                cmask[root] = bor(cmask[root], cmask[rj])
                smask[root] = bor(smask[root], smask[rj])
            end
        end
    end
    if ring then return "ring" end
    if POP[cmask[root]] >= 2 then return "bridge" end
    if POP[smask[root]] >= 3 then return "fork" end
    return nil
end
Board.place = place

-- Groups of a position, from scratch.
local function groupsOf(cells, g)
    local S = { parent = {}, cmask = {}, smask = {} }
    local tmp = {}
    for i = 1, g.count do tmp[i] = EMPTY end
    for i = 1, g.count do
        if cells[i] ~= EMPTY then place(tmp, g, S, i, cells[i]) end
    end
    return S
end
Board.groupsOf = groupsOf

-- ---------------------------------------------------------------------------
-- The game
-- ---------------------------------------------------------------------------

function Board:new(opts)
    opts = opts or {}
    local n = opts.n or DEFAULT_N
    local ok = false
    for _, s in ipairs(SIZES) do if s == n then ok = true end end
    if not ok then n = DEFAULT_N end
    local g = geometry(n)
    local b = setmetatable({
        n        = n,
        cells    = {},
        turn     = BLACK,
        status   = "playing",   -- "playing", "won", "draw"
        winner   = nil,
        win_kind = nil,          -- "ring", "bridge" or "fork"
        chain    = nil,          -- set of the winning group's cells
        history  = {},
        groups   = { parent = {}, cmask = {}, smask = {} },
    }, self)
    for i = 1, g.count do b.cells[i] = EMPTY end
    return b
end

function Board:count()
    return geometry(self.n).count
end

function Board:_markWin(p, kind, i)
    local g = geometry(self.n)
    self.status, self.winner, self.win_kind = "won", p, kind
    self.chain = {}
    local root = find(self.groups.parent, i)
    for k = 1, g.count do
        if self.cells[k] == p and find(self.groups.parent, k) == root then self.chain[k] = true end
    end
end

-- Plays at cell index i. Returns "placed", "won", "draw", "occupied",
-- "invalid" or "over".
function Board:playIndex(i)
    if self.status ~= "playing" then return "over" end
    if type(i) ~= "number" or i < 1 or i > self:count() then return "invalid" end
    if self.cells[i] ~= EMPTY then return "occupied" end
    local p = self.turn
    local g = geometry(self.n)
    local kind = place(self.cells, g, self.groups, i, p)
    self.history[#self.history + 1] = i
    if kind then
        self:_markWin(p, kind, i)
        return "won"
    end
    if #self.history == g.count then
        self.status = "draw"
        return "draw"
    end
    self.turn = 3 - p
    return "placed"
end

-- Replays the history from an empty board (undo and load).
function Board:_replay(history)
    local b = Board:new{ n = self.n }
    for _, i in ipairs(history) do b:playIndex(i) end
    for k, v in pairs(b) do self[k] = v end
end

function Board:undo()
    if #self.history == 0 then return false end
    local h = {}
    for k = 1, #self.history - 1 do h[k] = self.history[k] end
    self:_replay(h)
    return true
end

function Board:lastCell()
    return self.history[#self.history]
end

function Board:isChainCell(i)
    return self.chain ~= nil and self.chain[i] == true
end

function Board:serialize()
    return { n = self.n, history = table.concat(self.history, ",") }
end

function Board:load(data)
    if type(data) ~= "table" or type(data.history) ~= "string" then return false end
    local b = Board:new{ n = data.n }
    local h = {}
    for v in data.history:gmatch("[^,]+") do
        local i = tonumber(v)
        if not i or i < 1 or i > b:count() then return false end
        h[#h + 1] = i
    end
    self.n = b.n
    self:_replay(h)
    setmetatable(self, Board)
    return #self.history == #h
end

Board.EMPTY, Board.BLACK, Board.WHITE = EMPTY, BLACK, WHITE
Board.SIZES, Board.DEFAULT_N, Board.DIRS = SIZES, DEFAULT_N, DIRS
Board.POP = POP

return Board
