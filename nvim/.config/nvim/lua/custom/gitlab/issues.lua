local api = require("custom.gitlab.api")
local common = require("custom.gitlab.common")

local M = {}

local TITLE = "GitLab Issues"
local detail_cache = {} ---@type table<string, table>
local preview_seq = 0

local LINK_LABELS = {
  relates_to = "relates to",
  blocks = "blocks",
  is_blocked_by = "blocked by",
}

M.extract_host = common.extract_host
M.parse_hosts = common.parse_hosts
M.match_gitlab_root = common.match_gitlab_root
M.parse_iso8601 = common.parse_iso8601

local function normalize_issue(raw, root)
  local iid = tonumber(raw.iid) or raw.iid
  local state = (common.non_nil(raw.state) or "opened"):lower()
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

  local hash = "#" .. tostring(iid)
  local title = common.non_nil(raw.title) or ""
  local search_parts = { hash, title }
  if author then
    search_parts[#search_parts + 1] = "@" .. author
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
    state = state,
    author = author,
    author_display = common.format_user(author_obj),
    assignees = common.format_users(raw.assignees),
    labels = labels,
    milestone = milestone,
    web_url = common.non_nil(raw.web_url),
    created = common.parse_iso8601(raw.created_at),
    updated = common.parse_iso8601(raw.updated_at),
    closed = common.parse_iso8601(raw.closed_at),
    confidential = common.non_nil(raw.confidential) == true,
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
    links = {},
    mrs = {},
    callbacks = { cb },
  }
  detail_cache[key] = entry

  local pending = 3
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

  api.request_json(item.root, ("projects/:fullpath/issues/%s/notes?sort=asc&per_page=100"):format(iid), function(data)
    entry.notes = common.normalize_notes(data)
    done()
  end)

  api.request_json(item.root, ("projects/:fullpath/issues/%s/links"):format(iid), function(data)
    if type(data) == "table" then
      local links = {}
      for _, link in ipairs(data) do
        if type(link) == "table" and common.non_nil(link.iid) then
          local refs = common.non_nil(link.references)
          local ref = type(refs) == "table"
              and (common.non_nil(refs.relative) or common.non_nil(refs.full) or common.non_nil(refs.short))
            or ("#" .. tostring(link.iid))
          links[#links + 1] = {
            ref = ref,
            title = common.non_nil(link.title) or "",
            state = (common.non_nil(link.state) or "opened"):lower(),
            link_type = common.non_nil(link.link_type) or "relates_to",
            web_url = common.non_nil(link.web_url),
          }
        end
      end
      entry.links = links
    end
    done()
  end)

  api.request_json(
    item.root,
    ("projects/:fullpath/issues/%s/related_merge_requests?per_page=100"):format(iid),
    function(data)
      if type(data) == "table" then
        local mrs = {}
        for _, mr in ipairs(data) do
          if type(mr) == "table" and common.non_nil(mr.iid) then
            local refs = common.non_nil(mr.references)
            local ref = type(refs) == "table"
                and (common.non_nil(refs.relative) or common.non_nil(refs.full) or common.non_nil(refs.short))
              or ("!" .. tostring(mr.iid))
            local state = (common.non_nil(mr.state) or "opened"):lower()
            local is_draft = common.non_nil(mr.draft) == true or common.non_nil(mr.work_in_progress) == true
            if state == "opened" and is_draft then
              state = "draft"
            end
            mrs[#mrs + 1] = {
              ref = ref,
              title = common.non_nil(mr.title) or "",
              state = state,
              source_branch = common.non_nil(mr.source_branch),
              target_branch = common.non_nil(mr.target_branch),
              web_url = common.non_nil(mr.web_url),
            }
          end
        end
        entry.mrs = mrs
      end
      done()
    end
  )

  return true
end

local function build_issue_lines(item, details, loading)
  local H = Snacks.picker.highlight
  local lines = {} ---@type snacks.picker.Highlight[][]

  lines[#lines + 1] = {
    { "# " .. item.title, "@markup.heading.1.markdown" },
    { " " },
    { item.hash, "SnacksPickerDimmed" },
  }
  lines[#lines + 1] = {}

  local icon = common.ICONS.issue[item.state] or common.ICONS.issue.other
  local status_text = icon .. item.state:sub(1, 1):upper() .. item.state:sub(2)
  local status_line = H.badge(status_text, common.state_hl("issue", item.state))
  if item.confidential then
    H.extend(status_line, { { " " } })
    H.extend(status_line, H.badge("Confidential", "DiagnosticWarn"))
  end
  common.append_prop(lines, "Status", status_line)

  if item.author_display then
    common.append_prop(lines, "Author", H.badge(common.ICONS.user .. item.author_display, "DiagnosticInfo"))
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

  -- Related Issues
  local links = details and details.links or {}
  if #links > 0 then
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { ("### Related Issues (%d)"):format(#links), "@markup.heading.3.markdown" } }
    lines[#lines + 1] = {}
    for _, link in ipairs(links) do
      local link_icon = common.ICONS.issue[link.state] or common.ICONS.issue.other
      local rel_label = LINK_LABELS[link.link_type] or link.link_type
      local ref_md = link.web_url and ("[%s](%s)"):format(link.ref, link.web_url) or link.ref
      lines[#lines + 1] = {
        { "- " },
        { link_icon, common.state_hl("issue", link.state) },
        { "[" .. rel_label .. "] ", "Comment" },
        { ref_md, "@markup.link" },
        { " " .. link.title },
      }
    end
  end

  -- Related Merge Requests
  local mrs = details and details.mrs or {}
  if #mrs > 0 then
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { ("### Related Merge Requests (%d)"):format(#mrs), "@markup.heading.3.markdown" } }
    lines[#lines + 1] = {}
    for _, mr in ipairs(mrs) do
      local mr_icon = common.ICONS.mr[mr.state] or common.ICONS.mr.other
      local ref_md = mr.web_url and ("[%s](%s)"):format(mr.ref, mr.web_url) or mr.ref
      local line = {
        { "- " },
        { mr_icon, common.state_hl("mr", mr.state) },
        { ref_md, "@markup.link" },
        { " " .. mr.title },
      }
      if mr.source_branch and mr.target_branch then
        line[#line + 1] = { (" (%s -> %s)"):format(mr.source_branch, mr.target_branch), "Comment" }
      end
      lines[#lines + 1] = line
    end
  end

  common.append_comments(
    lines,
    item,
    details and details.notes or {},
    loading,
    "_Loading related items and comments..._"
  )
  return lines
end

local function render_issue(buf, item, details, loading)
  common.render_to_buf(buf, build_issue_lines(item, details, loading))
end

local function open_issue_buffer(item, action)
  if not item then
    return
  end
  local buf = common.create_named_buffer(item.root, "issues", item.iid, action)

  local function load(force)
    local cached = not force and detail_cache[cache_key(item)] or nil
    if cached and cached.loaded then
      render_issue(buf, item, cached, false)
      return
    end
    render_issue(buf, item, nil, true)
    fetch_details(item, function(details)
      render_issue(buf, item, details, false)
    end, { force = force })
  end

  vim.keymap.set("n", "<a-b>", function()
    common.open_in_browser(item, TITLE)
  end, { buffer = buf, desc = "Open GitLab Issue in browser" })
  vim.keymap.set({ "n", "x" }, "<leader>gB", function()
    common.open_in_browser(item, TITLE)
  end, { buffer = buf, desc = "Open GitLab Issue in browser" })
  vim.keymap.set("n", "gy", function()
    common.yank_urls({ item }, TITLE)
  end, { buffer = buf, desc = "Yank GitLab Issue URL" })
  vim.keymap.set({ "n", "x" }, "<leader>gY", function()
    common.yank_urls({ item }, TITLE)
  end, { buffer = buf, desc = "Yank GitLab Issue URL" })
  vim.keymap.set("n", "r", function()
    load(true)
    common.notify(("Refreshing %s..."):format(item.hash), vim.log.levels.INFO, TITLE)
  end, { buffer = buf, desc = "Refresh GitLab Issue" })

  load(false)
end

---@param item table
---@param picker snacks.Picker
local function format_item(item, picker)
  local a = Snacks.picker.util.align
  local H = Snacks.picker.highlight
  local ret = {} ---@type snacks.picker.Highlight[]

  local icon = common.ICONS.issue[item.state] or common.ICONS.issue.other
  ret[#ret + 1] = { a(icon, 2), common.state_hl("issue", item.state) }
  ret[#ret + 1] = { " " }
  ret[#ret + 1] = { a(item.hash, 7), "SnacksPickerDimmed" }

  item.msg = item.title
  H.extend(ret, Snacks.picker.format.commit_message(item, picker))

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
  ctx.preview:set_title(("%s Issue %s"):format(common.ICONS.logo, item.hash))
  ctx.preview:wo(common.BUFFER_WO)

  preview_seq = preview_seq + 1
  local seq = preview_seq
  local buf = ctx.buf
  local cached = detail_cache[cache_key(item)]
  if cached and cached.loaded then
    render_issue(buf, item, cached, false)
    return
  end

  render_issue(buf, item, nil, true)
  ctx.preview:spinner(true)

  fetch_details(item, function(details)
    if seq ~= preview_seq or ctx.preview.item ~= item or not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    ctx.preview:spinner(false)
    render_issue(buf, item, details, false)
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
    local iid = search:match("^#(%d+)$")
    if iid then
      params[#params + 1] = "iids[]=" .. iid
    else
      params[#params + 1] = "search=" .. api.encode_component(search)
    end
  end
  return "projects/:fullpath/issues?" .. table.concat(params, "&")
end

--- Open GitLab Issues picker for a resolved git root.
---@param opts? { state?: "opened"|"closed"|"all" }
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
    title = ("%s GitLab Issues (%s)"):format(common.ICONS.logo, state),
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
                "Failed to load GitLab issues: " .. (err ~= "" and err or "glab api failed"),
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
            common.notify("Unable to decode GitLab issues response", vim.log.levels.ERROR, TITLE)
          end)
          return
        end

        for _, raw in ipairs(data) do
          if type(raw) == "table" and common.non_nil(raw.iid) then
            cb(normalize_issue(raw, root))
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
          open_issue_buffer(item, action)
        end)
      end
    end,
    actions = {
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
        picker.title = ("%s GitLab Issues (%s)"):format(common.ICONS.logo, state)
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
        },
      },
      preview = {
        keys = {
          ["<leader>gB"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
          ["<leader>gY"] = { "glab_yank", mode = { "n", "x" }, desc = "Yank URL" },
          ["<a-b>"] = { "glab_browse", mode = { "n", "x" }, desc = "Open in Browser" },
        },
      },
    },
  })
end

--- Entry point for <leader>gi / <leader>gI:
--- Uses GitLab Issues when the current repo host matches GITLAB_URL;
--- falls back to Snacks' default GitHub Issues picker otherwise.
---@param opts? { state?: "opened"|"all" }
function M.open(opts)
  opts = opts or {}
  local root = common.match_gitlab_root()
  if root then
    return M.pick(opts, root)
  end
  return Snacks.picker.gh_issue(opts.state == "all" and { state = "all" } or nil)
end

return M
