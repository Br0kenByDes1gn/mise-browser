local file = require("file")

function PLUGIN:MisePath(ctx)
	-- TODO(windows): no PATH shims; future support sets BROWSER directly to
	-- the browser executable (Windows Popen cannot run script wrappers).
	if RUNTIME.osType == "windows" then
		return {}
	end
	local paths = { file.join_path(RUNTIME.pluginDirPath, "bin") }
	if RUNTIME.osType == "darwin" then
		table.insert(paths, file.join_path(RUNTIME.pluginDirPath, "bin-darwin"))
	end
	return paths
end