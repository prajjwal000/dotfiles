vim.g.mapleader = " "
vim.api.nvim_command('inoremap ( ()<Left>')
vim.api.nvim_command('inoremap [ []<Left>')
vim.api.nvim_command('inoremap { {}<Left>')
vim.keymap.set("n", "<leader>pv", vim.cmd.Ex)
vim.keymap.set("n", "<leader>w", ":w<CR>")
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')
vim.keymap.set({ "n", "v" }, "<leader>y", [["+y]])

vim.keymap.set("v", "J", ":m '>+1<CR>gv=gv")
vim.keymap.set("v", "K", ":m '<-2<CR>gv=gv")

vim.keymap.set('n', '<C-o>', '<C-o>zz')
vim.keymap.set('n', '<C-i>', '<C-i>zz')

vim.keymap.set("n", "<C-j>", "<cmd>cnext<CR>zz")
vim.keymap.set("n", "<C-k>", "<cmd>cprev<CR>zz")
vim.keymap.set("n", "<leader>qc", "<cmd>cclose<CR>zz")
-- vim.keymap.set("n", "<leader>l", "<cmd>lnext<CR>zz")
-- vim.keymap.set("n", "<leader>h", "<cmd>lprev<CR>zz")

vim.keymap.set("n", "<leader>x", "<cmd>!chmod +x %<CR>", { silent = true })

vim.keymap.set("n", "<leader>st", function()
    vim.cmd.vnew()
    vim.cmd.term()
    vim.cmd.wincmd("J")
    vim.api.nvim_win_set_height(0, 15)
    vim.cmd("startinsert")
end)

vim.keymap.set('n', '<leader>=', function()
    if vim.opt.wrap:get() then
        vim.opt.wrap = false
        print('Nowrap enabled')
    else
        vim.opt.wrap = true
        print('Wrap enabled')
    end
end, { desc = 'Toggle wrap/nowrap' })
