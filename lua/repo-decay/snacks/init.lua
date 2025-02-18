local RDS = {}
RDS.formatkey = "rdfile"

local MakeNavItem = function(dir, hl, fn)
  return {
    rdfile = dir,
    hl = hl,
    icon = "directory",
    action = function() fn(dir) end,
    autokey = true
  }
end


local GetHeatHighlight = function(options, heat)
  for _,h in pairs(options.heatLevels) do
    if h.heat == nil or heat > h.heat then
      return h.hl
    end
  end
end


local LoadReposSection = function(Dashboard, options, onSelect)
  local rd = require('repo-decay')
  local section = {}

  local count = 0

  for repo in rd.iterateRepoData() do
    local dir = repo.path
    table.insert(section, MakeNavItem(repo.path, GetHeatHighlight(options, repo.heat), function()
      rd.touch(dir)
      Dashboard:update()
      onSelect(dir)
    end))

    count = count + 1
    if options.limit and count >= options.limit then
      break
    end
  end

  return section
end


local optionKeys = {
  "limit",
  "heatLevels",
  "onSelect"
}


local defaultOptions = {
  limit = nil,

  -- Todo: Replace default heatLevels highlights with something more.. rigorous?
  heatLevels = {
    { heat = 8.0, hl = "markdownH1" },
    { heat = 2.0, hl = "markdownH2" },
    { heat = 0.25, hl = "markdownH5" },
    { hl = "markdownH6" }
  },

  onSelect = nil
}

RDS.format = {
  priority = 100,

  format = function(item, opts)
    local clone = {}
    for k,v in pairs(item) do
      if k == "rdfile" then
        clone.file = v
      else
        clone[k] = v
      end
    end

    local result = opts.dashboard:format_field(clone, 'file', opts.width)

    for _,v in ipairs(result) do
      v.hl = item.hl
    end

    vim.print(vim.inspect(result))

    return result
  end
}


RDS.createSection = function(Dashboard, options, onSelect)
  local opts = {}

  for _,k in pairs(optionKeys) do
    opts[k] = options[k] or defaultOptions[k]
  end

  return LoadReposSection(Dashboard, opts, onSelect)
end

RDS.dashboard_extension = {
  formats = {
    [RDS.formatkey] = RDS.format
  },
  templates = {
    recent_files_heat = function(options)
      local opts = {}

      for _,k in pairs(optionKeys) do
        opts[k] = options[k] or defaultOptions[k]
      end

      return function(dashboard)
        return LoadReposSection(dashboard, opts, opts.onSelect)
      end
    end
  }
}

return RDS
