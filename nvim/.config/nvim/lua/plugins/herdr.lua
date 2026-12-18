local in_tmux = (vim.env.TMUX or "") ~= ""
local in_herdr = (vim.env.HERDR_PANE_ID or "") ~= ""

return {
  {
    "aimdevlee/herdr-nvim-nav",
    cond = in_herdr and not in_tmux,
    config = function()
      require("herdr-nvim-nav").setup({
        keymaps = { -- lhs list per direction; {} disables a direction
          left = { "<C-h>", "<C-Left>" },
          down = { "<C-j>", "<C-Down>" },
          up = { "<C-k>", "<C-Up>" },
          right = { "<C-l>", "<C-Right>" },
        },
      })
    end,
  },
}
