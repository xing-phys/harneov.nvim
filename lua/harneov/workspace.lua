local uv = vim.uv
local M = {}

function M.path(path)
  return uv.fs_realpath(path) or vim.fs.normalize(path, { expand_env = false })
end

function M.root(opts)
  if opts.workspace ~= false then
    return M.path(vim.fn.fnamemodify(vim.fs.normalize(opts.workspace or "~/Harneov"), ":p"))
  end
end

-- Only the workspace's immediate children are projects. Keep the link name
-- for display and use its target everywhere Codex needs a working directory.
function M.projects(root, workspace)
  local projects = { { name = workspace and "Workspace" or vim.fs.basename(root), cwd = root } }
  if not workspace then
    return projects
  end
  local names = {}
  for name, kind in vim.fs.dir(root) do
    if name:sub(1, 1) ~= "." and (kind == "directory" or kind == "link") then
      table.insert(names, name)
    end
  end
  table.sort(names, function(a, b)
    return a:lower() < b:lower()
  end)
  local seen = { [root] = true }
  for _, name in ipairs(names) do
    local path = uv.fs_realpath(vim.fs.joinpath(root, name))
    if path and not seen[path] and vim.fn.isdirectory(path) == 1 then
      seen[path] = true
      table.insert(projects, { name = name, cwd = path })
    end
  end
  return projects
end

-- File actions from a workspace tab belong to the file's project, regardless
-- of which project was last highlighted on the dashboard.
function M.editor(opts)
  local cwd = M.path(vim.fn.getcwd())
  if vim.bo.buftype ~= "" or cwd ~= M.root(opts) then
    return cwd
  end
  local file = vim.api.nvim_buf_get_name(0)
  if file ~= "" then
    -- New files may not exist yet. Resolve their parent through project links.
    local path = uv.fs_realpath(file)
      or vim.fs.joinpath(M.path(vim.fs.dirname(file)), vim.fs.basename(file))
    local match
    for i, project in ipairs(M.projects(cwd, true)) do
      if i > 1 and vim.startswith(path, project.cwd .. "/") and (not match or #project.cwd > #match) then
        match = project.cwd
      end
    end
    return match or cwd
  end
  return cwd
end

return M
