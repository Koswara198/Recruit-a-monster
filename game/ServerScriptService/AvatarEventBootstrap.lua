-- Menyalakan AvatarEventService (event random Avatar of Emptiness).
-- Kendali: command Vantage ;avatarevent / ;avatarcancel / ;avatarstatus / ;avatarauto
-- Pengaturan interval, countdown, biome, tier: ServerScriptService.Services.AvatarEventService (tabel CONFIG).
local Services = script.Parent:WaitForChild("Services")
local AvatarEventService = require(Services:WaitForChild("AvatarEventService"))
AvatarEventService.Init()
