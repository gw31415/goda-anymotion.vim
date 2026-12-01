-- goda-anymotion.vim for Lua (Neovim). The Vim script functions do the work;
-- a Lua function given as an engine (or as a field of an engine table) is
-- passed to them as a Funcref.
local M = {}

-- An empty Lua table is a List for Vim script: give a Dictionary.
local function dict(t)
  if t == nil or next(t) == nil then
    return vim.empty_dict()
  end
  return t
end

---Set the defaults of jump().
---@param opts table
function M.setup(opts)
  vim.fn['goda_anymotion#setup'](dict(opts))
end

---Jump to a position chosen on the screen.
---@param opts? table overrides the defaults for this call
---@return boolean moved
function M.jump(opts)
  return vim.fn['goda_anymotion#jump'](dict(opts)) == 1
end

---Register an engine: a function (its match) or a table with match and,
---optionally, begin, end and unit. match(items, query, ctx) returns
---{ matched, positions, scores } as matchfuzzypos() does.
---@param name string
---@param engine function|table
function M.register_engine(name, engine)
  vim.fn['goda_anymotion#engine#register'](name, engine)
end

---Build the binary of the goda engines.
function M.build()
  vim.fn['goda_anymotion#build']()
end

return M
