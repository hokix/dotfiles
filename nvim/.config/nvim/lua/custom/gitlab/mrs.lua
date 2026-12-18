local api = require("custom.gitlab.api")
local common = require("custom.gitlab.common")

local M = {}

local TITLE = "GitLab MRs"
local detail_cache = {} ---@type table<string, table>
local preview_seq = 0

local function normalize_mr(raw, root)
  local iid = tonumber(raw.iid) or raw.iid
  local raw_state = (common.non_nil(raw.state) or "opened"):lower()
  local is_draft = common.non_nil(raw.draft) == true or common.non_nil(raw.work_in_progress) == true
  local status = (raw_state == "opened" and is_draft) and "draft" or raw_state

  local author_obj = common.non_nil(raw.author)
  local author = type(author_obj) == "table" and common.non_nil(author_obj.username) or nil
  local labels = common.normalize_labels(common.non_nil(raw.labels))
  local label_names = vim.tbl_map(function(l)
    return l.name
  end, labels)

  local milestone_obj = common.non_nil(raw.milestone)
  local milestone = type(milestone_obj) == "table" and common.non_nil(milestone_obj.title) or nil
  local desc = common.non_nil(raw.description)
  desc = type(desc) == "string" and desc:gsub("\r\n", "\n") or ""

  local source_branch = common.non_nil(raw.source_branch)
  local target_branch = common.non_nil(raw.target_branch)
  local hash = "!" .. tostring(iid)
  local title = common.non_nil(raw.title) or ""

  local search_parts = { hash, title }
  if author then
    search_parts[#search_parts + 1] = "@" .. author
  end
  if source_branch then
    search_parts[#search_parts + 1] = source_branch
  end
  if #label_names > 0 then
    search_parts[#search_parts + 1] = table.concat(label_names, " ")
  end

  return {
    root = root,
    iid = iid,
    hash = hash,
    title = title,
    description = desc,
    state = raw_state,
    status = status,
    draft = is_draft,
    author = author,
    author_display = common.format_user(author_obj),
    assignees = common.format_users(raw.assignees),
    reviewers = common.format_users(raw.reviewers),
    labels = labels,
    milestone = milestone,
    source_branch = source_branch,
    target_branch = target_branch,
    has_conflicts = common.non_nil(raw.has_conflicts) == true,
    web_url = common.non_nil(raw.web_url),
    created = common.parse_iso8601(raw.created_at),
    updated = common.parse_iso8601(raw.updated_at),
    merged = common.parse_iso8601(raw.merged_at),
    closed = common.parse_iso8601(raw.closed_at),
    text = table.concat(search_parts, " "),
    raw = raw,
  }
end

local function cache_key(item)
  return ("%s::%s"):format(item.root, tostring(item.iid))
end

local function fetch_details(item, cb, opts)
  opts = opts or {}
  local key = cache_key(item)
  local entry = detail_cache[key]
  if not opts.force and entry and entry.loaded then
    cb(entry)
    return false
  end

  if not opts.force and entry and entry.loading then
    entry.callbacks[#entry.callbacks + 1] = cb
    return true
  end

  entry = {
    loading = true,
    loaded = false,
    notes = {},
    closes_issues = {},
    callbacks = { cb },
  }
  detail_cache[key] = entry

  local pending = 2
  local function done()
    pending = pending - 1
    if pending > 0 then
      return
    end
    entry.loading = false
    entry.loaded = true
    local cbs = entry.callbacks
    entry.callbacks = {}
    for _, fn in ipairs(cbs) do
      fn(entry)
    end
  end

  local iid = tostring(item.iid)

  api.request_json(
    item.root,
    ("projects/:fullpath/merge_requests/%s/notes?sort=asc&per_page=100"):format(iid),
    function(data)
      entry.notes = common.normalize_notes(data)
      done()
    end
  )

  api.request_json(
    item.root,
    ("projects/:fullpath/merge_requests/%s/closes_issues?per_page=100"):format(iid),
    function(data)
      if type(data) == "table" then
        local issues = {}
        for _, issue in ipairs(data) do
          if type(issue) == "table" and common.non_nil(issue.iid) then
            local refs = common.non_nil(issue.references)
            local ref = type(refs) == "table"
                and (common.non_nil(refs.relative) or common.non_nil(refs.full) or common.non_nil(refs.short))
              or ("#" .. tostring(issue.iid))
            issues[#issues + 1] = {
              ref = ref,
              title = common.non_nil(issue.title) or "",
              state = (common.non_nil(issue.state) or "opened"):lower(),
              web_url = common.non_nil(issue.web_url),
            }
          end
        end
        entry.closes_issues = issues
      end
      done()
    end
  )

  return true
end

local function build_mr_lines(item, details, loading)
  local H = Snacks.picker.highlight
  local lines = {} ---@type snacks.picker.Highlight[][]

  lines[#lines + 1] = {
    { "# " .. item.title, "@markup.heading.1.markdown" },
    { " " },
    { item.hash, "SnacksPickerDimmed" },
  }
  lines[#lines + 1] = {}

  local icon = common.ICONS.mr[item.status] or common.ICONS.mr.other
  local status_text = icon .. item.status:sub(1, 1):upper() .. item.status:sub(2)
  local status_line = H.badge(status_text, common.state_hl("mr", item.status))
  if item.has_conflicts then
    H.extend(status_line, { { " " } })
    H.extend(status_line, H.badge("Conflicts", "DiagnosticError"))
  end
  common.append_prop(lines, "Status", status_line)

  if item.source_branch and item.target_branch then
    common.append_prop(lines, "Branch", {
      { item.source_branch, "@markup.link" },
      { " -> ", "@punctuation.delimiter" },
      { item.target_branch, "@markup.link" },
    })
  end

  if item.author_display then
    common.append_prop(lines, "Author", H.badge(common.ICONS.user .. item.author_display, "DiagnosticInfo"))
  end

  if #item.reviewers > 0 then
    local val = {}
    for _, reviewer in ipairs(item.reviewers) do
      H.extend(val, H.badge(reviewer, "DiagnosticWarn"))
    end
    common.append_prop(lines, "Reviewers", val)
  end

  if #item.assignees > 0 then
    local val = {}
    for _, assignee in ipairs(item.assignees) do
      H.extend(val, H.badge(assignee, "Identifier"))
    end
    common.append_prop(lines, "Assignees", val)
  end

  if #item.labels > 0 then
    local val = {}
    for _, label in ipairs(item.labels) do
      H.extend(val, H.badge(label.name, label.color or "@property"))
    end
    common.append_prop(lines, "Labels", val)
  end

  if item.milestone then
    common.append_prop(lines, "Milestone", H.badge(item.milestone, "Title"))
  end

  common.append_prop(lines, "Created", item.created and { { common.format_time(item.created), "SnacksPickerGitDate" } })
  common.append_prop(lines, "Updated", item.updated and { { common.format_time(item.updated), "SnacksPickerGitDate" } })
  common.append_prop(lines, "Merged", item.merged and { { common.format_time(item.merged), "SnacksPickerGitDate" } })
  common.append_prop(lines, "Closed", item.closed and { { common.format_time(item.closed), "SnacksPickerGitDate" } })

  if item.web_url then
    common.append_prop(lines, "URL", { { item.web_url, "@markup.link" } })
  end

  -- Description
  lines[#lines + 1] = {}
  lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
  lines[#lines + 1] = {}
  if not common.append_markdown_lines(lines, item.description) then
    lines[#lines + 1] = { { "_No description._", "Comment" } }
  end

  -- Closes Issues
  local closes = details and details.closes_issues or {}
  if #closes > 0 then
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { ("### Related Issues (%d)"):format(#closes), "@markup.heading.3.markdown" } }
    lines[#lines + 1] = {}
    for _, issue in ipairs(closes) do
      local issue_icon = common.ICONS.issue[issue.state] or common.ICONS.issue.other
      local ref_md = issue.web_url and ("[%s](%s)"):format(issue.ref, issue.web_url) or issue.ref
      lines[#lines + 1] = {
        { "- " },
        { issue_icon, common.state_hl("issue", issue.state) },
        { ref_md, "@markup.link" },
        { " " .. issue.title },
      }
    end
  end

  common.append_comments(
    lines,
    item,
    details and details.notes or {},
    loading,
    "_Loading related issues and comments..._"
  )
  return lines
end

local function render_mr(buf, item, details, loading)
  common.render_to_buf(buf, build_mr_lines(item, details, loading))
end

local function open_mr_buffer(item, action)
  if not item then
    return
  end
  local buf = common.create_named_buffer(item.root, "merge_requests", item.iid, action)

  local function load(force)
    local cached = not force and detail_cache[cache_key(item)] or nil
    if cached and cached.loaded then
      render_mr(buf, item, cached, false)
      return
    end
    render_mr(buf, item, nil, true)
    fetch_details(item, function(details)
      render_mr(buf, item, details, false)
    end, { force = force })
  end

  vim.keymap.set("n", "<a-b>", function()
    common.open_in_browser(item, TITLE)
  end, { buffer = buf, desc = "Open GitLab MR in browser" })
  vim.keymap.set({ "n", "x" }, "<leader>gB", function()
    common.open_in_browser(item, TITLE)
  end, { buffer = buf, desc = "Open GitLab MR in browser" })
  vim.keymap.set("n", "gy", function()
    common.yank_urls({ item }, TITLE)
  end, { buffer = buf, desc = "Yank GitLab MR URL" })
  vim.keymap.set({ "n", "x" }, "<leader>gY", function()
    common.yank_urls({ item }, TITLE)
  end, { buffer = buf, desc = "Yank GitLab MR URL" })
  vim.keymap.set("n", "r", function()
    load(true)
    common.notify(("Refreshing %s..."):format(item.hash), vim.log.levels.INFO, TITLE)
  end, { buffer = buf, desc = "Refresh GitLab MR" })

  load(false)
end

--- Open an MR in gitlab.nvim's review UI (mirroring choose_merge_request).
--- Falls back to read-only buffer for non-open MRs or when gitlab.nvim is unavailable.
function M.open_in_gitlab_nvim(item, action)
  if not item then
    return
  end

  if item.state ~= "opened" then
    open_mr_buffer(item, action)
    return
  end

  local ok_gl, gitlab = pcall(require, "gitlab")
  if not ok_gl then
    open_mr_buffer(item, action)
    return
  end

  local state = require("gitlab.state")
  local reviewer = require("gitlab.reviewer")
  local git = require("gitlab.git")
  local server = require("gitlab.server")

  if not state.set_plugin_configuration() then
    return
  end

  if reviewer.is_open then
    reviewer.close()
  end

  local need_switch = item.source_branch and item.source_branch ~= "" and item.source_branch ~= git.get_current_branch()
  if need_switch then
    local has_clean_tree, clean_tree_err = git.has_clean_tree()
    if clean_tree_err ~= nil then
      return
    elseif not has_clean_tree then
      common.notify(
        "Cannot switch branch when working tree has changes; stash/commit first or use <a-o> for read-only view",
        vim.log.levels.ERROR,
        TITLE
      )
      return
    end
  end

  vim.schedule(function()
    if need_switch then
      local _, branch_switch_err = git.switch_branch(item.source_branch)
      if branch_switch_err ~= nil then
        return
      end
    end

    vim.schedule(function()
      state.chosen_mr_iid = item.iid
      local open_review = function()
        if not state.settings.choose_merge_request or state.settings.choose_merge_request.open_reviewer ~= false then
          gitlab.review()
        end
      end
      if state.go_server_running then
        server.restart(open_review)
      else
        server.build_and_start(open_review)
      end
    end)
  end)
end

---@param item table
---@param picker snacks.Picker
local function format_item(item, picker)
  local a = Snacks.picker.util.align
  local H = Snacks.picker.highlight
  local ret = {} ---@type snacks.picker.Highlight[]

  local icon = common.ICONS.mr[item.status] or common.ICONS.mr.other
  ret[#ret + 1] = { a(icon, 2), common.state_hl("mr", item.status) }
  ret[#ret + 1] = { " " }
  ret[#ret + 1] = { a(item.hash, 7), "SnacksPickerDimmed" }

  item.msg = item.title
  H.extend(ret, Snacks.picker.format.commit_message(item, picker))

  if item.source_branch and item.target_branch then
    ret[#ret + 1] = { " " }
    ret[#ret + 1] = { ("[%s -> %s]"):format(item.source_branch, item.target_branch), "SnacksPickerDimmed" }
  end

  if item.author then
    ret[#ret + 1] = { " " }
    ret[#ret + 1] = { "@" .. item.author, "SnacksPickerGitAuthor" }
  end

  for _, label in ipairs(item.labels or {}) do
    ret[#ret + 1] = { " " }
    H.extend(ret, H.badge(label.name, label.color or "@property"))
  end

  return ret
end

---@param ctx snacks.picker.preview.ctx
local function preview_item(ctx)
  local item = ctx.item
  if not item then
    return
  end

  ctx.preview:reset()
  ctx.preview:set_title(("%s MR %s"):format(common.ICONS.logo, item.hash))
  ctx.preview:wo(common.BUFFER_WO)

  preview_seq = preview_seq + 1
  local seq = preview_seq
  local buf = ctx.buf
  local cached = detail_cache[cache_key(item)]
  if cached and cached.loaded then
    render_mr(buf, item, cached, false)
    return
  end

  render_mr(buf, item, nil, true)
  ctx.preview:spinner(true)

  fetch_details(item, function(details)
    if seq ~= preview_seq or ctx.preview.item ~= item or not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    ctx.preview:spinner(false)
    render_mr(buf, item, details, false)
  end)
end

local function build_list_endpoint(state, search)
  local params = {
    "state=" .. api.encode_component(state or "opened"),
    "order_by=updated_at",
    "sort=desc",
    "per_page=50",
    "with_labels_details=true",
  }
  search = common.trim(search)
  if search ~= "" then
    local iid = search:match("^!(%d+)$")
    if iid then
      params[#params + 1] = "iids[]=" .. iid
    else
      params[#params + 1] = "search=" .. api.encode_component(search)
    end
  end
  return "projects/:fullpath/merge_requests?" .. table.concat(params, "&")
end

--- Open GitLab MRs picker for a resolved git root.
---@param opts? { state?: "opened"|"closed"|"merged"|"all" }
---@param root string
function M.pick(opts, root)
  opts = opts or {}
  if vim.fn.executable("glab") ~= 1 then
    common.notify("Dependency `glab` is required. Please install it first.", vim.log.levels.WARN, TITLE)
    return
  end

  local state = opts.state or "opened"
  local Spawn = require("snacks.util.spawn")

  Snacks.picker.pick({
    title = ("%s GitLab MRs (%s)"):format(common.ICONS.logo, state),
    supports_live = true,
    live = true,
    sort = { fields = { "score:desc", "idx" } },
    finder = function(_, ctx)
      local endpoint = build_list_endpoint(state, ctx.filter.search)
      ---@async
      return function(cb)
        local proc = Spawn.new({
          cmd = "glab",
          args = { "api", endpoint },
          cwd = root,
          timeout = 15000,
        }):wait()

        if proc:failed() then
          if not proc.aborted then
            local err = common.trim(proc:err())
            vim.schedule(function()
              common.notify(
                "Failed to load GitLab MRs: " .. (err ~= "" and err or "glab api failed"),
                vim.log.levels.ERROR,
                TITLE
              )
            end)
          end
          return
        end

        local ok, data = pcall(vim.json.decode, proc:out())
        if not ok or type(data) ~= "table" then
          vim.schedule(function()
            common.notify("Unable to decode GitLab MRs response", vim.log.levels.ERROR, TITLE)
          end)
          return
        end

        for _, raw in ipairs(data) do
          if type(raw) == "table" and common.non_nil(raw.iid) then
            cb(normalize_mr(raw, root))
          end
        end
      end
    end,
    format = format_item,
    preview = preview_item,
    confirm = function(picker, item, action)
      picker:close()
      if item then
        vim.schedule(function()
          M.open_in_gitlab_nvim(item, action)
        end)
      end
    end,
    actions = {
      glab_open_readonly = function(picker, item)
        picker:close()
        if item then
          vim.schedule(function()
            open_mr_buffer(item)
          end)
        end
      end,
      glab_browse = function(picker, item)
        local items = picker:selected({ fallback = true })
        if #items == 0 and item then
          items = { item }
        end
        for _, it in ipairs(items) do
          common.open_in_browser(it, TITLE)
        end
        picker.list:set_selected()
      end,
      glab_yank = function(picker, item)
        local items = picker:selected({ fallback = true })
        if #items == 0 and item then
          items = { item }
        end
        common.yank_urls(items, TITLE)
        picker.list:set_selected()
      end,
      glab_toggle_state = function(picker)
        state = state == "all" and "opened" or "all"
        picker.title = ("%s GitLab MRs (%s)"):format(common.ICONS.logo, state)
        picker:refresh()
      end,
      glab_refresh = function(picker, item)
        if item then
          detail_cache[cache_key(item)] = nil
        end
        picker:refresh()
      end,
    },
    win = {
      input = {
        keys = {
          ["<leader>gB"] = { "glab_browse", mode = { "n" }, desc = "Open in Browser" },
          ["<leader>gY"] = { "glab_yank", mode = { "n" }, desc = "Yank URL" },
          ["<a-b>"] = { "glab_browse", mode = { "n", "i" }, desc = "Open in Browser" },
          ["<a-o>"] = { "glab_open_readonly", mode = { "n", "i" }, desc = "Open Read-only Buffer" },
          ["<c-y>"] = { "glab_yank", mode = { "n", "i" }, desc = "Yank URL" },
          ["<a-a>"] = { "glab_toggle_state", mode = { "n", "i" }, desc = "Toggle Open/All" },
          ["<a-r>"] = { "glab_refresh", mode = { "n", "i" }, desc = "Refresh" },
        },
      },
      list = {
        keys = {
          ["<leader>gB"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
          ["<leader>gY"] = { "glab_yank", mode = { "n", "x" }, desc = "Yank URL" },
          ["y"] = { "glab_yank", mode = { "n", "x" }, desc = "Yank URL" },
          ["<a-b>"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
          ["<a-o>"] = { "glab_open_readonly", mode = { "n", "x" }, desc = "Open Read-only Buffer" },
        },
      },
      preview = {
        keys = {
          ["<leader>gB"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
          ["<leader>gY"] = { "glab_yank", mode = { "n", "x" }, desc = "Yank URL" },
          ["<a-b>"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
          ["<a-o>"] = { "glab_open_readonly", mode = { "n", "x" }, desc = "Open Read-only Buffer" },
        },
      },
    },
  })
end

--- Entry point for <leader>gp / <leader>gP:
--- Uses GitLab MRs when the current repo host matches GITLAB_URL;
--- falls back to Snacks' default GitHub PR picker otherwise.
---@param opts? { state?: "opened"|"all" }
function M.open(opts)
  opts = opts or {}
  local root = common.match_gitlab_root()
  if root then
    return M.pick(opts, root)
  end
  return Snacks.picker.gh_pr(opts.state == "all" and { state = "all" } or nil)
end

return M
