-- Git related plugins
return {
  {
    "lewis6991/gitsigns.nvim",
    optional = true,
    opts = {
      current_line_blame = true,
      current_line_blame_opts = {
        delay = 200,
        ignore_whitespace = true,
      },
      current_line_blame_formatter = "  <author>, <author_time:%Y-%m-%d> - <summary>",
    },
    lazy = true,
  },
  {
    -- "sindrets/diffview.nvim",
    "dlyongemallo/diffview-plus.nvim",
    lazy = true,
    cmd = {
      "DiffviewOpen",
      "DiffviewFileHistory",
    },
    opts = {
      enhanced_diff_hl = true,
    },
  },
  {
    "harrisoncramer/gitlab.nvim",
    event = "VeryLazy",
    dependencies = {
      "MunifTanjim/nui.nvim",
      "dlyongemallo/diffview-plus.nvim",
    },
    build = function()
      require("gitlab.server").build(true)
    end,
    opts = function()
      local function extract_host(raw)
        if not raw or raw == "" then
          return nil
        end
        local entry = raw:match("[^,%s]+")
        if not entry then
          return nil
        end
        -- Handle git@host:path, ssh://git@host:port/path, https://host:port/path, or bare host
        local host = entry:gsub("^https?://", ""):gsub("^ssh://", ""):gsub("^[^/@]+@", ""):gsub("[:/].*$", "")
        return host ~= "" and host or nil
      end

      return {
        keymaps = {
          global = {
            add_assignee = "<leader>gmaa",
            delete_assignee = "<leader>gmad",
            add_label = "<leader>gmla",
            delete_label = "<leader>gmld",
            add_reviewer = "<leader>gmra",
            delete_reviewer = "<leader>gmrd",
            approve = "<leader>gmA",
            revoke = "<leader>gmR",
            merge = "<leader>gmM",
            set_auto_merge = "<leader>gmm",
            rebase = "<leader>gmrr",
            rebase_skip_ci = "<leader>gmrs",
            rebase_force = "<leader>gmrf",
            create_mr = "<leader>gmC",
            choose_merge_request = "<leader>gmc",
            start_review = "<leader>gmS",
            reload_review = "<leader>gm<C-R>",
            close_review = "<leader>gmQ",
            summary = "<leader>gms",
            copy_mr_url = "<leader>gmu",
            open_in_browser = "<leader>gmo",
            create_note = "<leader>gmn",
            pipeline = "<leader>gmp",
            toggle_discussions = "<leader>gmd",
            toggle_draft_mode = "<leader>gmD",
            publish_all_drafts = "<leader>gmP",
          },
        },
        auth_provider = function()
          local state = require("gitlab.state")
          local token, url, err = state.default_auth_provider()
          if token and token ~= "" then
            if (not url or url == "") and vim.env.GITLAB_HOST and vim.env.GITLAB_HOST ~= "" then
              local host = extract_host(vim.env.GITLAB_HOST)
              if host then
                url = "https://" .. host
              end
            end
            return token, url, err
          end

          local remote = vim.trim(vim.fn.system({ "git", "remote", "get-url", "origin" }))
          local host = (vim.v.shell_error == 0 and extract_host(remote))
            or extract_host(url)
            or extract_host(vim.env.GITLAB_HOST)
          if not host then
            return nil, nil, "Unable to determine GitLab host"
          end

          if vim.fn.executable("glab") ~= 1 then
            return nil, nil, "Missing GITLAB_TOKEN and `glab` CLI is not installed"
          end

          local glab_token = vim.trim(vim.fn.system({ "glab", "config", "get", "token", "--host", host }))
          if vim.v.shell_error ~= 0 or glab_token == "" then
            return nil, nil, ("Failed to get GitLab token from glab for host %s"):format(host)
          end

          return glab_token, (url and url ~= "") and url or ("https://" .. host), nil
        end,
      }
    end,
    config = function(_, opts)
      require("gitlab").setup(opts)

      -- Legacy GitLab (< 15.9) returns 404 for /draft_notes, which would otherwise
      -- short-circuit fetching discussions and notes.
      local draft_notes = require("gitlab.actions.draft_notes")
      local state = require("gitlab.state")
      local client = require("gitlab.client")
      draft_notes.load_draft_notes = function(on_success)
        state.discussion_tree.updating = state.discussion_tree.updating + 1
        state.load_new_state("draft_notes", function()
          state.discussion_tree.last_updated = os.time()
          state.discussion_tree.updating = state.discussion_tree.updating - 1
          on_success()
        end, function(data)
          state.discussion_tree.updating = state.discussion_tree.updating - 1
          local err_text = type(data) == "table" and ((data.error or "") .. " " .. (data.message or "")) or ""
          if err_text:find("404", 1, true) then
            state.DRAFT_NOTES = {}
            on_success()
            return
          end
          client.notify_error(data)
        end)
      end
    end,
  },
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>gm", group = "gitlab mr", icon = " " },
        { "<leader>gma", group = "assignee" },
        { "<leader>gml", group = "label" },
        { "<leader>gmr", group = "reviewer/rebase" },
      },
    },
  },
}
