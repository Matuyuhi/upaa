-- One time only (#741): underlines of every kind with a color of their own, a diagnostic and a misspelled word as Neovim
-- marks them by itself. Nothing else is set, so Neovim finds out what the terminal can do as it does for anyone.
vim.o.spell = true
local own = {
  { 'curl', { undercurl = true, sp = '#ff0000' } },
  { 'under', { underline = true, sp = '#00ff00' } },
  { 'double', { underdouble = true, sp = '#0000ff' } },
  { 'dotted', { underdotted = true, sp = '#ffff00' } },
  { 'dashed', { underdashed = true, sp = '#ff00ff' } },
  { 'none', { undercurl = true } },
}
vim.api.nvim_create_autocmd('VimEnter', { callback = function()
  local space = vim.api.nvim_create_namespace('look')
  for i, one in ipairs(own) do
    vim.api.nvim_set_hl(0, 'Look' .. one[1], one[2])
    vim.api.nvim_buf_set_extmark(0, space, i - 1, 0, { end_col = 6, hl_group = 'Look' .. one[1] })
  end
  vim.diagnostic.set(vim.api.nvim_create_namespace('errors'), 0, {
    { lnum = 6, col = 10, end_col = 19, severity = vim.diagnostic.severity.ERROR, message = 'undefined' },
  })
  -- Goes on writing for 2 seconds, so that the picture is not taken before Neovim is ready.
  local ticks, timer = 0, vim.uv.new_timer()
  timer:start(0, 100, vim.schedule_wrap(function()
    ticks = ticks + 1
    vim.o.statusline = 'look ' .. ticks
    if ticks < 20 then return end
    timer:stop()
    local lines = { 'TERM ' .. vim.env.TERM, 'termguicolors ' .. tostring(vim.o.termguicolors), 'background ' .. vim.o.background }
    for _, name in ipairs({ 'DiagnosticUnderlineError', 'SpellBad' }) do
      lines[#lines + 1] = name .. ' ' .. vim.inspect(vim.api.nvim_get_hl(0, { name = name, link = false })):gsub('%s+', ' ')
    end
    vim.fn.writefile(lines, vim.env.LOOK_REPORT)
  end))
end })
