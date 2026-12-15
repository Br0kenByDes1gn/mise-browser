local file = require("file")
local json = require("json")

local function engine(spec)
	local app = spec:match("^flatpak:(.+)$")
	if app then
		if app == "com.google.Chrome" then
			return "chrome"
		end
		if app == "org.mozilla.firefox" then
			return "firefox"
		end
		return nil
	end
	local base = (spec:match("([^/\\]+)$") or spec):lower()
	if base:find("chrome", 1, true) then
		return "chrome"
	end
	if base:find("firefox", 1, true) then
		return "firefox"
	end
	return nil
end

-- Resolve a Chrome profile display name to its profile directory key using
-- the browser's "Local State" file (flatpak on Linux, system install on
-- Linux/macOS).
local function resolve_chrome_profile_dir(spec, profile_name)
	local home = os.getenv("HOME")
	if not home then
		return nil, "HOME is not set"
	end
	local local_state
	local app = spec:match("^flatpak:(.+)$")
	if app then
		local_state = file.join_path(home, ".var/app", app, "config/google-chrome/Local State")
	elseif RUNTIME.osType == "darwin" then
		local_state = file.join_path(home, "Library/Application Support/Google/Chrome/Local State")
	else
		local_state = file.join_path(home, ".config/google-chrome/Local State")
	end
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

local function firefox_profiles_ini(spec)
	local home = os.getenv("HOME")
	if not home then
		return nil
	end
	-- Firefox moved to XDG dirs (~/.config/mozilla/firefox) on Linux; older
	-- installs and flatpaks may still use ~/.mozilla/firefox. Check both.
	local candidates = {}
	local app = spec:match("^flatpak:(.+)$")
	if app then
		local base = file.join_path(home, ".var/app", app)
		table.insert(candidates, file.join_path(base, "config/mozilla/firefox/profiles.ini"))
		table.insert(candidates, file.join_path(base, ".mozilla/firefox/profiles.ini"))
	elseif RUNTIME.osType == "darwin" then
		table.insert(candidates, file.join_path(home, "Library/Application Support/Firefox/profiles.ini"))
	else
		table.insert(candidates, file.join_path(home, ".config/mozilla/firefox/profiles.ini"))
		table.insert(candidates, file.join_path(home, ".mozilla/firefox/profiles.ini"))
	end
	for _, path in ipairs(candidates) do
		if file.exists(path) then
			return path
		end
	end
	return candidates[1]
end

-- Firefox launches profiles by name (-P), so resolution only validates that
-- a [Profile*] section with the given Name exists in profiles.ini.
local function firefox_profile_exists(ini_path, profile_name)
	if not file.exists(ini_path) then
		return false, "no profile state at " .. ini_path
	end
	local ok, content = pcall(file.read, ini_path)
	if not ok then
		return false, "failed to read " .. ini_path
	end
	local in_profile = false
	for line in content:gmatch("[^\r\n]+") do
		local section = line:match("^%s*%[(.+)%]%s*$")
		if section then
			in_profile = section:match("^Profile") ~= nil
		elseif in_profile then
			local name = line:match("^%s*Name%s*=%s*(.-)%s*$")
			if name == profile_name then
				return true, nil
			end
		end
	end
	return false, "profile '" .. profile_name .. "' not found in " .. ini_path
end

function PLUGIN:MiseEnv(ctx)
	-- TODO(windows): no-op for now. Future support sets BROWSER directly to
	-- the browser executable (+ profile args and a %s placeholder, forward
	-- slashes): Windows Popen runs without a shell, so script wrappers fail,
	-- and cmd.exe cannot activate mise at all.
	if RUNTIME.osType == "windows" then
		return {}
	end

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
		local eng = engine(spec)
		if eng then
			set("MISE_BROWSER_ENGINE", eng)
		end
		if profile and profile ~= "" then
			set("MISE_BROWSER_PROFILE", profile)
			if eng == "chrome" then
				local dir, err = resolve_chrome_profile_dir(spec, profile)
				if dir then
					set("MISE_BROWSER_PROFILE_DIR", dir)
				else
					-- Defer the failure to open time so a bad profile does
					-- not break `mise env` / shell activation.
					set("MISE_BROWSER_PROFILE_ERROR", err)
				end
			elseif eng == "firefox" then
				local ini = firefox_profiles_ini(spec)
				local ok, err
				if ini then
					ok, err = firefox_profile_exists(ini, profile)
				else
					ok, err = false, "HOME is not set"
				end
				if not ok then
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