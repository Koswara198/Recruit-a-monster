local BiomeAudioConfig = {
	DefaultBiome = "Meadow",
	CrossfadeSeconds = 1.2,
	Biomes = {
		Meadow = { bgmId = "", bgmVolume = 0.25, ambientId = "", ambientVolume = 0.15, pitch = 1 },
		Forest = { bgmId = "", bgmVolume = 0.25, ambientId = "", ambientVolume = 0.15, pitch = 1 },
		Desert = { bgmId = "", bgmVolume = 0.25, ambientId = "", ambientVolume = 0.15, pitch = 1 },
		Volcano = { bgmId = "", bgmVolume = 0.25, ambientId = "", ambientVolume = 0.15, pitch = 1 },
		Abyss = { bgmId = "", bgmVolume = 0.25, ambientId = "", ambientVolume = 0.15, pitch = 1 },

		Meadow_MiniBoss = { bgmId = "", bgmVolume = 0.3, ambientId = "", ambientVolume = 0.1, pitch = 1.03 },
		Forest_MiniBoss = { bgmId = "", bgmVolume = 0.3, ambientId = "", ambientVolume = 0.1, pitch = 1.03 },
		Desert_MiniBoss = { bgmId = "", bgmVolume = 0.3, ambientId = "", ambientVolume = 0.1, pitch = 1.03 },
		Volcano_MiniBoss = { bgmId = "", bgmVolume = 0.3, ambientId = "", ambientVolume = 0.1, pitch = 1.03 },
		Abyss_MiniBoss = { bgmId = "", bgmVolume = 0.3, ambientId = "", ambientVolume = 0.1, pitch = 1.03 },

		Meadow_WorldBoss = { bgmId = "", bgmVolume = 0.35, ambientId = "", ambientVolume = 0.08, pitch = 1.05 },
		Forest_WorldBoss = { bgmId = "", bgmVolume = 0.35, ambientId = "", ambientVolume = 0.08, pitch = 1.05 },
		Desert_WorldBoss = { bgmId = "", bgmVolume = 0.35, ambientId = "", ambientVolume = 0.08, pitch = 1.05 },
		Volcano_WorldBoss = { bgmId = "", bgmVolume = 0.35, ambientId = "", ambientVolume = 0.08, pitch = 1.05 },
		Abyss_WorldBoss = { bgmId = "", bgmVolume = 0.35, ambientId = "", ambientVolume = 0.08, pitch = 1.05 },
	},
	Stingers = {
		QuestClaim = "",
		StreakClaim = "",
	},
}

return BiomeAudioConfig
-- Replace SoundId values with cleared Creator Store / owned asset IDs (e.g. "rbxassetid://123456789")
-- Leave empty ("") to keep a layer silent until you test its ID in Studio.
local BiomeAudioConfig = {
	DefaultBiome = "Meadow",
	CrossfadeSeconds = 1.2,

	Biomes = {
		Meadow = {
			bgmId = "",
			bgmVolume = 0.25,
			ambientId = "",
			ambientVolume = 0.14,
			pitch = 1.0,
		},
		Forest = {
			bgmId = "",
			bgmVolume = 0.25,
			ambientId = "",
			ambientVolume = 0.18,
			pitch = 0.98,
		},
		Desert = {
			bgmId = "",
			bgmVolume = 0.22,
			ambientId = "",
			ambientVolume = 0.16,
			pitch = 1.0,
		},
		Volcanic = {
			bgmId = "",
			bgmVolume = 0.28,
			ambientId = "",
			ambientVolume = 0.20,
			pitch = 0.95,
		},
		Snow = {
			bgmId = "",
			bgmVolume = 0.22,
			ambientId = "",
			ambientVolume = 0.15,
			pitch = 1.02,
		},
	},

	Stingers = {
		QuestClaim = "",
		StreakClaim = "",
	},
}

return BiomeAudioConfig
