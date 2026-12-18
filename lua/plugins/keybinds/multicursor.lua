--- Mappings for the built-in multiple cursors, see `:help multicursor`
local M = {}

local namespace = vim.api.nvim_create_namespace('nvim.multicursor')
local is_from_insert = false

--- @param buffer integer
local function has_cursors(buffer)
    return #vim.api.nvim_buf_get_extmarks(buffer, namespace, 0, -1, { limit = 1 }) > 0
end

--- Both ends of the selection start where Insert mode stopped, which may be past the end of the line
--- @return string keys that start the selections
local function start_at_insert()
    local is_at_line_start = vim.fn.col('.') == 1
    for _, cursor in ipairs(vim.api.nvim_buf_get_extmarks(0, namespace, 0, -1, {})) do
        is_at_line_start = is_at_line_start or cursor[3] == 0
    end
    -- <ESC> moves a cursor one to the left, except at the start of a line. `.` repeats these keys,
    -- so the jump to the mark is only for cursors that differ in this.
    return is_at_line_start and '<ESC>v`^o`^' or '<ESC>vlol'
end

--- Keys that stop the selections and return to Insert mode
--- @param key string pressed in Insert mode afterwards
local function resume_insert(key)
    return function()
        local is_past_end = vim.fn.col('.') >= vim.fn.col('$')
        return '<ESC>' .. (is_past_end and 'a' or 'i') .. key
    end
end

-- `i` and `a` insert before and after each selection.
-- Neovim's default mappings `in` and `an` match when both keys arrive at once, so they are included.
-- The mapping defined last is checked first: `i` and `a` follow them so that they run immediately.
local visual_keys = {
    { 'in', '<ESC>`<lt>in' },
    { 'an', '<ESC>`>an' },
    { 'i', '<ESC>`<lt>i' },
    { 'a', '<ESC>`>a' },
}

-- A selection started in Insert mode returns to Insert mode, as it does with one cursor
local insert_visual_keys = {
    { 'd', 'c' },
    { 'x', 'c' },
    { '<BS>', '"_c' },
    { '<Del>', '"_c' },
    { 'y', 'yi' },
    { '<ESC>', resume_insert('') },
}

-- Neovim does not replay the selections that 'keymodel' starts and stops at the other cursors.
-- These keys start, extend and stop them explicitly.
for key, motion in pairs({ Left = 'h', Right = 'l', Up = 'k', Down = 'j', Home = '0', End = '$' }) do
    local move, extend = '<' .. key .. '>', '<S-' .. key .. '>'
    table.insert(visual_keys, { move, '<ESC>' .. move })
    table.insert(visual_keys, { extend, motion })
    table.insert(insert_visual_keys, { move, resume_insert(move) })

    vim.keymap.set('n', extend, function() return has_cursors(0) and 'v' .. motion or extend end,
        { expr = true, desc = "Multi Cursor: Start Selections" })
    vim.keymap.set('i', extend, function()
        if not has_cursors(0) then return extend end
        is_from_insert = true
        return start_at_insert() .. motion
    end, { expr = true, desc = "Multi Cursor: Start Selections" })
end

--- `nowait` takes priority over longer mappings only when local to the buffer
--- @param buffer integer
--- @param mappings table[]
local function map_visual(buffer, mappings)
    for _, mapping in ipairs(mappings) do
        vim.keymap.set('x', mapping[1], mapping[2], {
            buffer = buffer,
            nowait = true,
            expr = type(mapping[2]) == 'function',
            desc = "Multi Cursor: Act On Selections"
        })
    end
end

-- With one cursor these keys work as usual, for example `i` and `a` start a text object
vim.api.nvim_create_autocmd('ModeChanged', {
    group = vim.api.nvim_create_augroup('multicursor_visual', {}),
    pattern = '[^vV\22]*:[vV\22]*',
    callback = function(event)
        if vim.v.cascading then return end
        for _, mappings in ipairs({ visual_keys, insert_visual_keys }) do
            for _, mapping in ipairs(mappings) do
                pcall(vim.keymap.del, 'x', mapping[1], { buffer = event.buf })
            end
        end
        if has_cursors(event.buf) then
            map_visual(event.buf, visual_keys)
            if is_from_insert then map_visual(event.buf, insert_visual_keys) end
        end
        is_from_insert = false
    end
})

--- Searches for the selected text
local function search_selection()
    local lines = vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = vim.fn.mode() })
    local text = vim.fn.escape(table.concat(lines, '\n'), '\\'):gsub('\n', '\\n')
    -- A whole-word search for the same text stays in use, so the next match is also a whole word
    if vim.fn.getreg('/') ~= '\\<' .. text .. '\\>' then vim.fn.setreg('/', '\\V' .. text) end
end

--- Leaves a cursor on the selected match and selects the next one
function M.select_next_match()
    search_selection()
    vim.cmd.normal({ 'zqn', bang = true })
    local selection_end = vim.fn.getpos("'>")
    vim.fn.cursor(selection_end[2], selection_end[3])
    vim.fn.search(vim.fn.getreg('/'))
    vim.cmd.normal({ vim.keycode('gn<ESC>gvzqn'), bang = true })
    -- Only typed or fed keys replay at the other cursors, so the final selection is fed
    vim.api.nvim_feedkeys('2Q1q=gv', 'n', false)
end

--- @return string keys for an `expr` mapping
function M.select_all_matches()
    search_selection()
    return '<ESC>zqn2Q1q=gv'
end

--- @return string keys for an `expr` mapping
function M.add_cursor_above()
    return vim.fn.line('.') > 1 and '<ESC>2q=1Qk1q=' or ''
end

--- @return string keys for an `expr` mapping
function M.add_cursor_below()
    return vim.fn.line('.') < vim.fn.line('$') and '<ESC>2q=1Qj1q=' or ''
end

--- @return string keys for an `expr` mapping
function M.clear_cursors()
    vim.api.nvim_buf_clear_namespace(0, namespace, 0, -1)
    return '<ESC>'
end

return M
