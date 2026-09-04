vim.pack.add {
  { src = 'https://github.com/stevearc/oil.nvim' },
}

require('oil').setup {
  default_file_explorer = true,
  delete_to_trash = true,
  view_options = {
    show_hidden = true,
  },
  float = {
    -- not fullscreen, so the dimmed editor stays visible around it
    padding = 4,
    max_width = 0.7,
    max_height = 0.8,
    border = 'rounded',
    win_options = {
      winblend = 0,
      winhighlight = 'Normal:NormalFloat,FloatBorder:OilFloatBorder,FloatTitle:OilFloatTitle',
    },
    get_win_title = function(winid)
      local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(winid))
      return ' ' .. vim.fn.fnamemodify((name:gsub('^oil://', '')), ':~') .. ' '
    end,
  },
  keymaps = {
    ['<C-h>'] = false,
    ['<C-l>'] = false,
    ['q'] = 'actions.close',
  },
}

vim.keymap.set('n', '-', '<cmd>Oil<CR>', { desc = 'Open parent directory' })
vim.keymap.set('n', '<leader>-', function()
  require('oil').open_float()
end, { desc = 'Open parent directory (float)' })
