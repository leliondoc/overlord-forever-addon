-- Automatic announcements need a loaded save to distinguish unseen from lost state.
Overlord = {
    L = {},
    IsInitialized = true,
    InstanceSuspended = false,
    SavedVariablesLoadedAtLogin = false,
    UI = { COMMUNITY_JOIN_AVAILABLE = false },
}
OverlordDB = { config = { popupsSeen = {}, popupsDailyShown = {} } }
time = os.time
date = os.date
assert(loadfile("Popups.lua"))()

local popups = Overlord.Popups
assert(popups:TryShowNextLoginAnnouncement() == false, "Welcome popup returned with an unloaded save")
assert(popups:TryShowFeaturedFrontOnLogin() == false, "Featured front returned with an unloaded save")
assert(popups.TryShowGuildKeepSiegeReminder == nil, "Retired siege reminder is still installed")
-- 2.0: the battle report (daily, then weekly) is retired with everything that showed it.
assert(popups.TryShowNextDailyAnnouncement == nil and popups.PreviewBattleReport == nil
    and popups.TryShowBattleReportOnFrontEnter == nil and popups.HasShownToday == nil,
    "The retired battle report is still installed")

-- A valid saved table still permits unseen announcements.
Overlord.SavedVariablesLoadedAtLogin = true
OverlordDB.config.popupsSeen.welcome_first_install = true
OverlordDB.config.popupsSeen.forever_launch_1_0_0 = true
local shown = {}
popups.ShowDialog = function(self, id, title, body, _, opts)
    shown[#shown + 1] = { id = id, title = title, body = body, opts = opts }
    self:MarkSeen(id)
end
-- The 1.0.17 "communities and Battle.net unavailable" warning is retired:
-- Battle.net bridges carry the other faction's data since 1.3.
assert(popups:TryShowNextLoginAnnouncement() == false, "A retired announcement is still registered")

-- 3.0.0: the war campaign is announced once, in its own window; never with every front open. Closed, it
-- lets the next window of the login come.
local realFronts, opened, after = Overlord.Fronts, 0, nil
Overlord.CampaignNotice = { Show = function(_, done) opened, after = opened + 1, done return true end, IsShown = function() return after ~= nil end }
Overlord.Fronts = { CAMPAIGN = false }
assert(popups:TryShowNextLoginAnnouncement() == false and opened == 0, "The campaign is announced while it is off")
Overlord.Fronts.CAMPAIGN = true
assert(popups:TryShowNextLoginAnnouncement() == true and opened == 1 and popups:HasSeen("war_campaign_3"), "The campaign is not announced")
assert(popups:TryShowNextLoginAnnouncement() == false and popups:TryShowFeaturedFrontOnLogin() == false, "A window opened over the notice")
after = nil
assert(popups:TryShowNextLoginAnnouncement() == false and opened == 1, "The campaign is announced twice")
-- A notice that cannot open never stops the others.
OverlordDB.config.popupsSeen.war_campaign_3 = nil
Overlord.CampaignNotice.Show = function() error("broken") end
popups:RegisterLoginAnnouncement({ id = "fixture_behind", title = "Behind", body = "Body" })
assert(popups:TryShowNextLoginAnnouncement() == true and shown[1].id == "fixture_behind", "A broken notice stops the chain")
Overlord.Fronts, Overlord.CampaignNotice, shown = realFronts, nil, {}

popups:RegisterLoginAnnouncement({ id = "fixture_once", title = "Once", body = "Body" })
assert(popups:TryShowNextLoginAnnouncement() == true, "Saved one-shot announcement was suppressed")
assert(shown[1].id == "fixture_once")

-- A panel the player closed stays closed: the daily front never reopens it at login.
local featuredCalls = 0
popups.ShowFeaturedFrontDialog = function() featuredCalls = featuredCalls + 1; return true end
OverlordDB.config.uiVisible = false
assert(popups:TryShowFeaturedFrontOnLogin() == false and featuredCalls == 0,
    "The daily front reopened a panel the player closed")
OverlordDB.config.uiVisible = true
assert(popups:TryShowFeaturedFrontOnLogin() == true and featuredCalls == 1,
    "The daily front no longer shows with the panel open")

print("Forever popups: unloaded saves suppress automatic repeats; loaded saves still announce")
