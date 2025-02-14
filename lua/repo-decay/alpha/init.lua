local alpha = require('alpha')
local Path = require('plenary.path')

local rd = require('repo-decay')

local DefaultValue = function(table, key, default)
  if table[key] == nil then
    table[key] = default
  end
end

local MakeNavButton = function(dir, heat, buttonOpts, fn)
  local indent = buttonOpts['cursor'] or 4
  local maxlength = buttonOpts['width'] or 50

  if indent + #dir > maxlength then
    dir = Path:new(dir):shorten(1, {-2, -1})
    if indent + #dir > maxlength then
      dir = Path:new(dir):shorten(1, {-1})
    end
  end

  local opts = {}
  for k,v in pairs(buttonOpts) do
    opts[k] = v
  end

  DefaultValue(opts, 'position', 'center')
  DefaultValue(opts, 'cursor', indent)
  DefaultValue(opts, 'width', maxlength)
  DefaultValue(opts, 'align_shortcut', 'right')
  DefaultValue(opts, 'shortcut', ' ')
  opts['keymap'] = nil

  local hl = 'markdownH2'
  if heat < 3.00 then
    hl = 'markdownH6'
  end

  opts['hl'] = hl

  return {
    type = 'button',
    val = string.rep(" ", indent) .. dir,
    on_press = fn,
    opts = opts
  }
end


local MakeCollapseGroup = function(baseButton, populate)
  local group = {
    type = 'group',
    val = {}
  }

  local redraw = nil
  redraw = function()
    group.val = populate(redraw)

    alpha.redraw()
  end

  local onpress = function()
    if #(group.val) > 0 then
      group.val = {}
    else
      group.val = populate(redraw)
    end

    alpha.redraw()
  end

  -- Replace action
  baseButton.on_press = onpress

  -- Replace hotkey actions
  if baseButton.opts ~= nil then
    if baseButton.opts.keymap ~= nil then
      baseButton.opts.keymap[3] = onpress
    end
  end

  return {
    type = 'group',
    val = {
      baseButton,
      group
    }
  }
end


local LoadRepoButtons = function(buttonOpts, onSelect, redraw)
  local results = {}
  for repo in rd.iterateRepoData() do
    local dir = repo.path
    table.insert(results, MakeNavButton(repo.path, repo.heat, buttonOpts, function()
      onSelect(dir)
      rd.touch(dir)
      redraw()
    end))
  end

  return results
end


local RDA = {}

RDA.RecentRepos = function(mainButton, buttonOpts, onSelect)
  return MakeCollapseGroup(mainButton, function(redraw)
    return LoadRepoButtons(buttonOpts, onSelect, redraw)
  end)
end

return RDA
