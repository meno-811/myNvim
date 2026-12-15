-- 原生快捷键；Leader 必须在插件管理器启动前设置。
vim.g.mapleader = " "
vim.g.maplocalleader = " "

local map = vim.keymap.set

-- 文件树不参与窗口循环；从普通窗口循环时也跳过 Claude。
for _, lhs in ipairs { "<C-w>w", "<C-w><C-w>" } do
    map("n", lhs, function()
        local from_claude = vim.b.claude_code
        local start = vim.api.nvim_get_current_win()
        for _ = 1, #vim.api.nvim_tabpage_list_wins(0) do
            vim.cmd("wincmd w")
            if vim.api.nvim_get_current_win() == start then return end
            if vim.bo.filetype ~= "neo-tree" and (from_claude or not vim.b.claude_code) then return end
        end
    end, { silent = true, desc = "切换到下一个窗口（跳过文件树和 Claude）" })
end

-- Leader 只触发显式配置的组合键。先吞掉未配置的可打印字符，后续实际映射会覆盖对应项；
-- 这样按下 <Leader>i 不会回退执行 i，<Leader>a 等前缀超时也不会执行 a。
map({ "n", "x" }, "<leader><Space>", "<Nop>", { silent = true })
for code = 33, 126 do
    local key = string.char(code)
    -- "<" 在映射左侧需要使用按键记法，避免被当成特殊键名称的开头。
    if key == "<" then key = "<lt>" end
    map({ "n", "x" }, "<leader>" .. key, "<Nop>", { silent = true })
end

-- 跳转到文件编辑区：有浮窗时优先取最上层浮窗；否则跳过文件树和 Claude Code，
-- 多个编辑窗口时取左上角那个。
map("n", "<leader>r", function()
    local float_win, float_z
    local best_win, best_row, best_col
    for _, winid in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local config = vim.api.nvim_win_get_config(winid)
        if config.relative ~= "" then
            local z = tonumber(config.zindex) or 0
            if config.hide ~= true and config.focusable ~= false
                and (not float_win or z >= float_z) then
                float_win, float_z = winid, z
            end
        else
            local buf = vim.api.nvim_win_get_buf(winid)
            local ft = vim.bo[buf].filetype
            if ft ~= "neo-tree" and not vim.b[buf].claude_code then
                local pos = vim.api.nvim_win_get_position(winid)
                local row, col = pos[1], pos[2]
                if not best_win
                    or row < best_row
                    or (row == best_row and col < best_col) then
                    best_win, best_row, best_col = winid, row, col
                end
            end
        end
    end
    local target = float_win or best_win
    if target then
        vim.api.nvim_set_current_win(target)
    end
end, { silent = true, desc = "跳转到文件编辑区或浮窗" })

-- Ctrl+d：打开并进入当前行诊断浮窗，再按关闭并返回。
map("n", "<C-d>", function()
    local buf, win = vim.diagnostic.open_float({ scope = "line" })
    if not buf or not win then return end
    vim.w[win].close_on_visual_yank = true
    map("n", "<C-d>", function()
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
    end, { buffer = buf, silent = true, nowait = true, desc = "Close diagnostic float" })
    vim.api.nvim_set_current_win(win)
end, { silent = true, desc = "Show line diagnostics" })

map({ "n", "v" }, "<C-s>", "<Cmd>write<CR>", { desc = "Save file" })
map("i", "<C-s>", "<Esc><Cmd>write<CR>", { desc = "Save file and leave insert mode" })
map({ "n", "x" }, "<C-a>", "ggVG", { desc = "Select all" })
map({ "n", "x" }, "<C-n>", "<C-a>", { desc = "Increment number" })
-- Ctrl+c 等同原生 y；y/yy 与 Ctrl+c 的内容都会同步到系统 + 剪贴板（见 autocmds.lua），
-- p 仍只用内部寄存器，只有 Ctrl+v 从系统剪贴板粘贴。
-- Select 模式用 <C-g> 开头，避免把可打印字符当作输入。
-- 普通模式 Ctrl+c 保留原生取消语义，不改成复制。
map("v", "<C-c>", "y", { desc = "Copy selection" })
map("s", "<C-c>", "<C-g>y", { desc = "Copy selection" })
map("n", "<C-v>", '"+p', { desc = "Paste clipboard" })
map("v", "<C-v>", '"+p', { desc = "Paste clipboard over selection" })
map("s", "<C-v>", '<C-g>"+p', { desc = "Paste clipboard over selection" })
map("i", "<C-v>", "<C-r><C-o>+", { desc = "Paste clipboard" })
map("c", "<C-v>", "<C-r>+", { desc = "Paste clipboard" })
map("t", "<C-v>", function()
    vim.api.nvim_paste(vim.fn.getreg("+"), true, -1)
end, { desc = "Paste clipboard" })
-- Ctrl+v 已改为粘贴；块选择改用原生 Ctrl+q。
map("i", "<A-i>", "<Esc>", { desc = "Leave insert mode" })
map({ "n", "i", "v", "o", "c", "t" }, "<M-`>", "<Esc>", { desc = "Escape (Termius Alt+·)" })
map("t", "<A-i>", [[<C-\><C-n>]], { desc = "Enter terminal normal mode" })
map({ "n", "i", "v" }, "<C-z>", "<Cmd>undo<CR>", { desc = "Undo" })
map({ "n", "i", "v" }, "<C-S-z>", "<Cmd>redo<CR>", { desc = "Redo" })
map("i", "<LeftMouse>", function()
    local winid = vim.fn.getmousepos().winid
    return winid ~= 0 and winid ~= vim.api.nvim_get_current_win()
        and "<Esc><LeftMouse>" or "<LeftMouse>"
end, { expr = true, desc = "Leave insert mode when clicking another window" })

-- 仅文本 buffer 在首尾行追加 Home/End 行为；其他位置保留原生移动。
for key, boundary in pairs { ["<Up>"] = "<Home>", ["<Down>"] = "<End>" } do
    map({ "n", "i", "x" }, key, function()
        if vim.bo.buftype ~= "" or vim.fn.pumvisible() == 1 then return key end
        local row = vim.fn.line "."
        if (key == "<Up>" and row == 1)
            or (key == "<Down>" and row == vim.fn.line("$")) then
            return boundary
        end
        return key
    end, {
        expr = true,
        silent = true,
        desc = key == "<Up>" and "Move up or to start of first line"
            or "Move down or to end of last line",
    })
end

map({ "n", "x" }, "<C-h>", "b", { desc = "Move to previous word" })
map({ "n", "x" }, "<C-l>", "w", { desc = "Move to next word" })
map({ "n", "x" }, "<C-k>", "{", { desc = "Move to previous paragraph" })
map({ "n", "x" }, "<C-j>", "}", { desc = "Move to next paragraph" })
map("i", "<C-l>", "<C-o>w", { desc = "Move to next word" })
map({ "n", "x", "o" }, "{", "<Nop>", { desc = "Use Ctrl+Up for previous paragraph" })
map({ "n", "x", "o" }, "}", "<Nop>", { desc = "Use Ctrl+Down for next paragraph" })
map({ "n", "x" }, "<C-Left>", "b", { desc = "Move to previous word" })
map({ "n", "x" }, "<C-Right>", "w", { desc = "Move to next word" })
map({ "n", "x" }, "<C-Up>", "{", { desc = "Move to previous paragraph" })
map({ "n", "x" }, "<C-Down>", "}", { desc = "Move to next paragraph" })
map("i", "<C-Left>", "<C-o>b", { desc = "Move to previous word" })
map("i", "<C-Right>", "<C-o>w", { desc = "Move to next word" })
map("i", "<C-Up>", "<C-o>{", { desc = "Move to previous paragraph" })
map("i", "<C-Down>", "<C-o>}", { desc = "Move to next paragraph" })

-- Select 模式下的 Shift+Ctrl+方向键与普通模式保持同一套词/段语义。
-- 原生 <C-Right>/<C-Left> 是 W/B（按空白分 WORDS），普通模式映射成了 w/b，两者距离不同；
-- <C-o> 让动作执行后仍留在 Select 模式。
map("s", "<C-S-Right>", "<C-o>w", { desc = "Extend selection by word" })
map("s", "<C-S-Left>", "<C-o>b", { desc = "Extend selection by word backward" })
map("s", "<C-S-Down>", "<C-o>}", { desc = "Extend selection by paragraph" })
map("s", "<C-S-Up>", "<C-o>{", { desc = "Extend selection by paragraph backward" })

-- 在文本窗口中让 Shift+hjkl 与 Shift+方向键一致；Neo-tree 保留自己的按键。
for key, direction in pairs {
    H = "<S-Left>", J = "<S-Down>", K = "<S-Up>", L = "<S-Right>",
} do
    map({ "n", "x", "s" }, key, function()
        return vim.bo.filetype == "neo-tree" and key or direction
    end, { expr = true, silent = true, desc = "Select with " .. direction })
end

-- Select 模式下松开 Shift 的移动键先退出选择再移动，和普通输入框一致。
-- 不用 keymodel+=stopsel：它也会让可视模式里未按 Shift 的方向键退出选择。
-- Shift+Ctrl+方向键在本块之前已有保持 Select 的映射。
for _, key in ipairs {
    "<Left>", "<Right>", "<Up>", "<Down>",
    "<Home>", "<End>", "<PageUp>", "<PageDown>",
    "<C-Left>", "<C-Right>", "<C-Up>", "<C-Down>", "<C-Home>", "<C-End>",
} do
    map("s", key, "<Esc>" .. key, { remap = true, desc = "Leave Select then move" })
end

map("i", "<Left>", function()
    return vim.fn.pumvisible() == 1 and "<Left>" or "<C-o>h"
end, { expr = true, silent = true, desc = "Move left across line boundaries" })
map("i", "<Right>", function()
    return vim.fn.pumvisible() == 1 and "<Right>" or "<C-o>l"
end, { expr = true, silent = true, desc = "Move right across line boundaries" })
