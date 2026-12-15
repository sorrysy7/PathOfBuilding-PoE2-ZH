-- PoB2-ZH public builds do not use an OAuth client.
-- Keep the upstream callback contract without opening a browser or connecting.
local PoEAPIClass = newClass("PoEAPI")

function PoEAPIClass:PoEAPI()
	self.ERROR_NO_AUTH = "Sign-in disabled"
	return self
end

function PoEAPIClass:ValidateAuth(callback)
	callback(false, false)
end

function PoEAPIClass:FetchAuthToken(callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end

function PoEAPIClass:DownloadCharacterList(realm, callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end

function PoEAPIClass:DownloadCharacter(realm, name, callback)
	callback(nil, self.ERROR_NO_AUTH, false)
end
