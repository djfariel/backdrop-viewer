local PLATFORM_NAME = "backdrop-viewer"
local STARTER_PACK = "space-platform-starter-pack"
local SEED_PLANET = "nauvis"

-- Space locations that have no meaningful PlatformBackdrop to display.
local EXCLUDED_LOCATIONS = {
  ["solar-system-edge"] = true,
  ["space-location-unknown"] = true,
}

-- Returns a deterministic, alphabetically sorted list of every space-location
-- prototype worth viewing. Each one renders its own PlatformBackdrop when a
-- platform is parked there, so cycling this list cycles through all backdrops.
local function location_names()
  local names = {}
  for name in pairs(prototypes.space_location) do
    if not EXCLUDED_LOCATIONS[name] then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  return names
end

-- Finds the dedicated viewer platform for a force, creating it if needed.
local function get_or_create_platform(force)
  for _, platform in pairs(force.platforms) do
    if platform.valid and platform.name == PLATFORM_NAME then
      return platform
    end
  end

  if not prototypes.item[STARTER_PACK] or not prototypes.space_location[SEED_PLANET] then
    return nil
  end

  local platform = force.create_space_platform({
    name = PLATFORM_NAME,
    planet = SEED_PLANET,
    starter_pack = STARTER_PACK,
  })
  if not platform then
    return nil
  end

  platform.apply_starter_pack(true)
  platform.paused = true
  return platform
end

local function make_hub_indestructible(platform)
  local hub = platform.hub
  if hub and hub.valid then
    hub.destructible = false
  end
end

local function park_at(platform, location_name)
  platform.schedule = nil
  pcall(function()
    platform.space_location = location_name
  end)
end

local function show_location(player, platform, index, names)
  local name = names[index]
  local proto = prototypes.space_location[name]
  park_at(platform, name)
  player.print({ "backdrop-viewer.showing", index, #names, proto and proto.localised_name or name })
end

-- True while the player can't be moved into remote view (e.g. intro cutscene).
local function player_busy(player)
  return player.controller_type == defines.controllers.cutscene
end

-- Ensures the player is parked on the viewer platform in remote view and
-- returns the platform plus the current location list.
local function ensure_setup(player)
  local force = player.force
  local platform = get_or_create_platform(force)
  if not platform or not platform.valid or not platform.surface then
    player.print({ "backdrop-viewer.setup-failed" })
    return nil
  end
  make_hub_indestructible(platform)

  local names = location_names()
  if #names == 0 then
    player.print({ "backdrop-viewer.no-locations" })
    return nil
  end

  storage.index = storage.index or {}
  if not storage.index[force.index] then
    storage.index[force.index] = 1
  end

  if player.surface_index ~= platform.surface.index then
    player.enter_space_platform(platform)
  end

  return platform, names
end

local function activate(player)
  -- During the intro cutscene the cutscene controller overrides remote view, so
  -- defer activation until the cutscene ends (handled by the pending poller).
  if player_busy(player) then
    storage.pending = storage.pending or {}
    storage.pending[player.index] = true
    return
  end

  local platform, names = ensure_setup(player)
  if not platform then
    return
  end
  if storage.pending then
    storage.pending[player.index] = nil
  end
  show_location(player, platform, storage.index[player.force.index], names)
end

local function cycle(player, delta)
  local platform, names = ensure_setup(player)
  if not platform then
    return
  end

  local force_index = player.force.index
  local index = storage.index[force_index] + delta
  if index < 1 then
    index = #names
  elseif index > #names then
    index = 1
  end
  storage.index[force_index] = index

  show_location(player, platform, index, names)
end

local function activate_all_players()
  for _, player in pairs(game.players) do
    activate(player)
  end
end

script.on_init(function()
  storage.index = {}
  storage.pending = {}
  activate_all_players()
end)

script.on_configuration_changed(function()
  storage.index = storage.index or {}
  storage.pending = storage.pending or {}
  activate_all_players()
end)

local function activate_player_event(event)
  local player = game.get_player(event.player_index)
  if player then
    activate(player)
  end
end

script.on_event(defines.events.on_cutscene_finished, activate_player_event)
script.on_event(defines.events.on_cutscene_cancelled, activate_player_event)

-- Fallback in case a cutscene ends without firing its event (e.g. skipped).
script.on_nth_tick(30, function()
  if not storage.pending then
    return
  end
  for player_index in pairs(storage.pending) do
    local player = game.get_player(player_index)
    if player and not player_busy(player) then
      activate(player)
    end
  end
end)

script.on_event(defines.events.on_player_created, function(event)
  local player = game.get_player(event.player_index)
  if player then
    activate(player)
  end
end)

script.on_event(defines.events.on_player_joined_game, function(event)
  local player = game.get_player(event.player_index)
  if player then
    activate(player)
  end
end)

script.on_event("backdrop-viewer-next", function(event)
  local player = game.get_player(event.player_index)
  if player then
    cycle(player, 1)
  end
end)

script.on_event("backdrop-viewer-prev", function(event)
  local player = game.get_player(event.player_index)
  if player then
    cycle(player, -1)
  end
end)
