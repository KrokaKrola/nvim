vim.pack.add {
  { src = 'https://github.com/catppuccin/nvim' },
}

require('catppuccin').setup {
  flavour = 'mocha',
  styles = {
    comments = {},
  },
  -- dim inactive splits so the focused one is obvious
  dim_inactive = { enabled = true },
  custom_highlights = function(c)
    return {
      -- default separator is nearly the same as the background
      WinSeparator = { fg = c.blue, bold = true },
      -- accent for the oil float, so it reads as its own window
      OilFloatBorder = { fg = c.blue, bg = c.mantle },
      OilFloatTitle = { fg = c.mantle, bg = c.blue, bold = true },
      -- VS Code-style gutter: green add, blue change, red delete
      GitSignsAdd = { fg = c.green },
      GitSignsChange = { fg = c.blue },
      GitSignsChangedelete = { fg = c.blue },
      GitSignsDelete = { fg = c.red },
      GitSignsTopdelete = { fg = c.red },
      GitSignsUntracked = { fg = c.green },
    }
  end,
  integrations = {
    gitsigns = true,
    native_lsp = { enabled = true },
    telescope = { enabled = true },
    treesitter = true,
    which_key = true,
    mason = true,
    dap = true,
    dap_ui = true,
  },
}

vim.cmd.colorscheme 'catppuccin'

-- thicker separator glyph than the default thin line
vim.opt.fillchars:append { vert = '│', horiz = '─' }

-- cursorline only in the focused window
local cursorline_group = vim.api.nvim_create_augroup('kroka-cursorline', { clear = true })

vim.api.nvim_create_autocmd({ 'WinEnter', 'BufWinEnter' }, {
  group = cursorline_group,
  callback = function()
    if vim.bo.buftype == '' then
      vim.wo.cursorline = true
    end
  end,
})

vim.api.nvim_create_autocmd('WinLeave', {
  group = cursorline_group,
  callback = function()
    vim.wo.cursorline = false
  end,
})
