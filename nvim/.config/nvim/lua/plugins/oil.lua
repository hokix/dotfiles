local detail = false

return {
  {
    "stevearc/oil.nvim",
    dependencies = { { "nvim-mini/mini.icons", opts = {} } },
    ---@module 'oil'
    ---@type oil.SetupOpts
    opts = {
      -- columns = {
      --   "permissions",
      --   "mtime",
      --   "icon",
      -- },
      -- view_options = {
      --   show_hidden = true,
      -- },

      float = {
        padding = 5,
      },
      keymaps = {
        ["gd"] = {
          desc = "Toggle file detail view",
          callback = function()
            detail = not detail
            if detail then
              require("oil").set_columns({ "icon", "permissions", "size", "mtime" })
            else
              require("oil").set_columns({ "icon" })
            end
          end,
        },
      },
    },
    keys = { { "-", "<cmd>Oil --float<cr>", desc = "Open parent directory" } },
    init = function()
      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("oil_snacks_rename", { clear = true }),
        pattern = "OilActionsPost",
        callback = function(event)
          if not event.data or event.data.err then
            return
          end
          local ok, util = pcall(require, "oil.util")
          if not ok or not (Snacks and Snacks.rename) then
            return
          end
          for _, action in ipairs(event.data.actions or {}) do
            if action.type == "move" then
              local src_scheme, src_path = util.parse_url(action.src_url)
              local dest_scheme, dest_path = util.parse_url(action.dest_url)
              if src_scheme == "oil://" and dest_scheme == "oil://" and src_path and dest_path then
                Snacks.rename.on_rename_file(src_path, dest_path)
              end
            end
          end
        end,
      })
    end,
    lazy = false,
  },
  {
    "benomahony/oil-git.nvim",
    dependencies = { "stevearc/oil.nvim" },
  },
  {
    "JezerM/oil-lsp-diagnostics.nvim",
    dependencies = { "stevearc/oil.nvim" },
  },
}
