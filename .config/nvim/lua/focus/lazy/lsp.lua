return {
    "neovim/nvim-lspconfig",
    dependencies = {
        "stevearc/conform.nvim",
        "williamboman/mason.nvim",
        "williamboman/mason-lspconfig.nvim",
        "saghen/blink.cmp",
    },

    config = function()
        require("mason").setup()
        vim.lsp.config('*', {
            capabilities = require('blink.cmp').get_lsp_capabilities(),
        })

        require("mason-lspconfig").setup({
            ensure_installed = { "lua_ls" }, -- Add others here like "gopls", "rust_analyzer"
            -- handlers = {
            --     -- The default handler: runs for every installed server
            --     function(server_name)
            --         vim.lsp.enable(server_name)
            --     end,
            --
            --     -- You can still add custom overrides here if needed, e.g.:
            --     -- ["lua_ls"] = function()
            --     --     vim.lsp.config('lua_ls', { settings = { ... } })
            --     --     vim.lsp.enable('lua_ls')
            --     -- end,
            -- }
        })

        vim.diagnostic.config({
            update_in_insert = true,
            virtual_text = false,
            underline = false,
            float = {
                focusable = false,
                style = "minimal",
                border = "rounded",
                source = "always",
                header = "",
                prefix = "",
            },
        })

        -- LSP Toggle functionality
        vim.g.focus_lsp_enabled = vim.g.focus_lsp_enabled ~= false

        local lsp_block_group = vim.api.nvim_create_augroup("FocusLSPBlock", { clear = true })
        vim.api.nvim_create_autocmd("LspAttach", {
            group = lsp_block_group,
            callback = function(args)
                if vim.g.focus_lsp_enabled == false then
                    local client = vim.lsp.get_client_by_id(args.data.client_id)
                    if client then
                        vim.lsp.stop_client(client.id)
                    end
                end
            end,
        })

        local function toggle_lsp()
            if vim.g.focus_lsp_enabled then
                vim.g.focus_lsp_enabled = false

                local clients = vim.lsp.get_active_clients()
                if #clients > 0 then
                    for _, client in ipairs(clients) do
                        vim.lsp.stop_client(client.id)
                    end
                end

                vim.diagnostic.reset()
                vim.diagnostic.hide()

                vim.cmd('sign unplace *')

                print("LSP disabled")
            else
                vim.g.focus_lsp_enabled = true

                local ft = vim.bo.filetype
                if ft and ft ~= "" then
                    vim.cmd("doautocmd FileType " .. ft)
                end

                print("LSP enabled")
            end
        end

        vim.keymap.set("n", "<leader>tl", toggle_lsp, { desc = "Toggle LSP on/off" })
    end

}
