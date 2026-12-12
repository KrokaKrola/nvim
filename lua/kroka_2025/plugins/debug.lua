if vim.g.vscode then
  return
end

vim.pack.add {
  { src = 'https://github.com/mfussenegger/nvim-dap' },
  { src = 'https://github.com/nvim-neotest/nvim-nio' },
  { src = 'https://github.com/rcarriga/nvim-dap-ui' },
  { src = 'https://github.com/theHamsta/nvim-dap-virtual-text' },
  { src = 'https://github.com/jay-babu/mason-nvim-dap.nvim' },
  { src = 'https://github.com/leoluz/nvim-dap-go' },
  { src = 'https://github.com/mfussenegger/nvim-dap-python' },
}

local dap = require 'dap'
local dapui = require 'dapui'

require('mason-nvim-dap').setup {
  ensure_installed = { 'delve', 'debugpy', 'js-debug-adapter', 'codelldb' },
  automatic_installation = true,
  handlers = {},
}

dapui.setup {
  icons = { expanded = '▾', collapsed = '▸', current_frame = '*' },
  controls = {
    icons = {
      pause = '⏸',
      play = '▶',
      step_into = '⏎',
      step_over = '⏭',
      step_out = '⏮',
      step_back = 'b',
      run_last = '▶▶',
      terminate = '⏹',
      disconnect = '⏏',
    },
  },
}

require('nvim-dap-virtual-text').setup {}

vim.fn.sign_define('DapBreakpoint', { text = '●', texthl = 'DiagnosticError' })
vim.fn.sign_define('DapBreakpointCondition', { text = '◆', texthl = 'DiagnosticWarn' })
vim.fn.sign_define('DapLogPoint', { text = '◆', texthl = 'DiagnosticInfo' })
vim.fn.sign_define('DapStopped', { text = '▶', texthl = 'DiagnosticOk', linehl = 'Visual' })

local function root_of(session)
  while session and session.parent do
    session = session.parent
  end
  return session
end

-- js-debug teardown events can land seconds late (disconnect waits out a 3s
-- timeout), so only tear down UI for the run that is still current
local active_root = nil

local function teardown_ui(session)
  if active_root and root_of(session) ~= active_root then
    return
  end
  active_root = nil
  dapui.close()
  pcall(vim.keymap.del, 'n', 'q')
  require('nvim-dap-virtual-text').refresh()
end

local function stop_debugger(after_stop)
  -- hierarchy: js-debug runs a parent session; killing only the child leaves
  -- it alive and blocks the next launch
  local session = dap.session()
  dap.terminate {
    hierarchy = true,
    disconnect_args = { terminateDebuggee = true },
    on_done = function()
      teardown_ui(session)
      if after_stop then
        after_stop()
      end
    end,
  }
end

-- dap.restart() would only restart js-debug's child session
local function restart_debugger()
  if not dap.session() then
    dap.run_last()
    return
  end
  stop_debugger(dap.run_last)
end

dap.listeners.after.event_initialized['dapui_config'] = function(session)
  active_root = root_of(session)
  -- the terminal and the dap-ui panels compete for the bottom split
  require('kroka_2025.terminal').hide()
  dapui.open()
  vim.keymap.set('n', 'q', stop_debugger, { desc = 'Debug: Stop debugger' })
end
dap.listeners.before.event_terminated['dapui_config'] = teardown_ui
dap.listeners.before.event_exited['dapui_config'] = teardown_ui
-- sessions that die without terminated/exited (crashes, adapter dropouts)
dap.listeners.after.disconnect['dapui_config'] = teardown_ui

-- Pause on uncaught errors; otherwise a crashing script just ends the session
dap.defaults.fallback.exception_breakpoints = { 'uncaught' }

local function is_noise_frame(line)
  return line:find 'node:' or line:find 'node_modules' or line:find '<anonymous>$'
end

local function user_frames(stack, max)
  local frames = {}
  for line in (stack or ''):gmatch '[^\n]+' do
    if line:match '^%s*at ' and not is_noise_frame(line) then
      local cwd = vim.fn.getcwd() .. '/'
      table.insert(frames, '  ' .. vim.trim(line):gsub(vim.pesc(cwd), ''):gsub('file://', ''))
      if #frames >= max then
        break
      end
    end
  end
  return frames
end

dap.listeners.after.event_stopped['exception_message'] = function(session, body)
  if body.reason ~= 'exception' then
    return
  end
  session:request('exceptionInfo', { threadId = body.threadId }, function(err, info)
    local message = (not err and info and (info.exceptionId or info.description)) or body.text or 'unknown error'
    local stack = info and info.details and info.details.stackTrace
    local lines = vim.list_extend({ message }, user_frames(stack, 5))
    vim.notify(table.concat(lines, '\n'), vim.log.levels.ERROR, { title = 'Uncaught exception' })
  end)
end

-- Crashes before the debugger hooks in (ESM import errors etc.) only show up
-- in the debuggee's stderr, so surface it once the session ends
local crash_stderr = { chunks = {}, ended = false, timer = nil }

local function flush_crash_stderr()
  local text = table.concat(crash_stderr.chunks)
  crash_stderr.chunks = {}
  local kept = vim.tbl_filter(function(line)
    return not (line:match '^%s*at ' and is_noise_frame(line)) and not line:match '^Node%.js v'
  end, vim.split(text, '\n'))
  local cwd = vim.fn.getcwd() .. '/'
  kept = vim.tbl_map(function(line)
    return (line:gsub('file://', ''):gsub(vim.pesc(cwd), ''))
  end, kept)
  text = vim.trim((table.concat(kept, '\n'):gsub('\n\n+', '\n\n')))
  if text ~= '' then
    vim.notify(text, vim.log.levels.ERROR, { title = 'Debuggee stderr' })
  end
end

local function schedule_stderr_flush()
  if not crash_stderr.ended then
    return
  end
  if crash_stderr.timer then
    crash_stderr.timer:stop()
  end
  crash_stderr.timer = vim.defer_fn(flush_crash_stderr, 300)
end

dap.listeners.before.launch['crash_stderr'] = function()
  crash_stderr.chunks, crash_stderr.ended = {}, false
end
dap.listeners.after.event_output['crash_stderr'] = function(_, body)
  local out = body.output or ''
  if body.category ~= 'stderr' or out:match '^Debugger attached' or out:match '^Waiting for the debugger' then
    return
  end
  table.insert(crash_stderr.chunks, out)
  schedule_stderr_flush()
end
dap.listeners.after.event_terminated['crash_stderr'] = function()
  crash_stderr.ended = true
  schedule_stderr_flush()
end

-- Adapters

require('dap-go').setup()
require('dap-python').setup(vim.fn.stdpath 'data' .. '/mason/packages/debugpy/venv/bin/python')

local mason_bin = vim.fn.stdpath 'data' .. '/mason/bin/'

dap.adapters['pwa-node'] = {
  type = 'server',
  host = '127.0.0.1',
  port = '${port}',
  executable = {
    command = mason_bin .. 'js-debug-adapter',
    -- host arg: js-debug binds to ::1 by default, dap connects via 127.0.0.1
    args = { '${port}', '127.0.0.1' },
  },
}
dap.adapters['pwa-chrome'] = dap.adapters['pwa-node']

for _, lang in ipairs { 'javascript', 'typescript', 'javascriptreact', 'typescriptreact' } do
  dap.configurations[lang] = {
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch current file',
      program = '${file}',
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
      -- default console capture misses errors thrown before the debugger attaches
      outputCapture = 'std',
    },
    {
      type = 'pwa-node',
      request = 'attach',
      name = 'Attach to node process',
      processId = require('dap.utils').pick_process,
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
    },
    {
      type = 'pwa-chrome',
      request = 'launch',
      name = 'Launch Chrome (current file, needs .html)',
      file = '${file}',
      webRoot = '${workspaceFolder}',
      sourceMaps = true,
    },
    {
      type = 'pwa-chrome',
      request = 'launch',
      name = 'Launch Chrome (URL, dev server must be running)',
      url = function()
        return vim.fn.input('URL: ', 'http://localhost:48217')
      end,
      webRoot = '${workspaceFolder}',
      sourceMaps = true,
    },
  }
end

dap.adapters.codelldb = {
  type = 'server',
  port = '${port}',
  executable = {
    command = mason_bin .. 'codelldb',
    args = { '--port', '${port}' },
  },
}

-- Compiled languages need a binary with debug symbols, not the source file.
-- Build the current file into a temp binary so <leader>dd just works.
local function compile_current_file()
  local src = vim.fn.expand '%:p'
  local out = vim.fn.stdpath 'cache' .. '/dap-build/' .. vim.fn.expand '%:t:r'
  vim.fn.mkdir(vim.fn.fnamemodify(out, ':h'), 'p')

  local compiler = vim.bo.filetype == 'cpp' and 'clang++' or 'clang'
  local result = vim.system({ compiler, '-g', '-O0', src, '-o', out }, { text = true }):wait()

  if result.code ~= 0 then
    vim.notify('Compile failed:\n' .. (result.stderr or ''), vim.log.levels.ERROR)
    return dap.ABORT
  end
  return out
end

for _, lang in ipairs { 'c', 'cpp' } do
  dap.configurations[lang] = {
    {
      name = 'Build and debug current file',
      type = 'codelldb',
      request = 'launch',
      program = compile_current_file,
      cwd = '${workspaceFolder}',
      stopOnEntry = false,
      args = {},
    },
    {
      name = 'Launch existing binary',
      type = 'codelldb',
      request = 'launch',
      program = function()
        return vim.fn.input('Path to executable: ', vim.fn.getcwd() .. '/', 'file')
      end,
      cwd = '${workspaceFolder}',
      stopOnEntry = false,
    },
  }
end

dap.configurations.rust = {
  {
    name = 'Launch binary',
    type = 'codelldb',
    request = 'launch',
    program = function()
      return vim.fn.input('Path to executable: ', vim.fn.getcwd() .. '/target/debug/', 'file')
    end,
    cwd = '${workspaceFolder}',
    stopOnEntry = false,
  },
}

-- Keymaps

local nmap = function(keys, func, desc)
  vim.keymap.set('n', keys, func, { desc = 'Debug: ' .. desc })
end

nmap('<leader>db', dap.toggle_breakpoint, 'Toggle breakpoint')
nmap('<leader>dB', function()
  vim.ui.input({ prompt = 'Breakpoint condition: ' }, function(cond)
    if cond and cond ~= '' then
      dap.set_breakpoint(cond)
    end
  end)
end, 'Conditional breakpoint')
nmap('<leader>dL', function()
  vim.ui.input({ prompt = 'Log point message: ' }, function(msg)
    if msg and msg ~= '' then
      dap.set_breakpoint(nil, nil, msg)
    end
  end)
end, 'Log point')

nmap('<leader>dd', dap.continue, 'Start/continue')
nmap('<leader>dq', stop_debugger, 'Stop debugger')
nmap('<leader>dx', function()
  dap.clear_breakpoints()
  vim.notify('All breakpoints removed', vim.log.levels.INFO)
end, 'Remove all breakpoints')

nmap('<leader>di', dap.step_into, 'Step into')
nmap('<leader>do', dap.step_over, 'Step over')
nmap('<leader>dO', dap.step_out, 'Step out')
nmap('<leader>dr', restart_debugger, 'Restart')
nmap('<leader>dR', dap.repl.toggle, 'Toggle REPL')
nmap('<leader>du', dapui.toggle, 'Toggle UI')
nmap('<leader>dk', function()
  require('dapui').eval(nil, { enter = true })
end, 'Eval under cursor')

vim.keymap.set('v', '<leader>dk', function()
  require('dapui').eval(nil, { enter = true })
end, { desc = 'Debug: Eval selection' })

nmap('<F5>', dap.continue, 'Start/continue')
nmap('<F10>', dap.step_over, 'Step over')
nmap('<F11>', dap.step_into, 'Step into')
nmap('<F12>', dap.step_out, 'Step out')
