local M = {}

local function trim(value)
  local result = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
  return result
end

function M.encode_component(value)
  local encoded = value:gsub("([^%w%-._~])", function(char)
    return string.format("%%%02X", string.byte(char))
  end)
  return encoded
end

function M.request_json(root, endpoint, callback, paginate)
  local args = { "glab", "api", endpoint }
  if paginate then
    table.insert(args, "--paginate")
  end

  local ok_system, process = pcall(vim.system, args, { cwd = root, text = true }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        local message = trim(result.stderr)
        message = message ~= "" and message or ("command exited with code " .. result.code)
        callback(nil, message, {
          exit_code = result.code,
          http_status = tonumber(message:match("HTTP%s+(%d%d%d)")),
        })
        return
      end

      local ok_json, data = pcall(vim.json.decode, result.stdout)
      if not ok_json or type(data) ~= "table" then
        callback(nil, "unable to decode the GitLab API response")
        return
      end
      callback(data)
    end)
  end)

  if not ok_system then
    callback(nil, "unable to start glab: " .. tostring(process))
  end
end

return M
