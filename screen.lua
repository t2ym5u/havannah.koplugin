-- ---------------------------------------------------------------------------
-- HavannahScreen — full-screen UI for Havannah, sides 5 / 6 / 8
-- ---------------------------------------------------------------------------

local _dir = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
local function lrequire(name)
    local key = _dir .. name
    if not package.loaded[key] then
        package.loaded[key] = assert(loadfile(_dir .. name .. ".lua"))()
    end
    return package.loaded[key]
end

local FrameContainer  = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local Size            = require("ui/size")
local UIManager       = require("ui/uimanager")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")
local _               = require("i18n")
local T               = require("ffi/util").template

local BoardZoom   = require("board_zoom")
local MenuHelper  = require("menu_helper")
local ScreenBase  = require("screen_base")

local HavannahBoard       = lrequire("board")
local HavannahAI          = lrequire("ai")
local HavannahBoardWidget = lrequire("board_widget")

local GAME_RULES_EN = _([[
Havannah — Rules

Two players take turns placing one stone on any empty cell of the hexagon. Black moves first.

Win with one of three shapes made of your stones touching each other:
• Ring: a loop round at least one cell (whatever is in it).
• Bridge: a group joining two of the six corners (shaded cells).
• Fork: a group touching three of the six sides. Corner cells belong to no side.

A full board with no winner is a draw (rare).

Moving first is an advantage: against the computer, you can choose to play White (menu: Play as).]])

local GAME_RULES_FR = [[
Havannah — Règles

Les deux joueurs posent à tour de rôle une pierre sur une case vide de l'hexagone. Les Noirs commencent.

Gagnez avec l'une de ces trois figures, faites de pierres qui se touchent :
• Anneau : une boucle autour d'au moins une case (quel qu'en soit le contenu).
• Pont : un groupe qui relie deux des six coins (cases grisées).
• Fourche : un groupe qui touche trois des six côtés. Les cases d'angle n'appartiennent à aucun côté.

Un plateau rempli sans vainqueur fait match nul (c'est rare).

Jouer en premier est un avantage : contre l'ordinateur, vous pouvez choisir les Blancs (menu : Jouez avec).
]]

local HavannahScreen = ScreenBase:extend{}

-- Closing the game drops the AI's search tree (ai.lua, releaseTree).
function HavannahScreen:onCloseWidget()
    if HavannahAI.releaseTree then HavannahAI.releaseTree() end
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function HavannahScreen:init()
    local state = self.plugin:loadState()
    self.board  = HavannahBoard:new()
    if not self.board:load(state) then
        self.board = HavannahBoard:new{ n = self.plugin:getSetting("size", HavannahBoard.DEFAULT_N) }
    end
    ScreenBase.init(self)
    if self:_isAITurn() then
        self:schedule(0.1, function() self:triggerAI() end)
    end
end

function HavannahScreen:isRoundOver()
    return self.board.status ~= "playing"
end

function HavannahScreen:serializeState()
    return self.board:serialize()
end

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------

function HavannahScreen:buildLayout()
    local is_landscape = self:isLandscape()

    local title_bar = self:buildTitleBar(_("Havannah"), function()
        local items = {
            { text = _("New game"),                callback = function() self:onNewGame() end },
            { text = T(_("Size: %1"), self:_sizeLabel(self.plugin:getSetting("size", HavannahBoard.DEFAULT_N))),
              callback = function() self:openSizeMenu() end },
            { text = self:_diffLabel(),            callback = function() self:openDifficultyMenu() end },
            { text = self:_playersLabel(),         callback = function() self:openPlayersMenu() end },
        }
        -- Only on the human's turn against the AI, right after "New game".
        if self:canSuggest() then
            table.insert(items, 2, { text = _("Suggest a move"), callback = function() self:onSuggest() end })
        end
        if self.plugin:getSetting("players", 1) == 1 then
            items[#items + 1] = { text = self:_playAsLabel(), callback = function() self:openPlayAsMenu() end }
        end
        items[#items + 1] = self:makeRulesButtonConfig(GAME_RULES_EN, GAME_RULES_FR)
        return items
    end)

    local actions = {}
    actions[#actions + 1] = { text = _("Undo"), callback = function() self:onUndo() end }

    local controls_w = self:getControlsWidth()
    self.status_text:setMaxWidth(controls_w)
    local controls = VerticalGroup:new{
        align = "center",
        self.status_text,
        VerticalSpan:new{ width = Size.span.vertical_large },
        self:buildActionBar(actions),
    }

    local budget_w, budget_h = self:getBoardBudget(title_bar, controls)
    local function makeWidget(scale)
        return HavannahBoardWidget:new{
            board        = self.board,
            suggestion   = self.suggestion,
            max_width    = math.floor(budget_w * scale),
            max_height   = math.floor((budget_h - Size.padding.large) * scale),
            onCellAction = function(i) self:onCellAction(i) end,
        }
    end
    self.board_widget = makeWidget(1)
    -- Size 8 has hexagons under 6 mm wide.
    BoardZoom.attach(self, self.board_widget, {
        cell   = 2 * self.board_widget.hw,
        build  = makeWidget,
        share  = { "suggestion" },
        -- Cells have a single index: reveal(i) places cell i.
        locate = function(big, i)
            local cx, cy = big:center(i)
            return cx - big.hw, cy - big.s, 2 * big.hw, 2 * big.s
        end,
    })
    local board_frame = FrameContainer:new{
        padding    = 0,
        margin     = 0,
        bordersize = 0,
        self.board_widget,
    }

    if is_landscape then
        local content = HorizontalGroup:new{
            align = "center",
            board_frame,
            HorizontalSpan:new{ width = self:getGutter() },
            controls,
        }
        self:buildLandscapeLayout(title_bar, content)
    else
        self:buildPortraitLayout(title_bar, board_frame,
            VerticalGroup:new{ align = "center", controls, VerticalSpan:new{ width = self:getGutter() } })
    end
    self:updateStatus()
end

-- ---------------------------------------------------------------------------
-- Turn helpers
-- ---------------------------------------------------------------------------

function HavannahScreen:_isAITurn()
    if self.board.status ~= "playing" then return false end
    if self.plugin:getSetting("players", 1) ~= 1 then return false end
    return self.board.turn ~= self.plugin:getSetting("player_color", HavannahBoard.BLACK)
end

-- ---------------------------------------------------------------------------
-- Moves
-- ---------------------------------------------------------------------------

function HavannahScreen:_afterMove(result)
    self.board_widget:refresh(self)
    self.plugin:saveState(self:serializeState())
    self:updateStatus()
    if result == "won" or result == "draw" then
        self:showMessage(self:_winText(), 3)
    elseif self:_isAITurn() then
        self:triggerAI()
    end
end

function HavannahScreen:onCellAction(i)
    if self.board.status ~= "playing" or self:_isAITurn() or self.ai_pending then return end
    local result = self.board:playIndex(i)
    if result == "occupied" or result == "invalid" or result == "over" then return end
    self:clearSuggestion()
    self:_afterMove(result)
end

-- Against the AI, one tap takes back the AI's reply and your move with it.
function HavannahScreen:onUndo()
    if self.board.status ~= "playing" or self.ai_pending then return end
    if not self.board:undo() then return end
    self:cancelScheduled()  -- a suggestion still being worked out was for the undone position
    self:clearSuggestion()
    if self.plugin:getSetting("players", 1) == 1 then
        while self:_isAITurn() and self.board:undo() do end
    end
    self.board_widget:refresh(self)
    self.plugin:saveState(self:serializeState())
    self:updateStatus()
    -- Undoing the AI's opening leaves it to move again.
    if self:_isAITurn() then self:triggerAI() end
end

-- ---------------------------------------------------------------------------
-- AI
-- ---------------------------------------------------------------------------

function HavannahScreen:triggerAI()
    if not self:_isAITurn() or self.ai_pending then return end
    self.ai_pending = true
    self:updateStatus(_("AI is thinking..."))
    local board = self.board
    self:schedule(0.05, function()
        self.ai_pending = false
        -- A new game may have replaced the board meanwhile.
        if board ~= self.board or not self:_isAITurn() then return end
        local diff = self.plugin:getSetting("difficulty", "medium")
        local result = board:playIndex(HavannahAI.chooseMove(board, diff))
        -- A zoomed board shows the AI's stone, wherever it is.
        self:revealOnZoom(board:lastCell())
        self:_afterMove(result)
    end)
end

-- ---------------------------------------------------------------------------
-- Suggest a move (1-player mode, on the human's turn)
--
-- The engine searches for the human's side at the Hard level, so a
-- suggestion never takes longer than the AI's own Hard move (its CPU-time
-- cap). Deferred like the AI's move; the board widget marks the cell without
-- playing it, and the next move, undo or new game clears it.
-- ---------------------------------------------------------------------------

function HavannahScreen:canSuggest()
    return self.plugin:getSetting("players", 1) == 1
        and self.board.status == "playing"
        and not self:_isAITurn()
        and not self.ai_pending
end

-- Drops the mark and any suggestion still being worked out.
function HavannahScreen:clearSuggestion()
    self._suggest_seq = (self._suggest_seq or 0) + 1
    self.suggestion = nil
    if self.board_widget then self.board_widget.suggestion = nil end
end

function HavannahScreen:onSuggest()
    if not self:canSuggest() then return end
    self:clearSuggestion()
    local seq = self._suggest_seq
    self:updateStatus(_("Thinking…"))
    self:schedule(0.05, function()
        if seq == self._suggest_seq then self:showSuggestion() end
    end)
end

function HavannahScreen:findSuggestion()
    return { cell = HavannahAI.chooseMove(self.board, "hard") }
end

-- Moves a zoomed board's view (common/board_zoom.lua) onto cell i.
function HavannahScreen:revealOnZoom(i)
    local zoom = rawget(self, "board_zoom")
    if zoom and i then zoom:reveal(i) end
end

function HavannahScreen:showSuggestion()
    local move = self:canSuggest() and self:findSuggestion()
    if move then
        self.suggestion = move
        self.board_widget.suggestion = move
        -- A zoomed board moves its view onto the suggested cell.
        self:revealOnZoom(move.cell)
    end
    self:updateStatus()
end

-- ---------------------------------------------------------------------------
-- New game / settings
-- ---------------------------------------------------------------------------

function HavannahScreen:onNewGame()
    self:cancelScheduled()  -- an AI move still pending belongs to the old game
    self:clearSuggestion()
    self.ai_pending = false
    self.board = HavannahBoard:new{ n = self.plugin:getSetting("size", HavannahBoard.DEFAULT_N) }
    self.plugin:saveState(self:serializeState())
    self:buildLayout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    if self:_isAITurn() then
        self:schedule(0.1, function() self:triggerAI() end)
    end
end

function HavannahScreen:openSizeMenu()
    local items = {}
    for _, n in ipairs(HavannahBoard.SIZES) do
        items[#items + 1] = { id = n, text = self:_sizeLabel(n) }
    end
    MenuHelper.openPickerMenu{
        title      = _("Size"),
        items      = items,
        current_id = self.plugin:getSetting("size", HavannahBoard.DEFAULT_N),
        on_select  = function(id)
            self.plugin:saveSetting("size", id)
            self:onNewGame()
        end,
        parent = self,
    }
end

function HavannahScreen:openDifficultyMenu()
    MenuHelper.openDifficultyMenu{
        current   = self.plugin:getSetting("difficulty", "medium"),
        on_select = function(id)
            self.plugin:saveSetting("difficulty", id)
            self:updateStatus()
        end,
        parent = self,
    }
end

function HavannahScreen:openPlayersMenu()
    MenuHelper.openPickerMenu{
        title      = _("Players"),
        items      = {
            { id = 1, text = _("1 player (vs AI)") },
            { id = 2, text = _("2 players") },
        },
        current_id = self.plugin:getSetting("players", 1),
        on_select  = function(id)
            self.plugin:saveSetting("players", id)
            self:onNewGame()
        end,
        parent = self,
    }
end

function HavannahScreen:openPlayAsMenu()
    MenuHelper.openPickerMenu{
        title      = _("Play as"),
        items      = {
            { id = HavannahBoard.BLACK, text = _("Black") },
            { id = HavannahBoard.WHITE, text = _("White") },
        },
        current_id = self.plugin:getSetting("player_color", HavannahBoard.BLACK),
        on_select  = function(id)
            self.plugin:saveSetting("player_color", id)
            self:onNewGame()
        end,
        parent = self,
    }
end

-- ---------------------------------------------------------------------------
-- Status / labels
-- ---------------------------------------------------------------------------

function HavannahScreen:_colorName(p)
    return p == HavannahBoard.BLACK and _("Black") or _("White")
end

local KIND_LABELS = { ring = _("a ring"), bridge = _("a bridge"), fork = _("a fork") }

function HavannahScreen:_winText()
    if self.board.status == "draw" then return _("Draw: the board is full.") end
    local who = self.board.winner == HavannahBoard.BLACK and _("Black wins!") or _("White wins!")
    return T(_("%1 (%2)"), who, KIND_LABELS[self.board.win_kind] or "")
end

function HavannahScreen:_sizeLabel(n)
    return T(_("Side %1"), n)
end

function HavannahScreen:_diffLabel()
    local diff = self.plugin:getSetting("difficulty", "medium")
    return T(_("Difficulty: %1"), MenuHelper.DIFFICULTY_LABELS[diff] or diff)
end

function HavannahScreen:_playersLabel()
    return T(_("Players: %1"), self.plugin:getSetting("players", 1))
end

function HavannahScreen:_playAsLabel()
    return T(_("Play as: %1"), self:_colorName(self.plugin:getSetting("player_color", HavannahBoard.BLACK)))
end

function HavannahScreen:updateStatus(msg)
    -- Any move clears the suggestion first, so this lasts until the next one.
    if not msg and self.suggestion then msg = _("Suggested move highlighted") end
    local status
    local board = self.board
    if msg then
        status = msg
    elseif board.status == "won" or board.status == "draw" then
        status = self:_winText()
    else
        local dlabel
        if self.plugin:getSetting("players", 1) == 1 then
            local diff = self.plugin:getSetting("difficulty", "medium")
            dlabel = MenuHelper.DIFFICULTY_LABELS[diff] or diff
        end
        status = self:joinStatus(
            self:_sizeLabel(board.n),
            dlabel,
            T(_("%1 to move"), self:_colorName(board.turn)))
    end
    ScreenBase.updateStatus(self, status)
    self:refreshActionBar()
end

return HavannahScreen
