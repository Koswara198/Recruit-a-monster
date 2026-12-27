local GameConfig = {}

GameConfig.Defaults = {
	Gold = 1000,
	Diamonds = 0,
	PlotLevel = 1,
	PlotUpgradeLv2Cost = 500,
	ExtraSlot1DiamondCost = 20,
	Quests = {
		Tutorial = {
			-- id, title, target, rewardType, rewardAmount/id
			{ id = "tut_1", title = "Rekrut monster pertama", metric = "recruits", target = 1, rewardText = "300 Gold", gold = 300, diamonds = 0 },
			{ id = "tut_2", title = "Pasang monster ke pasukan", metric = "equipped", target = 1, rewardText = "500 Gold", gold = 500 },
			{ id = "tut_3", title = "Taruh monster di plot", metric = "plot_placed", target = 1, rewardText = "10 Diamond", diamonds = 10 },
			{ id = "tut_4", title = "Kalahkan 5 monster liar", metric = "wild_kills", target = 5, rewardText = "500 Gold", gold = 500 },
			{ id = "tut_5", title = "Naikkan plot ke Lv2", metric = "plot_level", target = 2, rewardText = "20 Diamond", diamonds = 20 },
			{ id = "tut_6", title = "Pakai perintah pasukan sekali (Follow / Attack)", metric = "squad_orders", target = 1, rewardText = "5 Diamond", diamonds = 5 },
			{ id = "tut_7", title = "Kalahkan satu monster Elite", metric = "elite_kills", target = 1, rewardText = "Dark Clover x1", item = "DarkClover" },
		},
		DailyPool = {
			{ id = "d_kills", title = "Kalahkan 15 monster", metric = "kills", target = 15, gold = 350, diamonds = 5, serverLuckSec = 900, rewardText = "350 Gold + 5 Diamond + Server Luck x2 (15m)" },
			{ id = "d_recruit", title = "Rekrut 3 monster", metric = "recruits", target = 3, gold = 300, diamonds = 5, serverLuckSec = 900, rewardText = "300 Gold + 5 Diamond + Server Luck x2 (15m)" },
			{ id = "d_gold", title = "Kumpulkan 1500 Gold", metric = "gold_earned", target = 1500, gold = 400, diamonds = 5, serverLuckSec = 900, rewardText = "400 Gold + 5 Diamond + Server Luck x2 (15m)" },
			{ id = "d_plot", title = "Taruh 3 pet di plot", metric = "plot_placed", target = 3, gold = 350, diamonds = 10, serverLuckSec = 900, rewardText = "350 Gold + 10 Diamond + Server Luck x2 (15m)" },
		},
		DailyCount = 3,
		Weekly = {
			{ id = "w_miniboss", title = "Kalahkan MiniBoss", metric = "miniboss_kills", target = 1, gold = 1200, diamonds = 25, rewardText = "1200 Gold + 25 Diamond" },
			{ id = "w_worldboss", title = "Ikut mengalahkan World Boss", metric = "worldboss_kills", target = 1, gold = 2000, diamonds = 40, rewardText = "2000 Gold + 40 Diamond" },
			{ id = "w_rare", title = "Rekrut 1 monster Rare ke atas", metric = "rare_recruits", target = 1, gold = 1000, diamonds = 30, rewardText = "1000 Gold + 30 Diamond" },
		},
		-- Cerita eksklusif QuestMaster: berurutan, sekali seumur akun, klaim di NPC
		Story = {
			{ id = "s_1", talk = "Hutan makin liar, anak muda. Bersihkan 20 monster untukku.", title = "Bab 1: Bersihkan liar", metric = "wild_kills", target = 20, item = "EmptinessNail", rewardText = "Emptiness Nail (teleport permanen)" },
			{ id = "s_2", talk = "Kau butuh teman seperjuangan. Rekrut 5 monster.", title = "Bab 2: Bangun pasukan", metric = "recruits", target = 5, item = "PureSword", gold = 1000, rewardText = "Pure Sword + 1000 Gold" },
			{ id = "s_3", talk = "Para Elite mulai berkeliaran. Buru 3 dari mereka.", title = "Bab 3: Buru Elite", metric = "elite_kills", target = 3, item = "GoldenBranch", rewardText = "Golden Branch (mutasi Gold)" },
			{ id = "s_4", talk = "Ada MiniBoss yang menguasai wilayah. Tumbangkan dia.", title = "Bab 4: Tumbangkan MiniBoss", metric = "miniboss_kills", target = 1, item = "CrystalHeart", rewardText = "Crystal Heart (mutasi Diamond)" },
			{ id = "s_5", talk = "Ujian terakhir: hadapi World Boss.", title = "Bab 5: Lawan World Boss", metric = "worldboss_kills", target = 1, item = "VoidShard", diamonds = 50, rewardText = "Void Shard + 50 Diamond" },
		},
		StreakRewards = {
			[1] = { label = "Day 1", gold = 200, diamonds = 0 },
			[2] = { label = "Day 2", gold = 400, diamonds = 5 },
			[3] = { label = "Day 3", gold = 600, diamonds = 5 },
			[4] = { label = "Day 4", gold = 800, diamonds = 10 },
			[5] = { label = "Day 5", gold = 1000, diamonds = 10 },
			[6] = { label = "Day 6", gold = 1500, diamonds = 15 },
			[7] = { label = "Day 7", gold = 2000, diamonds = 25, item = "InfinityBracelet" },
		},
	},
}

return GameConfig
