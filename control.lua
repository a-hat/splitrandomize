-- Runtime stage: splitter randomize toggle
--
-- Behaviour:
--   Each item that reaches the splitter gets its own coin flip.
--   The item is sent to the chosen side.
--   When the chosen side is full the item stays on the input transport line
--   so the input belt backs up.  The coin result is kept until the item
--   actually passes through, then a new coin is flipped for the next item.
--
-- Implementation note:
--   We manipulate transport lines directly (bypassing the vanilla C++ splitter
--   logic) so that we control routing per item.  When the chosen output is
--   blocked we leave items on the input line and set output_priority as a
--   hint; the C++ fallback (overflow to other side) can only fire if items are
--   still on the input after our Lua step, which we avoid by doing nothing
--   when blocked.

local LINE = defines.transport_line

-- Input transport line indices for a splitter entity
local INPUT_LINES = {
  LINE.left_line,
  LINE.secondary_left_line,
  LINE.right_line,
  LINE.secondary_right_line,
}

-- Output transport line indices: [side] = index
local OUTPUT_LINE = {
  left  = LINE.left_split_line,
  right = LINE.right_split_line,
}

local OTHER_SIDE = { left = "right", right = "left" }

-- ---------------------------------------------------------------------------
-- Storage
-- ---------------------------------------------------------------------------

local function init_storage()
  storage.fc_mod = storage.fc_mod or {}
  -- [unit_number] = { entity, next_side }
  -- next_side: the pre-flipped coin for the NEXT item to route
  storage.fc_mod.randomize_splitters = storage.fc_mod.randomize_splitters or {}
end

script.on_init(init_storage)
script.on_configuration_changed(init_storage)
script.on_load(function() end)

-- ---------------------------------------------------------------------------
-- Per-tick routing
-- ---------------------------------------------------------------------------

local function process_splitter(data)
  local entity = data.entity
  if not entity.valid then return false end

  local out_line = entity.get_transport_line(OUTPUT_LINE[data.next_side])

  if out_line.can_insert_at_back() then
    -- Chosen side has room: pull one item from any input line and place it.
    for _, idx in ipairs(INPUT_LINES) do
      local in_line  = entity.get_transport_line(idx)
      local contents = in_line.get_contents()

      for _, entry in ipairs(contents) do
        local item = { name = entry.name, quality = entry.quality, count = 1 }
        if in_line.remove_item(item) > 0 then
          out_line.insert_at_back(item)
          -- Flip coin for the next item
          data.next_side = math.random(2) == 1 and "left" or "right"
          -- Recalculate out_line for the new side; subsequent items in this
          -- loop will use the freshly chosen side.
          out_line = entity.get_transport_line(OUTPUT_LINE[data.next_side])
          -- Only route one item per input-line pass; Factorio's belt
          -- simulation will advance items between ticks.
          break
        end
      end
    end
  else
    -- Chosen side is blocked.
    -- Leave items on the input lines so the input belt backs up naturally.
    -- Set priority so that if vanilla C++ runs anyway it at least tries the
    -- correct side first.
    entity.splitter_output_priority = data.next_side
  end

  return true
end

script.on_event(defines.events.on_tick, function()
  local splitters = storage.fc_mod.randomize_splitters
  if not next(splitters) then return end

  for unit_number, data in pairs(splitters) do
    if not process_splitter(data) then
      splitters[unit_number] = nil
    end
  end
end)

-- ---------------------------------------------------------------------------
-- GUI
-- ---------------------------------------------------------------------------

local PANEL_NAME  = "fc-mod-splitter-panel"
local SWITCH_NAME = "fc-mod-randomize-switch"

local function create_randomize_panel(player, entity)
  local existing = player.gui.relative[PANEL_NAME]
  if existing then existing.destroy() end

  local enabled = storage.fc_mod.randomize_splitters[entity.unit_number] ~= nil

  local frame = player.gui.relative.add{
    type      = "frame",
    name      = PANEL_NAME,
    caption   = { "fc-mod.panel-title" },
    direction = "vertical",
    anchor    = {
      gui      = defines.relative_gui_type.splitter_gui,
      position = defines.relative_gui_position.right,
    },
  }

  local inner = frame.add{ type = "frame", style = "inside_shallow_frame_with_padding" }
  local flow  = inner.add{ type = "flow", direction = "horizontal" }

  flow.add{
    type    = "label",
    caption = { "fc-mod.randomize-label" },
  }

  flow.add{
    type                = "switch",
    name                = SWITCH_NAME,
    switch_state        = enabled and "left" or "right",
    left_label_caption  = { "fc-mod.switch-on" },
    right_label_caption = { "fc-mod.switch-off" },
    tags                = { unit_number = entity.unit_number },
  }
end

script.on_event(defines.events.on_gui_opened, function(event)
  if not event.entity then return end
  if event.entity.type ~= "splitter" then return end
  create_randomize_panel(game.get_player(event.player_index), event.entity)
end)

script.on_event(defines.events.on_gui_closed, function(event)
  if not event.entity then return end
  if event.entity.type ~= "splitter" then return end
  local panel = game.get_player(event.player_index).gui.relative[PANEL_NAME]
  if panel then panel.destroy() end
end)

script.on_event(defines.events.on_gui_switch_state_changed, function(event)
  if event.element.name ~= SWITCH_NAME then return end

  local player = game.get_player(event.player_index)
  local entity = player.opened
  if not (entity and entity.valid and entity.type == "splitter") then return end

  if event.element.switch_state == "left" then
    storage.fc_mod.randomize_splitters[entity.unit_number] = {
      entity    = entity,
      next_side = math.random(2) == 1 and "left" or "right",
    }
  else
    storage.fc_mod.randomize_splitters[entity.unit_number] = nil
    entity.splitter_output_priority = "none"
  end
end)

-- ---------------------------------------------------------------------------
-- Cleanup on entity removal
-- ---------------------------------------------------------------------------

local function on_splitter_removed(event)
  if event.entity.type ~= "splitter" then return end
  storage.fc_mod.randomize_splitters[event.entity.unit_number] = nil
end

script.on_event(defines.events.on_player_mined_entity, on_splitter_removed)
script.on_event(defines.events.on_robot_mined_entity,  on_splitter_removed)
script.on_event(defines.events.on_entity_died,         on_splitter_removed)
script.on_event(defines.events.script_raised_destroy,  on_splitter_removed)
