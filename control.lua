-- Runtime stage: splitter randomize toggle
-- When enabled, each tick the splitter's output priority is randomly set to
-- "left" or "right", giving each lane approximately a 50% chance per item.

local function init_storage()
  storage.fc_mod = storage.fc_mod or {}
  -- [unit_number] = LuaEntity  for every splitter with randomize enabled
  storage.fc_mod.randomize_splitters = storage.fc_mod.randomize_splitters or {}
end

script.on_init(init_storage)
script.on_configuration_changed(init_storage)
script.on_load(function() end)

-- ---------------------------------------------------------------------------
-- Tick: randomize output for all enabled splitters
-- ---------------------------------------------------------------------------

script.on_event(defines.events.on_tick, function()
  local splitters = storage.fc_mod.randomize_splitters
  if not next(splitters) then return end

  for unit_number, entity in pairs(splitters) do
    if entity.valid then
      entity.splitter_output_priority = math.random(2) == 1 and "left" or "right"
    else
      -- Entity was removed without firing a removal event; clean up here
      splitters[unit_number] = nil
    end
  end
end)

-- ---------------------------------------------------------------------------
-- GUI helpers
-- ---------------------------------------------------------------------------

local PANEL_NAME   = "fc-mod-splitter-panel"
local SWITCH_NAME  = "fc-mod-randomize-switch"

local function create_randomize_panel(player, entity)
  -- Destroy stale panel from a previous open, if any
  local existing = player.gui.relative[PANEL_NAME]
  if existing then existing.destroy() end

  local enabled = storage.fc_mod.randomize_splitters[entity.unit_number] ~= nil

  local frame = player.gui.relative.add{
    type      = "frame",
    name      = PANEL_NAME,
    caption   = {"fc-mod.panel-title"},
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
    caption = {"fc-mod.randomize-label"},
    style   = "label",
  }

  flow.add{
    type                 = "switch",
    name                 = SWITCH_NAME,
    switch_state         = enabled and "left" or "right",
    left_label_caption   = {"fc-mod.switch-on"},
    right_label_caption  = {"fc-mod.switch-off"},
    tags                 = { unit_number = entity.unit_number },
  }
end

-- ---------------------------------------------------------------------------
-- GUI events
-- ---------------------------------------------------------------------------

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
  local entity = player.opened  -- splitter is still open while switch is toggled
  if not (entity and entity.valid and entity.type == "splitter") then return end

  if event.element.switch_state == "left" then
    -- Enable: store entity reference so the tick handler can find it
    storage.fc_mod.randomize_splitters[entity.unit_number] = entity
  else
    -- Disable: remove from table and restore the default alternating behaviour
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
