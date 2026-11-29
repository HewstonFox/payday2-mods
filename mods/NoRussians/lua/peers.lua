-- Players joining your lobby or game: once Player Flags has their profile country, highlight them (chat
-- notice, coloured name in the lobby and chat) or, when you host and kicking is on, kick them.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

local function session()
	return managers.network and managers.network:session()
end

local function is_friend(uid)
	local account = managers.network and managers.network.account
	return account and account.is_player_friend and account:is_player_friend(uid) or false
end

-- `key` is the player's NR.peer_key (SteamID64, or Epic id for crossplay players).
local function same_peer(peer_id, key)
	local s = session()
	local peer = s and s:peer(peer_id)
	if peer and NR.peer_key(peer) == key and peer ~= s:local_peer() then
		return peer, s
	end
end

local function kick(peer_id, key)
	local peer, s = same_peer(peer_id, key)
	if not peer or not Network:is_server() or not NR:should_kick(key, is_friend(key)) then
		return
	end
	local name = peer:name()
	s:send_to_peers("kick_peer", peer_id, 0)
	s:on_peer_kicked(peer, peer_id, 0)
	local msg = NR:is_russian(key) and "nr_msg_kicked" or "nr_msg_kicked_likely"
	NR:notify(NR:text(msg, { NAME = name }))
end

-- Kick when we host and the player counts as Russian. Returns true when a kick is scheduled.
function NR:check_kick(peer_id, key)
	if not (Network:is_server() and same_peer(peer_id, key) and self:should_kick(key, is_friend(key))) then
		return false
	end
	-- Give the join handshake a moment to settle before removing them.
	DelayedCalls:Add("NoRussians_kick_" .. peer_id, 1.5, function()
		kick(peer_id, key)
	end)
	return true
end

function NR:on_peer_result(peer_id, uid)
	local peer = same_peer(peer_id, uid)
	if not peer or self:check_kick(peer_id, uid) then
		return
	end
	if self:is_russian(uid) and self.settings.announce_players then
		self:notify(self:text("nr_msg_russian_player", { NAME = peer:name() }))
	end
	-- Player Flags redraws the lobby name (and so our colour) after every lookup by itself.
end

-- Players send their mod list after joining; each mod arrives through register_mod.
local function on_mods_changed(peer)
	local key = peer and NR.peer_key(peer)
	if not key or not peer.synced_mods then
		return
	end
	local names = {}
	for _, mod in ipairs(peer:synced_mods() or {}) do
		table.insert(names, mod.name or mod.id)
	end
	-- Redraws the flag and name through Player Flags when the guess changes. Epic players have no
	-- Steam id Player Flags knows, so redraw their lobby name here.
	NR:note_mods(key, names)
	NR:check_kick(peer:id(), key) -- with act_on_likely, a Russian translation mod is enough
	if not NR.is_steam_id(key) then
		local peer_id = peer:id()
		DelayedCalls:Add("NoRussians_mods_" .. tostring(peer_id), 0.5, function()
			NR:refresh_lobby_name(peer_id)
		end)
	end
end

if NetworkPeer and NetworkPeer.register_mod then
	Hooks:PostHook(NetworkPeer, "register_mod", "NoRussians_PeerMods", function(self)
		pcall(on_mods_changed, self)
	end)
end

Hooks:PostHook(NetworkManager, "on_peer_added", "NoRussians_PeerAdded", function(self, peer, peer_id)
	if not peer or not NR:any_player_feature() then
		return
	end
	-- Name-only guess can be shown right away; the profile lookup follows.
	if NR.settings.highlight_players and NR.settings.name_guess then
		NR:refresh_lobby_name(peer_id)
	end
	local uid = NR.peer_steam_id(peer)
	if not NR.is_steam_id(uid) then
		return -- Epic crossplay player: no profile to look up, only guesses (mods, name) apply
	end
	NR:lookup(uid, function(id, entry)
		if entry then
			NR:on_peer_result(peer_id, id)
		end
	end)
end)
