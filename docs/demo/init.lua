-- The Neovim of docs/demo.tape: onedark.nvim, goda.vim, this plugin and the
-- engine kasane. The paths come from the environment (see docs/demo.tape).
vim.opt.runtimepath:prepend(vim.env.DEMO_ONEDARK)
vim.opt.runtimepath:prepend(vim.env.DEMO_GODA)
vim.opt.runtimepath:prepend(vim.env.DEMO_ANYMOTION)
vim.opt.shadafile = 'NONE'
vim.opt.swapfile = false
vim.opt.number = true
vim.opt.laststatus = 0
vim.opt.ruler = false
vim.opt.showmode = false
vim.opt.wrap = false

require('onedark').setup { style = 'dark' }
require('onedark').load()

vim.g['goda_anymotion#config_dir'] = vim.env.DEMO_CONFIG
vim.g['goda_anymotion#binary'] = vim.env.DEMO_BINARY
vim.g['goda_anymotion#engine'] = 'goda:kasane'
-- Use the binary as it is: do not build it again with the plugins of this demo.
vim.g['goda#auto_build'] = 0
vim.keymap.set('n', 's', '<Cmd>call goda_anymotion#jump()<CR>')

