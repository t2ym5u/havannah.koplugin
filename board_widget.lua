local Blitbuffer     = require("ffi/blitbuffer")
local Geom           = require("ui/geometry")
local GestureRange   = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager      = require("ui/uimanager")

local HexGrid = require("hex_grid")

local _dir = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
local Board = (package.loaded[_dir .. "board"]) or dofile(_dir .. "board.lua")

local C_BG     = Blitbuffer.COLOR_WHITE
local C_LINE   = Blitbuffer.COLOR_GRAY_9
local C_INK    = Blitbuffer.COLOR_BLACK
local C_CORNER = Blitbuffer.COLOR_GRAY_D
local C_SUGGEST = Blitbuffer.COLOR_GRAY_9   -- cell of the suggested move
local C_CHAIN  = Blitbuffer.COLOR_GRAY_B

-- ---------------------------------------------------------------------------
-- HavannahBoardWidget — a hexagon of pointy-top hexagons. The board's outline
-- is drawn thick (its sides count for forks), the six corner cells are
-- lightly shaded (they count for bridges, and for no side). Black stones are
-- filled discs, White's white discs with a thick ring; the winning group is
-- shaded, the last stone carries a dot.
-- ---------------------------------------------------------------------------

local Widget = InputContainer:extend{
    suggestion   = nil,  -- { cell } marked by "Suggest a move", not played
    board        = nil,
    onCellAction = nil,   -- callback(i)
    max_width    = 300,
    max_height   = 300,
}

local SQ3 = math.sqrt(3)

function Widget:init()
    local n = self.board.n
    local cols = 2 * n - 1
    local s = math.min(self.max_width / (SQ3 * cols + 0.4), self.max_height / (2 + 1.5 * (cols - 1) + 0.4))
    s = math.max(6, math.floor(s))
    self.s, self.hw = s, s * SQ3 / 2
    self.pad = math.max(3, math.floor(s * 0.2))
    local w = math.ceil(SQ3 * s * cols) + 2 * self.pad
    local h = math.ceil(s * (2 + 1.5 * (cols - 1))) + 2 * self.pad
    self.dimen = Geom:new{ w = w, h = h }
    self.paint_rect = Geom:new{ x = 0, y = 0, w = w, h = h }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = function() return self.paint_rect end } },
    }
end

function Widget:getSize()
    return self.dimen
end

-- Centre of cell i, widget-relative.
function Widget:center(i)
    local g = Board.geometry(self.board.n)
    local q, r = g.qr[i][1], g.qr[i][2]
    local m = g.m
    return self.pad + self.hw * (2 * (q + m) + (r + m) - m + 1),
           self.pad + self.s + (r + m) * 1.5 * self.s
end

function Widget:cellAt(lx, ly)
    local g = Board.geometry(self.board.n)
    for i = 1, g.count do
        local cx, cy = self:center(i)
        if HexGrid.inside(lx, ly, cx, cy, self.s) then return i end
    end
    return nil
end

function Widget:onTap(_, ges)
    if not (ges and ges.pos) then return false end
    local i = self:cellAt(ges.pos.x - self.paint_rect.x, ges.pos.y - self.paint_rect.y)
    if i and self.onCellAction then self.onCellAction(i) end
    return true
end

function Widget:refresh(parent)
    UIManager:setDirty(parent or self, function()
        local p = self.paint_rect
        return "ui", Geom:new{ x = p.x, y = p.y, w = p.w, h = p.h }
    end)
end

function Widget:paintTo(bb, x, y)
    self.paint_rect = Geom:new{ x = x, y = y, w = self.dimen.w, h = self.dimen.h }
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, C_BG)
    local board, s = self.board, self.s
    local g = Board.geometry(board.n)
    -- Display setting: thick grid lines (game_display.lua, loaded by the screen).
    local lineWidth = require("game_display").lineWidth
    local lw = lineWidth(math.max(1, math.floor(s * 0.05)))
    local thick = lineWidth(math.max(3, math.floor(s * 0.16)))
    for i = 1, g.count do
        local cx, cy = self:center(i)
        local fill = board:isChainCell(i) and C_CHAIN
            or (self.suggestion and self.suggestion.cell == i and C_SUGGEST)
            or (g.corner[i] ~= 0 and C_CORNER or C_BG)
        HexGrid.paintCell(bb, x + cx, y + cy, s, fill, C_LINE, lw)
    end
    for i = 1, g.count do
        local cx, cy = self:center(i)
        for d = 1, 6 do
            if not g.nb[i][d] then HexGrid.paintEdge(bb, x + cx, y + cy, s, d, thick, C_INK) end
        end
    end
    local rad = math.floor(self.hw * 0.74)
    local ring = math.max(2, math.floor(rad * 0.22))
    local last = board:lastCell()
    for i = 1, g.count do
        local v = board.cells[i]
        if v ~= Board.EMPTY then
            local cx, cy = self:center(i)
            local px, py = math.floor(x + cx + 0.5), math.floor(y + cy + 0.5)
            if v == Board.BLACK then
                bb:paintCircle(px, py, rad, C_INK)
            else
                bb:paintCircle(px, py, rad, C_BG)
                bb:paintCircle(px, py, rad, C_INK, ring)
            end
            if i == last then
                bb:paintCircle(px, py, math.max(2, math.floor(rad * 0.25)), v == Board.BLACK and C_BG or C_INK)
            end
        elseif self.suggestion and self.suggestion.cell == i then
            -- Suggested move: a grey cell with a small target ring
            -- (a full-size ring would read as a White stone).
            local cx, cy = self:center(i)
            local px, py = math.floor(x + cx + 0.5), math.floor(y + cy + 0.5)
            bb:paintCircle(px, py, math.floor(rad * 0.45), C_INK, math.max(2, math.floor(ring * 0.6)))
        end
    end
end

return Widget
