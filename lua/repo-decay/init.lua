local Path = require("plenary.path")

local dataStorePath = string.format("%s/repo-decay.json", vim.fn.stdpath("data"))

-- probably should invert the name of these
local dataStore = Path:new(dataStorePath)
local allRepos = {}


local RD = {}
local default_config = {
  -- Heat halves daily
  half_life = 60 * 60 * 24,
  -- Prune items below this heat values
  --   Set to zero to disable prune by heat
  prune_heat = 1.0 / 128.0,
  -- Prune oldest items past this quantity
  --   Set to zero to disable prune by count
  prune_count = 10
}

local actual_config = nil

local getConfig = function(key)
  if actual_config ~= nil then
    if actual_config[key] ~= nil then
      return actual_config[key]
    end
  end

  return default_config[key]
end


local load = function()
  allRepos = vim.json.decode(dataStore:read())
end


local save = function()
  dataStore:write(vim.json.encode(allRepos), "w")
end


if dataStore:exists() then
  load()
else
  save()
end


local makeRecord = function()
  return {
    heat = 1.0,
    timeStamp = os.time()
  }
end


local getRepoRoot = function(path)
  local pathFix = path:gsub([[/]], [[\]])
  local pathPath = Path:new(pathFix)
  if not pathPath:is_dir() then
    pathPath = pathPath:parent()
  end

  local result = vim.fn.systemlist({"git", "-C", pathPath:absolute(), "rev-parse", "--show-toplevel"})

  if (vim.shell_error ~= 0 and vim.shell_error ~= nil) or (#result > 0 and vim.startswith(result[1], "fatal:")) then
    return nil
  else
    return result[1]
  end
end


local getRepoData = function(repoPath)
  local result = allRepos[repoPath]
  if result == nil then
    result = makeRecord()
    allRepos[repoPath] = result
  end

  return result
end


local currentHeat = function(timeStampNow, repoData)
  local half_life = getConfig('half_life')
  local dayDelta = os.difftime(timeStampNow, repoData.timeStamp) / half_life

  -- reduce heat by the amount of half-lives that have passed (continuously)
  return math.exp(math.log(0.5) * dayDelta) * repoData.heat
end


local incrementRepo = function(repoData)
  local timeStamp = os.time()
  local newHeat = 1 + currentHeat(timeStamp, repoData)

  repoData.heat = newHeat
  repoData.timeStamp = timeStamp
end


local onFileTouched = function(path)
  if allRepos[path] ~= nil then
    -- shortcut for known repo path 
    incrementRepo(getRepoData(path))
    save()
  else
    local repoPath = getRepoRoot(path)

    if repoPath ~= nil then
      incrementRepo(getRepoData(repoPath))
      save()
    end
  end
end


local startAutoCmd = function()
  local group = vim.api.nvim_create_augroup("RepoDecay", { clear = false })

  vim.api.nvim_clear_autocmds({ group = group })

  vim.api.nvim_create_autocmd("BufRead", {
    group = group,
    callback = function(e)
      onFileTouched(e.match)
    end
  })
end

RD.setup = function(config)
  actual_config = {}
  for k,v in pairs(default_config) do
    actual_config[k] = (config or default_config)[k] or v
  end

  startAutoCmd()
end

-- Iterate them descending by heat
RD.iterateRepoData = function()
  local timeStamp = os.time()
  local snapshot = {}
  local prune = {}

  local prune_heat = getConfig('prune_heat')

  -- snapshot current heat levels
  for r,d in pairs(allRepos) do
    local heat = currentHeat(timeStamp, d)

    -- remove items below minimum heat
    if heat > prune_heat then
      table.insert(snapshot, { path = r, heat = heat })
    else
      table.insert(prune, r)
    end
  end

  table.sort(snapshot, function(a, b)
    return a.heat > b.heat
  end)

  local prune_count = getConfig('prune_count')
  if prune_count > 0 then
    -- iterate backwards from the end, removing items past the configured count
    for i=#snapshot, prune_count + 1, -1 do
      table.insert(prune, snapshot.path)
      table.remove(snapshot, i)
    end
  end

  if #prune > 0 then
    for _, k in pairs(prune) do
      allRepos[k] = nil
    end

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

RD.iterateRepos = function()
  local iter = RD.iterateRepoData()
  return function()
    local repo = iter()
    if repo ~= nil then
      return repo.path
    end
    return nil
  end
end

RD.getRepoData = function()
  local results = {}
  for repo in RD.iterateRepoData() do
    table.insert(results, repo)
  end
  return results
end

-- Collect the iterator
RD.getRepos = function()
  local results = {}
  for repo in RD.iterateRepos() do
    table.insert(results, repo)
  end
  return results
end


RD.touch = onFileTouched

return RD
