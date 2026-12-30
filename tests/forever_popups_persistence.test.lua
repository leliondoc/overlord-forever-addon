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

-- 2.12.0: the trial of one front per day is explained once, with every front open never.
Overlord.L.POPUP_ONE_FRONT_TITLE, Overlord.L.POPUP_ONE_FRONT_BODY = "One front", "Trial"
local realFronts = Overlord.Fronts
Overlord.Fronts = { ONE_FRONT_PER_DAY = false }
assert(popups:TryShowNextLoginAnnouncement() == false, "The trial is announced while it is off")
Overlord.Fronts.ONE_FRONT_PER_DAY = true
assert(popups:TryShowNextLoginAnnouncement() == true and shown[1].id == "one_front_per_day_1", "The trial is not explained")
assert(popups:TryShowNextLoginAnnouncement() == false, "The trial is explained twice")
Overlord.Fronts, shown = realFronts, {}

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
