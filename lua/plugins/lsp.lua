-- lsp.lua
-- Neovim 0.12+ 原生 LSP 配置

return {
  {
    "williamboman/mason.nvim",
    config = function()
      require("mason").setup()
    end,
  },

  {
    "williamboman/mason-lspconfig.nvim",
    dependencies = { "williamboman/mason.nvim" },
    config = function()
      require("mason-lspconfig").setup({
        ensure_installed = { "gopls", "pyright", "lua_ls","rust_analyzer" },
      })
    end,
  },

  {
    "neovim/nvim-lspconfig",
    dependencies = {
      "williamboman/mason-lspconfig.nvim",
      "hrsh7th/cmp-nvim-lsp",
    },
    config = function()
      -- cmp-nvim-lsp 默认已经包含 semantic tokens 的 capabilities
      local capabilities = require("cmp_nvim_lsp").default_capabilities()

      -- hover 异步创建完成后进入浮窗，再按 Ctrl+f 关闭。
      vim.api.nvim_create_autocmd("WinNew", {
        group = vim.api.nvim_create_augroup("UserLspHoverFocus", { clear = true }),
        callback = function()
          local win = vim.api.nvim_get_current_win()
          vim.schedule(function()
            if vim.api.nvim_win_is_valid(win) and vim.w[win]["textDocument/hover"] then
              vim.api.nvim_set_current_win(win)
            end
          end)
        end,
      })
      vim.api.nvim_create_autocmd("WinEnter", {
        group = vim.api.nvim_create_augroup("UserLspHover", { clear = true }),
        callback = function()
          local win = vim.api.nvim_get_current_win()
          if vim.api.nvim_win_get_config(win).relative == ""
            or not vim.w[win]["textDocument/hover"] then
            return
          end
          vim.keymap.set("n", "<C-f>", function()
            if vim.api.nvim_win_is_valid(win) then
              vim.api.nvim_win_close(win, true)
            end
          end, {
            buffer = vim.api.nvim_win_get_buf(win),
            silent = true,
            nowait = true,
            desc = "Close hover",
          })
        end,
      })

      -- 查找引用时不包含声明；若只有一个结果则直接跳转，多个结果再打开列表。
      local function smart_references()
        vim.lsp.buf.references({ includeDeclaration = false }, {
          on_list = function(options)
            local items = options.items or {}

            if #items == 0 then
              vim.notify("No references found", vim.log.levels.INFO)
              return
            end

            if #items == 1 then
              local item = items[1]
              local target_buf = vim.fn.bufadd(item.filename)
              vim.fn.bufload(target_buf)

              -- 把当前位置加入跳转列表，以便用 <C-o> 返回。
              vim.cmd("normal! m'")
              vim.api.nvim_win_set_buf(0, target_buf)
              vim.api.nvim_win_set_cursor(0, { item.lnum, math.max(item.col - 1, 0) })
              vim.cmd("normal! zv")
              return
            end

            vim.fn.setqflist({}, " ", options)
            vim.cmd("copen")

            -- 引用结果只作为临时选择窗口：回车跳转后立即关闭列表。
            -- 映射仅绑定到本次 quickfix buffer，不影响其他窗口。
            vim.keymap.set("n", "<CR>", function()
              vim.cmd(vim.fn.line(".") .. "cc")
              vim.cmd("cclose")
            end, {
              buffer = 0,
              silent = true,
              desc = "Jump to reference and close results",
            })
          end,
        })
      end

      -- ========== LspAttach：按键映射 ==========
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("UserLspConfig", { clear = true }),
        callback = function(args)
          local bufnr = args.buf
          local client = vim.lsp.get_client_by_id(args.data.client_id)
          if not client then return end

          local map = function(mode, lhs, rhs, desc)
            vim.keymap.set(mode, lhs, rhs, {
              buffer = bufnr,
              silent = true,
              desc = desc,
            })
          end

          map("n", "gd", vim.lsp.buf.definition, "Go to Definition")
          map("n", "gD", vim.lsp.buf.declaration, "Go to Declaration")
          map("n", "grr", smart_references, "Go to References")
          map("n", "<C-f>", vim.lsp.buf.hover, "Hover")
          map("n", "<leader>rn", vim.lsp.buf.rename, "Rename")
          map("n", "<leader>ca", vim.lsp.buf.code_action, "Code Action")
          -- map("n", "<leader>e", vim.diagnostic.open_float, "Line Diagnostic")

          -- Go 保存前只使用 gopls 格式化，其他文件类型不受影响。
          if vim.bo[bufnr].filetype == "go"
            and client.name == "gopls"
            and client:supports_method("textDocument/formatting") then
            local format_group = vim.api.nvim_create_augroup("UserGoplsFormat_" .. bufnr, { clear = true })
            vim.api.nvim_create_autocmd("BufWritePre", {
              group = format_group,
              buffer = bufnr,
              callback = function()
                vim.lsp.buf.format({
                  bufnr = bufnr,
                  async = false,
                  filter = function(format_client)
                    return format_client.name == "gopls"
                  end,
                })
              end,
            })
          end

          -- 光标停在符号上时，高亮当前符号及文档内的其他引用。
          if client:supports_method("textDocument/documentHighlight") then
            local highlight_group = vim.api.nvim_create_augroup("LspDocumentHighlight_" .. bufnr, { clear = true })

            vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
              group = highlight_group,
              buffer = bufnr,
              callback = function()
                vim.lsp.buf.document_highlight()
                -- LSP 请求是异步的；Rust Analyzer 处理大文件时可能稍慢，
                -- 分阶段刷新以确保引用 extmark 返回后能投影到滚动条。
                for _, delay in ipairs({ 80, 200, 500, 1000 }) do
                  vim.defer_fn(function()
                    if _G.refresh_lsp_reference_scrollbar then
                      _G.refresh_lsp_reference_scrollbar(bufnr)
                    end
                  end, delay)
                end
              end,
            })

            vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
              group = highlight_group,
              buffer = bufnr,
              callback = function()
                vim.lsp.buf.clear_references()
                if _G.refresh_lsp_reference_scrollbar then
                  _G.refresh_lsp_reference_scrollbar(bufnr)
                end
              end,
            })

            vim.api.nvim_create_autocmd("LspDetach", {
              group = highlight_group,
              buffer = bufnr,
              callback = function(detach_args)
                vim.lsp.buf.clear_references()
                vim.api.nvim_clear_autocmds({
                  group = highlight_group,
                  buffer = detach_args.buf,
                })
              end,
            })
          end
        end,
      })

      -- ========== Go ==========
      -- 关键修正：semanticTokens 直接放在 gopls 下，不是 ui.semanticTokens
      vim.lsp.config("gopls", {
        capabilities = capabilities,
        settings = {
          gopls = {
            semanticTokens = true,        -- ← 直接这里开，不要套 ui = {}
            analyses = {
              unusedparams = true,
              shadow = true,
            },
            staticcheck = true,
            gofumpt = true,
          },
        },
      })

      -- ========== Python ==========
      -- pyright langserver 忽略 LSP settings 里的 venvPath/venv，只认 pythonPath。
      -- 优先用启动目录下的 .venv，其次是当前激活的虚拟环境。
      local venv_dir = vim.env.VIRTUAL_ENV
      if not venv_dir and vim.fn.executable(vim.fn.getcwd() .. "/.venv/bin/python") == 1 then
        venv_dir = vim.fn.getcwd() .. "/.venv"
      end
      vim.lsp.config("pyright", {
        capabilities = capabilities,
        settings = {
          python = {
            pythonPath = venv_dir and (venv_dir .. "/bin/python") or nil,
            analysis = {
              diagnosticMode = "workspace",
            },
          },
        },
      })


      -- ========== Rust ==========
      vim.lsp.config("rust_analyzer", {
        capabilities = capabilities,
        settings = {
          ["rust-analyzer"] = {
            completion = {
              -- 补全函数时只添加括号，不自动生成并选中参数名占位符。
              callable = { snippets = "add_parentheses" },
            },
          },
        },
      })

      -- ========== Lua ==========
      vim.lsp.config("lua_ls", {
        capabilities = capabilities,
        settings = {
          Lua = {
            runtime = { version = "LuaJIT" },
            workspace = {
              checkThirdParty = false,
              library = {
                vim.env.VIMRUNTIME,
                "${3rd}/luv/library",
              },
            },
          },
        },
      })
    end,
  },
}
