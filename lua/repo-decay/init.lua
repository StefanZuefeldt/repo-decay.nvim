local Path = require("plenary.path")

local dataStorePath = string.format("%s/repo-decay.json", vim.fn.stdpath("data"))

local dataStore = Path:new(dataStorePath)
local allRepos = {}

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
  local dayDelta = os.difftime(timeStampNow, repoData.timeStamp) / (24.0 * 60.0 * 60.0)
  local decayRate = 0.5

  return math.exp(math.log(decayRate) * dayDelta) * repoData.heat
end

local incrementRepo = function(repoData)
  local timeStamp = os.time()
  local newHeat = 1 + currentHeat(timeStamp, repoData)

  repoData.heat = newHeat
  repoData.timeStamp = timeStamp
end

local onFileTouched = function(path)
  local repoPath = getRepoRoot(path)

  if repoPath ~= nil then
    incrementRepo(getRepoData(repoPath))
    save()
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

local RD = {}
local default_config = {
  prune_heat = 1.0 / 128.0
}

local actual_config = nil

RD.setup = function(config)
  actual_config = config or default_config

  startAutoCmd()
end

-- Iterate them descending by heat
RD.iterateRepos = function()
  local timeStamp = os.time()
  local snapshot = {}
  local prune = {}

  -- snapshot current heat levels
  for r,d in pairs(allRepos) do
    local heat = currentHeat(timeStamp, d)

    if heat > (actual_config or default_config).prune_heat then
      table.insert(snapshot, { path = r, heat = heat })
    else
      table.insert(prune, r)
    end
  end

  if #prune > 0 then
    for _, k in pairs(prune) do
      allRepos[k] = nil
    end

    save()
  end

  table.sort(snapshot, function(a, b)
    return a.heat > b.heat
  end)

  local i = 0
  return function()
    i = i + 1
    if snapshot[i] == nil then
      return nil
    else
      return snapshot[i].path
    end
  end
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
