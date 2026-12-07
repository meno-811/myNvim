-- 文件树插件
local function jump_directory(state, direction)
  local node, row = state.tree:get_node()
  if not node then return end
  local depth = node:get_depth()
  for line = row + direction, direction == -1 and 1 or vim.api.nvim_buf_line_count(state.bufnr), direction do
    local target = state.tree:get_node(line)
    if target and target.type == "directory" and target:get_depth() <= depth then
      require("neo-tree.ui.renderer").focus_node(state, target:get_id())
      return
    end
  end
end

local function current_node_path()
  if vim.bo.filetype ~= "neo-tree" then return "" end
  local state = require("neo-tree.sources.manager").get_state_for_window()
  local node = state and state.tree:get_node()
  return node and node:get_id() or ""
end

local function expand_vsplit_command(command)
  if vim.fn.getcmdtype() ~= ":" or vim.fn.getcmdline() ~= command then return command end
  local path = current_node_path()
  return path == "" and command or command .. " " .. vim.fn.fnameescape(path)
end

_G.neo_tree_expand_vsplit = expand_vsplit_command

return {
  "nvim-neo-tree/neo-tree.nvim", -- 插件仓库
  branch = "v3.x", -- 使用 v3.x 分支
  dependencies = {
    "nvim-lua/plenary.nvim", -- 通用工具库
    "MunifTanjim/nui.nvim", -- UI 组件库
    "nvim-tree/nvim-web-devicons", -- 文件图标
    "mrbjarksen/neo-tree-diagnostics.nvim", -- <- 放在这里
  },
  cmd = "Neotree", -- 延迟加载命令（Neotree 命令触发时加载）
  keys = {
    {
      "<leader>e",
      function()
        require("neo-tree.command").execute({ action = vim.bo.filetype == "neo-tree" and "close" or "focus" })
      end,
      desc = "Focus or Close Explorer",
    },
    {
      "<leader>o",
      function()
        -- 如果当前 buffer 是 neo-tree，则切换到上一个窗口；否则聚焦 neo-tree
        if vim.bo.filetype == "neo-tree" then
          vim.cmd("wincmd p")
        else
          vim.cmd("Neotree focus")
        end
      end,
      desc = "Toggle Explorer Focus", -- 切换侧边栏焦点
    },
  },

  opts = function()
    vim.cmd([[cnoreabbrev <expr> vs v:lua.neo_tree_expand_vsplit("vs")]])
    vim.cmd([[cnoreabbrev <expr> vsplit v:lua.neo_tree_expand_vsplit("vsplit")]])
    local git_available = vim.fn.executable("git") == 1 -- 检查系统是否有 git 可执行文件

    -- source 选择器显示项（带显示名称）
    local sources = {
      { source = "filesystem", display_name = "File" }, -- 文件系统
      { source = "buffers", display_name = "Bufs" }, -- 打开的 buffer 列表
      { source = "diagnostics", display_name = "Diag" }, -- 诊断信息
    }
    if git_available then
      -- 如果有 git，则在第三位插入 git_status 源
      table.insert(sources, 3, { source = "git_status", display_name = "Git" })
    end

    return {
      enable_git_status = git_available, -- 是否启用 git 状态
      close_if_last_window = false, -- Neo-tree 成为最后窗口时保持 Neovim 运行
      auto_clean_after_session_restore = true, -- 会话恢复后自动清理

      -- 实际启用的 sources 列表（根据 git 可用性切换）
      sources = git_available and { "filesystem", "buffers", "git_status", "diagnostics" } or { "filesystem", "buffers", "diagnostics" },

      source_selector = {
        winbar = true, -- 在 winbar 显示 source 选择器
        content_layout = "center", -- 内容居中
        sources = sources, -- 上面构建的 sources 配置
      },

      commands = {
        directory_up = function(state) jump_directory(state, -1) end,
        directory_down = function(state) jump_directory(state, 1) end,
        wrap_down = function(state)
          local row = vim.api.nvim_win_get_cursor(state.winid)[1]
          local last = vim.api.nvim_buf_line_count(state.bufnr)
          local target = state.tree:get_node(row == last and 1 or row + 1)
          if target then require("neo-tree.ui.renderer").focus_node(state, target:get_id()) end
        end,
        -- 同回车打开文件，打开后关闭文件树；目录仍只展开/折叠。
        open_close_tree = function(state)
          local node = state.tree:get_node()
          state.commands.open(state)
          if node and node.type == "file" then
            require("neo-tree.command").execute({ action = "close" })
          end
        end,
        -- 使用 Neovim 的 UI 打开文件（跨平台）
        system_open = function(state)
          vim.ui.open(state.tree:get_node():get_id())
        end,

        -- 复制路径/文件名等多种格式到系统剪贴板
        copy_selector = function(state)
          local node = state.tree:get_node()
          local filepath = node:get_id()
          local filename = node.name
          local modify = vim.fn.fnamemodify

          local vals = {
            ["BASENAME"] = modify(filename, ":r"), -- 不带扩展名的文件名
            ["EXTENSION"] = modify(filename, ":e"), -- 扩展名
            ["FILENAME"] = filename, -- 文件名
            ["PATH (CWD)"] = modify(filepath, ":."), -- 相对于当前工作目录的路径
            ["PATH (HOME)"] = modify(filepath, ":~"), -- 相对于 HOME 的路径
            ["PATH"] = filepath, -- 完整路径
            ["URI"] = vim.uri_from_fname(filepath), -- 文件 URI
          }

          -- 过滤掉空值选项
          local options = vim.tbl_filter(function(key)
            return vals[key] ~= ""
          end, vim.tbl_keys(vals))

          if vim.tbl_isempty(options) then
            vim.notify("No values to copy", vim.log.levels.WARN) -- 无可复制项时提示
            return
          end

          table.sort(options)

          -- 让用户选择要复制的项，并写入系统剪贴板（+ 寄存器）
          vim.ui.select(options, {
            prompt = "Choose value to copy:",
            format_item = function(item)
              return string.format("%s: %s", item, vals[item])
            end,
          }, function(choice)
            local result = vals[choice]
            if result then
              vim.fn.setreg("+", result) -- 写入系统剪贴板
              vim.notify("Copied: " .. result) -- 通知用户
            end
          end)
        end,
      },

      window = {
        width = 30, -- 侧边栏宽度
        mappings = {
          ["<Down>"] = "wrap_down",
          ["<C-Up>"] = "directory_up",
          ["<C-Down>"] = "directory_down",
          -- ["<BS>"] = false,
          ["<bs>"] = false,
          ["<S-CR>"] = "system_open", -- Shift+Enter 使用 system_open
          ["<C-CR>"] = "open_close_tree", -- Ctrl+Enter 打开文件后关闭文件树；回车保留文件树
          ["<space>"] = false, -- 取消空格默认映射
          ["[b"] = "prev_source", -- 切换到上一个 source
          ["]b"] = "next_source", -- 切换到下一个 source
          ["O"] = "system_open", -- 大写 O 也打开系统打开
          ["Y"] = "copy_selector", -- Y 调出复制选择器
        },
        fuzzy_finder_mappings = {
          ["<C-J>"] = "move_cursor_down", -- 模糊查找中向下移动
          ["<C-K>"] = "move_cursor_up", -- 模糊查找中向上移动
        },
      },

      filesystem = {
        follow_current_file = { enabled = true }, -- 跟随当前打开的文件
        filtered_items = { hide_gitignored = git_available ,hide_dotfiles = false,visible = true}, -- 隐藏 .gitignore 中的文件（如果有 git）
        hijack_netrw_behavior = "open_current", -- 接管 netrw 行为并打开当前目录
        use_libuv_file_watcher = vim.fn.has("win32") ~= 1, -- 非 Windows 使用 libuv 文件监听
        -- window = {mappings = {["<bs>"] = false,["<BS>"] = false}}
      },

      event_handlers = {
        {
          event = "neo_tree_buffer_enter", -- 进入 neo-tree buffer 时触发
          handler = function()
            vim.opt_local.signcolumn = "auto" -- 本地启用 signcolumn 自动显示
            vim.opt_local.foldcolumn = "0" -- 隐藏 foldcolumn
          end,
        },
      },
    }
  end,
}
