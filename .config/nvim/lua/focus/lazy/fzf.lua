return {
    {
        "ibhagwan/fzf-lua",
        -- optional for icon support
        dependencies = { "nvim-tree/nvim-web-devicons" },
        config = function()
            local fzf = require('fzf-lua')
            require 'fzf-lua'.setup {
                keymap = {
                    fzf = {
                        ["ctrl-q"] = "select-all+accept",
                    }
                },
            }
            vim.keymap.set('n', '<leader>ff', ':FzfLua ', {})
            vim.keymap.set('n', '<leader>pf', function() fzf.files() end, {})
            vim.keymap.set('n', '<leader>pt', function() fzf.git_files() end, {})
            vim.keymap.set('n', '<leader>pb', function() fzf.buffers() end, {})
            vim.keymap.set('n', '<leader>/', function() fzf.grep_curbuf() end, {})
            vim.keymap.set('n', '<leader>gw', function() fzf.grep_cword() end, {})
            vim.keymap.set('n', '<leader>pd', function() fzf.diagnostics_workspace() end, {})
            vim.keymap.set('n', '<leader>fd', function() fzf.diagnostics_document() end, {})
            vim.keymap.set('n', '<leader>ps', function() fzf.live_grep() end, {})
            vim.keymap.set('n', '<leader>pq', function() fzf.quickfix() end, {})
            vim.keymap.set('n', '<leader>gq', function() fzf.grep_quickfix() end, {})
            vim.keymap.set('n', '<leader>ph', function() fzf.helptags() end, {})
            vim.keymap.set('n', '<leader>sn', function()
                fzf.files { cwd = vim.fn.stdpath 'config' }
            end)
        end
    }
}
