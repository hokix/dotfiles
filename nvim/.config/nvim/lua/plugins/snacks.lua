local function gitlab_url_patterns()
  local patterns = {}
  for _, name in ipairs({ "GITLAB_HOST", "GITLAB_URL" }) do
    local raw = vim.env[name]
    if raw and raw ~= "" then
      for entry in raw:gmatch("[^,%s]+") do
        local host = entry:gsub("^https?://", ""):gsub("/.*$", ""):gsub(":%d+$", "")
        if host ~= "" then
          patterns[vim.pesc(host)] = {
            branch = "/-/tree/{branch}",
            file = "/-/blob/{branch}/{file}#L{line_start}-{line_end}",
            permalink = "/-/blob/{commit}/{file}#L{line_start}-{line_end}",
            commit = "/-/commit/{commit}",
          }
        end
      end
    end
  end
  return next(patterns) and patterns or nil
end

local gitlab_patterns = gitlab_url_patterns()

return {
  {
    "folke/snacks.nvim",
    optional = true,
    opts = {
      scroll = { enabled = false },
      image = {
        enabled = true,
      },
      gitbrowse = gitlab_patterns and {
        url_patterns = gitlab_patterns,
      } or nil,
      picker = {
        sources = {
          files = {
            hidden = true,
            ignored = false,
          },
          grep = {
            hidden = true,
            ignored = false,
          },
          explorer = {
            hidden = true,
            ignored = true,
          },
        },
      },
    },
    keys = {
      {
        "<leader><space>",
        function()
          Snacks.picker.smart()
        end,
        desc = "Smart Find Files",
      },
      {
        "<leader>gR",
        function()
          Snacks.picker.git_branches()
        end,
        desc = "Git Branches",
      },
      {
        "<leader>gi",
        function()
          require("custom.gitlab.issues").open({ state = "opened" })
        end,
        desc = "Issues (open)",
      },
      {
        "<leader>gI",
        function()
          require("custom.gitlab.issues").open({ state = "all" })
        end,
        desc = "Issues (all)",
      },
      {
        "<leader>gp",
        function()
          require("custom.gitlab.mrs").open({ state = "opened" })
        end,
        desc = "Pull/Merge Requests (open)",
      },
      {
        "<leader>gP",
        function()
          require("custom.gitlab.mrs").open({ state = "all" })
        end,
        desc = "Pull/Merge Requests (all)",
      },
    },
  },
}
