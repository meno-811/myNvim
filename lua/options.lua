-- SSH 中通过终端的 OSC 52 协议写入本机剪贴板。
if vim.env.SSH_TTY or vim.env.SSH_CONNECTION then
    vim.g.clipboard = "osc52"
end
-- 原生编辑器选项，不依赖插件。
local options = {
    number = true,
    relativenumber = true,
    cursorline = true,
    signcolumn = "yes",
    termguicolors = true,
    scrolloff = 8,
    updatetime = 300,
    expandtab = true,
    tabstop = 4,
    shiftwidth = 4,
    smartindent = true,
    ignorecase = true,
    smartcase = true,
    incsearch = true,
    keymodel = "startsel",
    selectmode = "key",
    -- 块选择时允许光标越过短行行尾；其他模式仍保留左右键跨行。
    virtualedit = "block,onemore",
    whichwrap = "b,s,<,>,h,l",
    mouse = "a",
    -- 垂直分屏时把新窗口放在当前窗口右侧。
    splitright = true,
    -- y/yy 与 Ctrl+c 同步写入系统剪贴板，p 只用内部寄存器；'clipboard' 保持关闭。
}

for name, value in pairs(options) do
    vim.opt[name] = value
end
