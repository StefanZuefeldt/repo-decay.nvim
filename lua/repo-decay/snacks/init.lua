local M = {}
M.format_key = "rdproject"

local option_keys = {
  "limit",
  "heat_levels",
  "action"
}

---@class repo-decay.snacks.Options
---@field limit? number Limits the number of results.  Default nil.
---@field heat_levels repo-decay.snacks.HeatLevel[] Ordered array of heat levels - applies the first matching heat level found
---@field action fun(directory:string,dashboard:snacks.dashboard.Class) Action to run upon selecting the given project directory

---@class repo-decay.snacks.HeatLevel
---@field heat number? Minimum heat level to apply the given highlight
---@field hl string The highlight group to apply when the project is at or above the given heat level

local default_options = {
  limit = nil,

  heat_levels = {
    { heat = 8.0, hl = "markdownH1" },
    { heat = 2.0, hl = "markdownH2" },
    { heat = 0.25, hl = "markdownH5" },
    { hl = "markdownH6" }
  },

  action = nil
}

local make_nav_item = function(dir, hl, fn)
  return {
    rdproject = dir,
    hl = hl,
    icon = "directory",
    action = function(dashboard) fn(dir, dashboard) end,
    autokey = true
  }
end


local get_heat_highlight = function(options, heat)
  for _,h in pairs(options.heat_levels) do
    if h.heat == nil or heat > h.heat then
      return h.hl
    end
  end
end


local load_repos_section = function(dashboard, options, action)
  local rd = require('repo-decay')
  local section = {}

  local count = 0

  for repo in rd.iterate_repo_data(true) do
    local dir = repo.path

    table.insert(section, make_nav_item(repo.path, get_heat_highlight(options, repo.heat), function()
      rd.touch(dir)
      dashboard:update()
      action(dir)
    end))

    count = count + 1
    if options.limit and count >= options.limit then
      break
    end
  end

  return section
end



M.format = {
  priority = 100,

  format = function(item, opts)
    local clone = {}
    for k,v in pairs(item) do
      if k == "rdproject" then
        clone.file = v
      else
        clone[k] = v
      end
    end

    local result = opts.dashboard:format_field(clone, 'file', opts.width)

    for _,v in ipairs(result) do
      v.hl = item.hl
    end

    return result
  end
}


M.create_section = function(dashboard, options, action)
  local opts = {}

  for _,k in pairs(option_keys) do
    opts[k] = options[k] or default_options[k]
  end

  return load_repos_section(dashboard, opts, action)
end


M.dashboard_extension = {
  formats = {
    [M.format_key] = M.format
  },
  templates = {
    repo_decay_projects = function(options)
      local opts = {}

      for _,k in pairs(option_keys) do
        opts[k] = options[k] or default_options[k]
      end

      return function(dashboard)
        return load_repos_section(dashboard, opts, opts.action)
      end
    end
  }
}

return M
