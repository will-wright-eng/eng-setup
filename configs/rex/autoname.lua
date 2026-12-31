local TERMINAL = "com.superlogical.terminal"
local AGENTS = {
  claude = true, codex = true, opencode = true, pi = true,
  gemini = true, agy = true, copilot = true, crush = true,
}
local DRY_RUN = rex.args.dry == true
local HOME = os.getenv("HOME")
local applied = {}
local last_directory = {}

local function is_auto_label(session_id, label)
  return label == applied[session_id]
    or label:match("^%l+%-%l+$") ~= nil
    or label:match(" %[%d+w %d+p %d+a%]") ~= nil
end

local function call(session_id, block_id, method)
  return rex.block.call(TERMINAL, method, { session_id = session_id, block_id = block_id })
end

local function exists(path)
  local file = io.open(path, "r")
  if file then file:close() end
  return file ~= nil
end

local function project_root(path)
  local directory = path
  while directory ~= "" and directory ~= HOME do
    if exists(directory .. "/.git") then return directory end
    directory = directory:match("^(.*)/[^/]*$") or ""
  end
  return path
end

local function directory_name(session_id, block_id)
  local result = call(session_id, block_id, "pwd")
  local path = result and result.pwd and result.pwd:match("^file://[^/]*(/.*)$")
  if not path then return nil end
  path = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  path = path:gsub("/+$", "")
  if path == "" or path == HOME then return nil end
  return project_root(path):match("([^/]+)$")
end

local function runs_agent(session_id, block_id)
  local result = call(session_id, block_id, "process")
  local foreground = result and result.foreground
  if not foreground then return false end
  for _, field in ipairs({ "argv0", "invoked_path", "name" }) do
    local program = (foreground[field] or ""):match("([^/]+)$")
    if program and AGENTS[program] then return true end
  end
  return false
end

local function focused_block_id(view)
  for _, window in ipairs(view.windows) do
    if window.window_id == view.active_window_id then return window.focused_block_id end
  end
end

local function describe(view)
  local session_id = view.session_id
  local terminals, agents, focused = {}, 0, focused_block_id(view)
  for _, window in ipairs(view.windows) do
    for _, layer in ipairs(window.layers) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.creator_name == TERMINAL then
          terminals[#terminals + 1] = block.block_id
          if runs_agent(session_id, block.block_id) then agents = agents + 1 end
        end
      end
    end
  end

  local directory = focused and directory_name(session_id, focused) or last_directory[session_id]
  for _, block_id in ipairs(terminals) do
    directory = directory or directory_name(session_id, block_id)
  end
  if not directory then return nil end
  last_directory[session_id] = directory
  return string.format("%s [%dw %dp %da]", directory:sub(1, 80), #view.windows, #terminals, agents)
end

local function refresh()
  local list, list_err = rex.call("session.list")
  if not list then return print("session.list: " .. list_err) end
  local used, pending = {}, {}
  for _, session in ipairs(list.sessions) do
    if is_auto_label(session.session_id, session.label) then
      pending[#pending + 1] = session
    else
      used[session.label] = true
    end
  end
  for _, session in ipairs(pending) do
    local view, err = rex.session.view{ session_id = session.session_id }
    local base = view and describe(view)
    if base then
      local label, n = base, 2
      while used[label] do
        label, n = base .. " #" .. n, n + 1
      end
      used[label] = true
      if label ~= session.label then
        if DRY_RUN then
          print(session.label .. " -> " .. label)
        else
          local ok, set_err = rex.session.set_label{ session_id = session.session_id, label = label }
          if not ok then print(session.label .. ": " .. set_err) end
        end
      end
      applied[session.session_id] = label
    elseif err then
      print(session.label .. ": " .. err)
    end
  end
end

local timer
local function schedule()
  if timer then timer:cancel() end
  timer = rex.after(0.5, refresh)
end

for _, event in ipairs({
  "session_created", "session_destroyed", "session_view_changed",
  "terminal.pwd_changed", "terminal.process_changed",
}) do
  rex.on(event, schedule)
end

schedule()
