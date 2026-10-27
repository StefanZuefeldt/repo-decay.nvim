local uv = vim.uv

local data_store_path = vim.fs.joinpath(vim.fn.stdpath("data"), "repo-decay.json")
local log_path = vim.fs.joinpath(vim.fn.stdpath("data"), "repo-decay.log")
local is_windows = vim.fn.has("win32") == 1
local all_repos = {}

local M = {}

---@class repo-decay.Config
---@field half_life? number Amount of time for all heat to be halved. Default is one day.
---@field max_decay? number Maximum number of half-lives that can be processed at a time. Default is one.
---@field prune_heat? number The heat threshold below which repositories are pruned. Default is 1/128 (Seven half-lives).
---@field prune_count? number The maximum number of repositories tracked, beyond which the coldest are pruned.

local default_config = {
  -- Heat halves daily
  half_life = 60 * 60 * 24,
  -- Maximum amount of heat decay in a single step
  --   Default is 1.0 - one full half life.
  --   Set to zero to enable unbounded decay
  max_decay = 1.0,
  -- Prune items below this heat values
  --   Default is 1/128 - seven days of no activity to prune
  --   Set to zero to disable prune by heat
  prune_heat = 1.0 / 128.0,
  -- Prune oldest items past this quantity
  --   Set to zero to disable prune by count
  prune_count = 10,
  -- Debug log
  --   You don't need this.
  log = false
}

local actual_config = vim.deepcopy(default_config)

local get_config = function(key)
  return actual_config[key]
end


-- Returns the decoded store, or nil when it's missing or unreadable
local read_store = function()
  local fd = io.open(data_store_path, "r")
  if not fd then
    return nil
  end
  local text = fd:read("*a")
  fd:close()

  local ok, data = pcall(vim.json.decode, text)
  if ok and type(data) == "table" then
    return data
  end
  return nil
end


local write_file = function(path, text)
  local fd = io.open(path, "w")
  if not fd then
    return false
  end
  fd:write(text)
  fd:close()
  return true
end

-- Write a temp file and rename it into place, so another Neovim instance never reads a half-written store
local save = function()
  local text = vim.json.encode(all_repos)
  local tmp = data_store_path .. ".tmp." .. uv.os_getpid()
  -- libuv replaces an existing file on Windows (os.rename does not)
  if write_file(tmp, text) and uv.fs_rename(tmp, data_store_path) then
    return
  end
  -- Windows refuses the rename while another process has the store open; don't lose the save
  os.remove(tmp)
  write_file(data_store_path, text)
end


-- Pull in any repo records another Neovim instance has written since we last
-- loaded, so our save() doesn't clobber their updates. Newer timestamp wins
-- per repo.
local sync_from_disk = function()
  local disk_repos = read_store()
  if disk_repos == nil then
    return
  end

  for path, record in pairs(disk_repos) do
    if type(record) == "table" and type(record.timestamp) == "number" then
      local existing = all_repos[path]
      if existing == nil or record.timestamp > existing.timestamp then
        all_repos[path] = record
      end
    end
  end
end

sync_from_disk()

local log = function(line)
  if get_config('log') then
    local fd = io.open(log_path, "a")
    if fd then
      fd:write(os.date("%Y-%m-%d %H:%M:%S") .. line .. '\n')
      fd:close()
    end
  end
end


local make_record = function()
  return {
    heat = 1.0,
    timestamp = os.time()
  }
end


local get_repo_root = function(path)
  if is_windows then
    path = path:gsub([[/]], [[\]])
  end
  local dir = vim.fn.isdirectory(path) == 1 and path or vim.fn.fnamemodify(path, ":h")

  local result = vim.fn.systemlist({"git", "-C", vim.fn.fnamemodify(dir, ":p"), "rev-parse", "--show-toplevel"})

  if vim.v.shell_error ~= 0 or #result == 0 or vim.startswith(result[1], "fatal:") then
    return nil
  end
  return result[1]
end


local get_repo_data = function(repo_path)
  local result = all_repos[repo_path]
  if result == nil then
    result = make_record()
    all_repos[repo_path] = result
  end

  return result
end


local currentHeat = function(timestampNow, repoData)
  local half_life = get_config('half_life')
  local delta = os.difftime(timestampNow, repoData.timestamp) / half_life

  local max_decay = get_config('max_decay')
  if max_decay > 0.0 then
    delta = math.min(max_decay, delta)
  end

  -- reduce heat by the amount of half-lives that have passed (continuously)
  return math.exp(math.log(0.5) * delta) * repoData.heat
end


local update_repo = function(repoData)
  local timestamp = os.time()
  local newHeat = 1 + currentHeat(timestamp, repoData)

  repoData.heat = newHeat
  repoData.timestamp = timestamp
end


local on_file_touched = function(path)
  sync_from_disk()

  if all_repos[path] ~= nil then
    -- shortcut for known repo path
    update_repo(get_repo_data(path))
    save()
  else
    local repo_path = get_repo_root(path)

    if repo_path ~= nil then
      update_repo(get_repo_data(repo_path))
      save()
    end
  end
end


local start_auto_cmd = function()
  local group = vim.api.nvim_create_augroup("RepoDecay", { clear = false })

  vim.api.nvim_clear_autocmds({ group = group })

  vim.api.nvim_create_autocmd("BufRead", {
    group = group,
    callback = function(e)
      on_file_touched(e.match)
    end
  })
end

---@param config? repo-decay.Config
M.setup = function(config)
  actual_config = vim.tbl_extend("force", vim.deepcopy(default_config), config or {})

  start_auto_cmd()
end

-- Iterate them descending by heat
-- shouldTick: boolean to determine whether or not the updated timestamps should be recorded
M.iterate_repo_data = function(shouldTick)
  if shouldTick == nil then
    shouldTick = false
  end

  sync_from_disk()

  local timestamp = os.time()
  local snapshot = {}
  local prune = {}

  local prune_heat = get_config('prune_heat')

  -- snapshot current heat levels
  for r,d in pairs(all_repos) do
    local heat = currentHeat(timestamp, d)

    -- remove items below minimum heat
    if heat > prune_heat then
      table.insert(snapshot, { path = r, heat = heat })
    else
      table.insert(prune, r)
    end

    if shouldTick then
      d.timestamp = timestamp
      d.heat = heat
    end
  end

  table.sort(snapshot, function(a, b)
    return a.heat > b.heat
  end)

  local prune_count = get_config('prune_count')
  if prune_count > 0 then
    -- iterate backwards from the end, removing items past the configured count
    for i=#snapshot, prune_count + 1, -1 do
      table.insert(prune, snapshot[i].path)
      table.remove(snapshot, i)
    end
  end

  if #prune > 0 then
    for _, k in pairs(prune) do
      all_repos[k] = nil
    end
  end

  if #prune > 0 or shouldTick then
    save()
  end

  local i = 0
  return function()
    i = i + 1
    if snapshot[i] == nil then
      return nil
    else
      return snapshot[i]
    end
  end
end

M.iterate_repos = function(shouldTick)
  local iter = M.iterate_repo_data(shouldTick)
  return function()
    local repo = iter()
    if repo ~= nil then
      return repo.path
    end
    return nil
  end
end

M.get_repo_data = function(shouldTick)
  local results = {}
  for repo in M.iterate_repo_data(shouldTick) do
    table.insert(results, repo)
  end
  return results
end

-- Collect the iterator
M.get_repos = function(shouldTick)
  local results = {}
  for repo in M.iterate_repos(shouldTick) do
    table.insert(results, repo)
  end
  return results
end


M.touch = on_file_touched

return M
