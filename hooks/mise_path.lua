local file = require("file")

function PLUGIN:MisePath(ctx)
	return { file.join_path(RUNTIME.pluginDirPath, "bin") }
end