local file = require("file")
local json = require("json")

-- Resolve a Chrome profile display name to its profile directory key using
-- the flatpak app's "Local State" file. Profile support is currently limited
-- to the Chrome flatpak (com.google.Chrome); other engines can be added here.
local function resolve_profile_dir(flatpak_app, profile_name)
	local home = os.getenv("HOME")
	if not home then
		return nil, "HOME is not set"
	end
	local local_state = file.join_path(home, ".var/app", flatpak_app, "config/google-chrome/Local State")
	if not file.exists(local_state) then
		return nil, "no profile state at " .. local_state
	end
	local ok, data = pcall(function()
		return json.decode(file.read(local_state))
	end)
	if not ok or type(data) ~= "table" then
		return nil, "failed to read " .. local_state
	end
	local cache = (data.profile or {}).info_cache or {}
	for dir, info in pairs(cache) do
		if type(info) == "table" and info.name == profile_name then
			return dir, nil
		end
	end
	return nil, "profile '" .. profile_name .. "' not found in " .. local_state
end

function PLUGIN:MiseEnv(ctx)
	local opts = ctx.options or {}
	if type(opts) == "string" then
		opts = { browser = opts }
	end

	-- Options win; otherwise pick up values set through any mise env
	-- mechanism ([env] table, _.file, _.source, exported shell vars).
	local spec = opts.browser or os.getenv("MISE_BROWSER")
	local profile = opts.profile or os.getenv("MISE_BROWSER_PROFILE")

	local env = {}
	local function set(key, value)
		table.insert(env, { key = key, value = value })
	end

	if spec and spec ~= "" then
		set("MISE_BROWSER", spec)
		set("BROWSER", "mise-browser-wrapper")
		if profile and profile ~= "" then
			set("MISE_BROWSER_PROFILE", profile)
			local app = spec:match("^flatpak:(.+)$")
			if app then
				local dir, err = resolve_profile_dir(app, profile)
				if dir then
					set("MISE_BROWSER_PROFILE_DIR", dir)
				else
					-- Defer the failure to open time so a bad profile does
					-- not break `mise env` / shell activation.
					set("MISE_BROWSER_PROFILE_ERROR", err)
				end
			end
		end
	end

	if ctx.config_root then
		set("MISE_BROWSER_PROJECT_ROOT", ctx.config_root)
	end

	return env
end