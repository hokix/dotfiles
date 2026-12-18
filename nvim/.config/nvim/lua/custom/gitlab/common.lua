local M = {}

local ns_render = vim.api.nvim_create_namespace("custom.gitlab.render")
local did_setup_autocmds = false

M.ICONS = {
  logo = " ",
  user = " ",
  issue = {
    opened = " ",
    closed = " ",
    other = " ",
  },
  mr = {
    opened = " ",
    merged = " ",
    closed = " ",
    draft = " ",
    other = " ",
  },
}

M.BUFFER_WO = {
  breakindent = true,
  wrap = true,
  showbreak = "",
  linebreak = true,
  number = false,
  relativenumber = false,
  concealcursor = "n",
  conceallevel = 2,
  list = false,
}

function M.non_nil(value)
  if value == nil or value == vim.NIL then
    return nil
  end
  return value
end

function M.trim(value)
  local result = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
  return result
end

function M.notify(msg, level, title)
  title = title or "GitLab"
  if Snacks and Snacks.notify then
    if level == vim.log.levels.ERROR then
      Snacks.notify.error(msg, { title = title })
    elseif level == vim.log.levels.WARN then
      Snacks.notify.warn(msg, { title = title })
    else
      Snacks.notify.info(msg, { title = title })
    end
    return
  end
  vim.notify(msg, level or vim.log.levels.INFO, { title = title })
end

---@param raw? string
---@return string?
function M.extract_host(raw)
  if type(raw) ~= "string" or raw == "" then
    return nil
  end
  local host = M.trim(raw)
  host = host:gsub("^%a[%w+.-]*://", "")
  host = host:gsub("^[^/@]+@", "")
  host = host:gsub("[/:?#].*$", "")
  host = host:lower()
  return host ~= "" and host or nil
end

---@param raw? string
---@return table<string, boolean>
function M.parse_hosts(raw)
  local hosts = {}
  if type(raw) ~= "string" or raw == "" then
    return hosts
  end
  for entry in raw:gmatch("[^,%s]+") do
    local host = M.extract_host(entry)
    if host then
      hosts[host] = true
    end
  end
  return hosts
end

local function system_wait(args)
  local ok, process = pcall(vim.system, args, { text = true })
  if not ok then
    return nil
  end
  local result = process:wait()
  if result.code ~= 0 then
    return nil
  end
  return M.trim(result.stdout)
end

local function current_start_dir()
  local name = vim.api.nvim_buf_get_name(0)
  if name ~= "" and vim.bo.buftype == "" and not name:find("^%w+://") then
    local dir = vim.fs.dirname(name)
    if dir and dir ~= "" then
      return dir
    end
  end
  return (vim.uv or vim.loop).cwd() or "."
end

--- Return git root path if the current repo's remote host matches GITLAB_URL.
---@return string?
function M.match_gitlab_root()
  local hosts = M.parse_hosts(vim.env.GITLAB_URL)
  if vim.tbl_isempty(hosts) then
    return nil
  end

  local dir = current_start_dir()
  local root = system_wait({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
  if not root or root == "" then
    return nil
  end

  local remote_url = system_wait({ "git", "-C", root, "remote", "get-url", "origin" })
  if not remote_url or remote_url == "" then
    local remotes = system_wait({ "git", "-C", root, "remote" })
    local first_remote = remotes and remotes:match("^([^\r\n]+)") or nil
    if first_remote and first_remote ~= "" then
      remote_url = system_wait({ "git", "-C", root, "remote", "get-url", first_remote })
    end
  end

  local remote_host = M.extract_host(remote_url)
  if remote_host and hosts[remote_host] then
    return root
  end
  return nil
end

---@param value? string
---@return number?
function M.parse_iso8601(value)
  value = M.non_nil(value)
  if type(value) ~= "string" then
    return nil
  end
  local y, mo, d, h, mi, s, rest = value:match("^(%d%d%d%d)-(%d%d)-(%d%d)T(%d%d):(%d%d):(%d%d)(.*)$")
  if not y then
    return nil
  end

  local tz_offset = 0
  local tz = rest:gsub("^%.%d+", "")
  if tz ~= "" and tz ~= "Z" and tz ~= "z" then
    local sign, tzh, tzm = tz:match("^([+-])(%d%d):?(%d%d)$")
    if sign then
      tz_offset = (tonumber(tzh) * 3600 + tonumber(tzm) * 60) * (sign == "+" and 1 or -1)
    end
  end

  local local_ts = os.time({
    year = tonumber(y),
    month = tonumber(mo),
    day = tonumber(d),
    hour = tonumber(h),
    min = tonumber(mi),
    sec = tonumber(s),
    isdst = false,
  })
  local now = os.time()
  local utc_date = os.date("!*t", now)
  utc_date.isdst = false
  local local_utc_offset = os.difftime(now, os.time(utc_date))
  return local_ts + local_utc_offset - tz_offset
end

function M.normalize_color(color)
  color = M.non_nil(color)
  if type(color) ~= "string" then
    return nil
  end
  if color:match("^#%x%x%x%x%x%x$") then
    return color
  end
  local r, g, b = color:match("^#(%x)(%x)(%x)$")
  if r then
    return ("#%s%s%s%s%s%s"):format(r, r, g, g, b, b)
  end
  return nil
end

function M.normalize_labels(raw_labels)
  local labels = {}
  if type(raw_labels) ~= "table" then
    return labels
  end
  for _, entry in ipairs(raw_labels) do
    if type(entry) == "string" then
      labels[#labels + 1] = { name = entry }
    elseif type(entry) == "table" and M.non_nil(entry.name) then
      labels[#labels + 1] = {
        name = entry.name,
        color = M.normalize_color(entry.color),
      }
    end
  end
  return labels
end

function M.format_user(user)
  user = M.non_nil(user)
  if type(user) ~= "table" then
    return nil
  end
  local username = M.non_nil(user.username)
  local name = M.non_nil(user.name)
  if username and name and name ~= username then
    return ("@%s (%s)"):format(username, name)
  end
  if username then
    return "@" .. username
  end
  return name
end

function M.format_users(users)
  local ret = {}
  for _, u in ipairs(M.non_nil(users) or {}) do
    local formatted = M.format_user(u)
    if formatted then
      ret[#ret + 1] = formatted
    end
  end
  return ret
end

function M.normalize_notes(data)
  local notes = {}
  if type(data) ~= "table" then
    return notes
  end
  for _, note in ipairs(data) do
    if type(note) == "table" and M.non_nil(note.system) ~= true then
      local body = M.non_nil(note.body)
      local author_obj = M.non_nil(note.author)
      notes[#notes + 1] = {
        author = M.format_user(author_obj) or "unknown",
        author_username = type(author_obj) == "table" and M.non_nil(author_obj.username) or nil,
        body = type(body) == "string" and body:gsub("\r\n", "\n") or "",
        created = M.parse_iso8601(note.created_at),
        internal = M.non_nil(note.internal) == true or M.non_nil(note.confidential) == true,
      }
    end
  end
  return notes
end

function M.state_hl(kind, state)
  if kind == "issue" then
    if state == "opened" then
      return "DiagnosticOk"
    end
    if state == "closed" then
      return "Special"
    end
    return "Comment"
  end
  if state == "opened" then
    return "DiagnosticOk"
  end
  if state == "merged" then
    return "Special"
  end
  if state == "closed" then
    return "DiagnosticError"
  end
  return "Comment"
end

function M.format_time(ts)
  if not ts then
    return nil
  end
  local rel = Snacks.picker.util.reltime(ts)
  local abs = os.date("%Y-%m-%d %H:%M", ts)
  return ("%s (%s)"):format(rel, abs)
end

function M.append_prop(lines, name, value)
  if not value or #value == 0 then
    return
  end
  local line = {
    { name, "@property" },
    { ":", "@punctuation.delimiter" },
    { " " },
  }
  Snacks.picker.highlight.extend(line, value)
  lines[#lines + 1] = line
end

function M.append_markdown_lines(lines, text)
  local body = vim.split(text or "", "\n", { plain = true })
  while #body > 0 and body[1]:match("^%s*$") do
    table.remove(body, 1)
  end
  while #body > 0 and body[#body]:match("^%s*$") do
    table.remove(body)
  end
  if #body == 0 then
    return false
  end
  for _, l in ipairs(body) do
    lines[#lines + 1] = { { l } }
  end
  return true
end

function M.append_comments(lines, item, notes, loading, loading_text)
  local H = Snacks.picker.highlight
  if #notes > 0 then
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { ("### Comments (%d)"):format(#notes), "@markup.heading.3.markdown" } }
    lines[#lines + 1] = {}
    for i, note in ipairs(notes) do
      local header = H.badge(M.ICONS.user .. note.author, "DiagnosticInfo")
      if note.created then
        H.extend(header, { { Snacks.picker.util.reltime(note.created), "SnacksPickerGitDate" } })
      end
      if item.author and note.author_username == item.author then
        H.extend(header, { { " " } })
        H.extend(header, H.badge("Author", "DiagnosticWarn"))
      end
      if note.internal then
        H.extend(header, { { " " } })
        H.extend(header, H.badge("Internal", "DiagnosticError"))
      end
      lines[#lines + 1] = header
      M.append_markdown_lines(lines, note.body)
      if i < #notes then
        lines[#lines + 1] = {}
        lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
        lines[#lines + 1] = {}
      end
    end
  elseif loading then
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { "---", "@punctuation.special.markdown" } }
    lines[#lines + 1] = {}
    lines[#lines + 1] = { { loading_text or "_Loading comments..._", "Comment" } }
  end
end

function M.render_to_buf(buf, lines)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local changed = Snacks.picker.highlight.render(buf, ns_render, lines)
  if changed then
    require("snacks.picker.util.markdown").render(buf, { bullets = false })
  end
end

function M.open_in_browser(item, title)
  if not (item and item.web_url) then
    M.notify("Item has no web URL", vim.log.levels.WARN, title)
    return
  end
  local ok, proc, err = pcall(vim.ui.open, item.web_url)
  if not ok or not proc then
    M.notify("Failed to open URL: " .. tostring(ok and err or proc), vim.log.levels.WARN, title)
  end
end

function M.yank_urls(items, title)
  local urls = {}
  for _, it in ipairs(items or {}) do
    if it.web_url then
      urls[#urls + 1] = it.web_url
    end
  end
  if #urls == 0 then
    return
  end
  vim.fn.setreg("+", table.concat(urls, "\n"))
  M.notify(("Yanked %d URL(s)"):format(#urls), vim.log.levels.INFO, title)
end

function M.setup_buffer_autocmds()
  if did_setup_autocmds then
    return
  end
  did_setup_autocmds = true
  local group = vim.api.nvim_create_augroup("custom.gitlab.buf", { clear = true })

  vim.api.nvim_create_autocmd("BufWriteCmd", {
    pattern = "gitlab://*",
    group = group,
    callback = function(ev)
      vim.bo[ev.buf].modified = false
    end,
  })

  vim.api.nvim_create_autocmd("BufWinEnter", {
    pattern = "gitlab://*",
    group = group,
    callback = function(ev)
      for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
        Snacks.util.wo(win, M.BUFFER_WO)
      end
    end,
  })
end

function M.create_named_buffer(root, kind, iid, action)
  M.setup_buffer_autocmds()

  local repo_name = vim.fs.basename(root or "")
  local buf_name = repo_name ~= "" and ("gitlab://%s/%s/%s"):format(repo_name, kind, tostring(iid))
    or ("gitlab://%s/%s"):format(kind, tostring(iid))
  local buf = vim.fn.bufnr(buf_name)
  if buf == -1 or not vim.api.nvim_buf_is_valid(buf) then
    buf = vim.api.nvim_create_buf(true, false)
    pcall(vim.api.nvim_buf_set_name, buf, buf_name)
  end

  vim.bo[buf].buflisted = true
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "markdown.glab"

  local cmd = action and action.cmd or nil
  if cmd == "vsplit" then
    vim.cmd.vsplit()
  elseif cmd == "split" then
    vim.cmd.split()
  elseif cmd == "tab" then
    vim.cmd.tabnew()
  end

  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  Snacks.util.wo(win, M.BUFFER_WO)
  return buf
end

return M
