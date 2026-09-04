-- Lazygit in a float; the binary does all the work, this only hosts it
local M = {}

local function open_float(buf)
  local width = math.floor(vim.o.columns * 0.9)
  local height = math.floor(vim.o.lines * 0.9)

  return vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = 'minimal',
    border = 'rounded',
  })
end

function M.open()
  if vim.fn.executable 'lazygit' == 0 then
    vim.notify('lazygit is not installed', vim.log.levels.ERROR)
    return
  end

  local root = vim.fs.root(0, '.git')
  if not root then
    vim.notify('Not inside a git repository', vim.log.levels.WARN)
    return
  end

  local buf = vim.api.nvim_create_buf(false, true)
  local win = open_float(buf)

  -- lazygit owns every key while it runs, so shed the global terminal-mode maps
  for _, lhs in ipairs { '<Esc><Esc>', '<C-q>', '<C-h>', '<C-j>', '<C-k>', '<C-l>' } do
    vim.keymap.set('t', lhs, '<Nop>', { buffer = buf })
  end

  vim.fn.jobstart({ 'lazygit' }, {
    term = true,
    cwd = root,
    on_exit = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
      if vim.api.nvim_buf_is_valid(buf) then
        vim.api.nvim_buf_delete(buf, { force = true })
      end
      -- lazygit may have rewritten files on disk
      vim.cmd 'checktime'
    end,
  })

  vim.cmd 'startinsert'
end

return M
